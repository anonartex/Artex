<#
.SYNOPSIS
    End-to-end bug bounty workflow orchestrator.
.DESCRIPTION
    Ties together program discovery, recon planning, active scanning, LLM analysis,
    report writing, and submission into a single guided workflow.

    Stages:
      1. Discover & score programs (Get-BugBountyPrograms.ps1)
      2. Select a target program interactively or by handle
      3. Fetch program scope + policy
      4. Generate recon plan (Invoke-BugBountyRecon.ps1 → reason model)
      5. Run active scan (Invoke-BugBountyScan.ps1)
      6. Analyze + write report (Write-BugBountyReport.ps1 → reason + redteam)
      7. Review & submit (Submit-BugBountyReport.ps1)

.PARAMETER Platform
    hackerone | intigriti | all (for discovery). Default: all
.PARAMETER ProgramHandle
    Skip discovery and go straight to this program handle.
.PARAMETER ProgramPlatform
    Required when -ProgramHandle is set: hackerone | intigriti | hackenproof
.PARAMETER ScanProfile
    light | medium | deep (default: medium)
.PARAMETER AutoSubmit
    Skip manual review gate and submit automatically. Default: $false (UNSAFE)
.EXAMPLE
    # Full guided workflow
    .\Invoke-BugBountyWorkflow.ps1

    # Jump to a specific program
    .\Invoke-BugBountyWorkflow.ps1 -ProgramHandle security -ProgramPlatform hackerone -ScanProfile light
#>
param(
    [ValidateSet('all','hackerone','intigriti')][string]$Platform = 'all',
    [string]$ProgramHandle   = "",
    [ValidateSet('','hackerone','intigriti','hackenproof')][string]$ProgramPlatform = '',
    [ValidateSet('light','medium','deep')][string]$ScanProfile = 'medium',
    [switch]$AutoSubmit,
    [switch]$SkipRecon,
    [switch]$AutoProceed
)

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$CredBase  = Join-Path (Split-Path $PSScriptRoot -Parent) "local-ops\SecureCredentialManager"

function Write-Stage($n, $label) {
    Write-Host ""
    Write-Host "--- STAGE ${n}: $label " -ForegroundColor Yellow -NoNewline
    Write-Host ("-" * (50 - $label.Length)) -ForegroundColor DarkGray
}

# --- STAGE 1: PROGRAM DISCOVERY -----------------------------------------------
$selectedProgram = $null

if ($ProgramHandle) {
    Write-Stage 1 "Using specified program: $ProgramHandle"
    $selectedProgram = @{
        platform  = $ProgramPlatform
        handle    = $ProgramHandle
        name      = $ProgramHandle
        maxBountyUSD = 0
        type      = 'BugBounty'
        status    = 'Open'
        detailUrl = $(if ($ProgramPlatform -eq 'hackerone') { "https://hackerone.com/$ProgramHandle" } else { "" })
    }
} else {
    Write-Stage 1 "Discovering programs"
    $discoveryPlatform = if ($Platform -eq 'all') { 'All' } else { (Get-Culture).TextInfo.ToTitleCase($Platform) }
    $programs = & "$scriptDir\Get-BugBountyPrograms.ps1" -Platform $discoveryPlatform -Top 15 -MinBounty 200

    if (-not $programs -or $programs.Count -eq 0) {
        Write-Error "No programs found. Check API credentials."
        return
    }

    Write-Host ""
    $choice = Read-Host "Enter program number to test (1-$([Math]::Min($programs.Count,15))) or 'q' to quit"
    if ($choice -eq 'q') { return }
    $idx = [int]$choice - 1
    if ($idx -lt 0 -or $idx -ge $programs.Count) { Write-Error "Invalid selection."; return }
    $selectedProgram = $programs[$idx]
}

$handle   = $selectedProgram.handle
$plat     = $selectedProgram.platform
Write-Host "[>] Selected: $($selectedProgram.name) [$plat / $handle]" -ForegroundColor Cyan

# --- STAGE 2: FETCH SCOPE -----------------------------------------------------
Write-Stage 2 "Fetching program scope"

$scopeText = ""; $inScopeTargets = @(); $outOfScope = ""; $policy = ""; $requestHeaders = @{}

try {
    switch ($plat) {
        'hackerone' {
            $h1h  = & "$CredBase\Get-HackerOneToken.ps1"
            $resp = Invoke-RestMethod -Uri "https://api.hackerone.com/v1/hackers/programs/$handle" -Headers $h1h -ErrorAction SilentlyContinue
            if ($resp.data.attributes) {
                $attr   = $resp.data.attributes
                $policy = if ($attr.policy) { $attr.policy } else { "" }
                # Pull structured scope if available
                $scResp = Invoke-RestMethod -Uri "https://api.hackerone.com/v1/programs/$($resp.data.id)/structured_scopes?page[size]=100" -Headers $h1h -ErrorAction SilentlyContinue
                if ($scResp.data) {
                    $inScope  = $scResp.data | Where-Object { $_.attributes.eligible_for_bounty -eq $true }
                    $outScope = $scResp.data | Where-Object { $_.attributes.eligible_for_bounty -ne $true }
                    $inScopeTargets = @($inScope | ForEach-Object { $_.attributes.asset_identifier })
                    $outOfScope     = (@($outScope | ForEach-Object { $_.attributes.asset_identifier }) -join ", ")
                    $scopeText      = "In-scope: $($inScopeTargets -join ', ')"
                }
            }
        }
        'intigriti' {
            $igh  = & "$CredBase\Get-IntigritiToken.ps1"
            # Use UUID-based detail endpoint (list uses handle but detail uses UUID)
            $listResp = Invoke-RestMethod -Uri "https://api.intigriti.com/external/researcher/v1/programs?limit=200&offset=0" -Headers $igh -ErrorAction SilentlyContinue
            $progRec  = $listResp.records | Where-Object { $_.handle -eq $handle }
            if ($progRec) {
                $resp = Invoke-RestMethod -Uri "https://api.intigriti.com/external/researcher/v1/programs/$($progRec.id)" -Headers $igh -ErrorAction SilentlyContinue
                if ($resp) {
                    $policy = if ($resp.rulesOfEngagement -and $resp.rulesOfEngagement.content) { $resp.rulesOfEngagement.content.description } else { "" }
                    if ($resp.domains -and $resp.domains.content) {
                        $inScopeTargets = @($resp.domains.content | Where-Object { $_.tier.id -le 3 } | ForEach-Object { $_.endpoint })
                        $scopeText      = "In-scope: $($inScopeTargets -join ', ')"
                    }
                    # Extract required request header (e.g. X-Intigriti-Username:{Username})
                    if ($resp.rulesOfEngagement -and $resp.rulesOfEngagement.content -and $resp.rulesOfEngagement.content.testingRequirements) {
                        $reqHeader = $resp.rulesOfEngagement.content.testingRequirements.requestHeader
                        if ($reqHeader -and $reqHeader -match '^([^:]+):(.+)$') {
                            $hName  = $Matches[1]
                            $hValue = $Matches[2] -replace '\{Username\}', 'the operator' -replace '\{username\}', 'the operator'
                            $requestHeaders[$hName] = $hValue
                            Write-Host "  [+] Required header: $hName = $hValue" -ForegroundColor DarkCyan
                        }
                    }
                }
            }
        }
    }
} catch {
    Write-Warning "Scope fetch failed: $_ — will continue with manual target input"
}

if ($inScopeTargets.Count -eq 0) {
    Write-Host "  Could not auto-fetch scope. Enter a target URL/domain to test:" -ForegroundColor Yellow
    $manualTarget = Read-Host "Target (e.g. https://app.example.com)"
    $inScopeTargets = @($manualTarget)
}

Write-Host "  In-scope targets: $($inScopeTargets.Count)" -ForegroundColor Green
$inScopeTargets | ForEach-Object { Write-Host "    - $_" -ForegroundColor DarkCyan }
if ($outOfScope) { Write-Host "  Out-of-scope: $outOfScope" -ForegroundColor DarkGray }

# --- STAGE 3: RECON PLAN ------------------------------------------------------
$primaryTarget = $inScopeTargets[0]

if ($SkipRecon) {
    Write-Stage 3 "Skipping recon (SkipRecon=true)"
} else {
    Write-Stage 3 "Generating recon plan (reason model)"
    & "$scriptDir\Invoke-BugBountyRecon.ps1" `
        -Target $primaryTarget `
        -Scope $scopeText `
        -OutOfScope $outOfScope `
        -Model "reason"
    Write-Host ""
}

if (-not $AutoProceed) {
    $cont = Read-Host "Proceed with active scan? (y/n)"
    if ($cont -ne 'y') { Write-Host "Workflow paused. Resume with Invoke-BugBountyScan.ps1 manually."; return }
}

# --- STAGE 4: ACTIVE SCAN -----------------------------------------------------
Write-Stage 4 "Active scan ($ScanProfile profile)"

$findingsFile = & "$scriptDir\Invoke-BugBountyScan.ps1" `
    -Target         $primaryTarget `
    -ScanProfile    $ScanProfile `
    -ProgramHandle  $handle `
    -Platform       $plat `
    -RequestHeaders $requestHeaders

if (-not $findingsFile -or -not (Test-Path $findingsFile)) {
    Write-Error "Scan did not produce output file."
    return
}

# --- STAGE 5: REPORT WRITING --------------------------------------------------
Write-Stage 5 "Writing report (reason + redteam models)"

$reportResult = & "$scriptDir\Write-BugBountyReport.ps1" `
    -FindingsFile  $findingsFile `
    -ProgramHandle $handle `
    -Platform      $plat `
    -ProgramPolicy $policy

if (-not $reportResult) {
    Write-Host "[!] No reportable findings — nothing to submit." -ForegroundColor Yellow
    return
}

# --- STAGE 6: REVIEW + SUBMIT -------------------------------------------------
Write-Stage 6 "Review and submit"

Write-Host ""
Write-Host "Report written to: $($reportResult.markdown)" -ForegroundColor Cyan
Write-Host "Open it now to review before submission." -ForegroundColor Gray
Write-Host ""

if (-not $AutoSubmit -and -not $AutoProceed) {
    $review = Read-Host "Open report in notepad for review? (y/n)"
    if ($review -eq 'y') { Start-Process notepad $reportResult.markdown; Start-Sleep 2 }
}

for ($i = 0; $i -lt $reportResult.findings.Count; $i++) {
    $f = $reportResult.findings[$i]
    Write-Host ""
    Write-Host "Finding [$($i+1)/$($reportResult.findings.Count)]: $($f.finding.title) ($($f.finding.severity))" -ForegroundColor Cyan

    if ($AutoSubmit -or $AutoProceed) {
        $submit = 'y'
    } else {
        $submit = Read-Host "Submit this finding? (y/n/skip)"
    }

    if ($submit -eq 'y') {
        # Always dry-run unless explicitly confirmed
        Write-Host "  Dry run first..." -ForegroundColor Yellow
        & "$scriptDir\Submit-BugBountyReport.ps1" `
            -ReportFile    $reportResult.json `
            -FindingIndex  $i `
            -DryRun        $true

        $confirm = if ($AutoSubmit) { 'y' } elseif ($AutoProceed) { 'n' } else { Read-Host "  Looks good? Submit for real? (y/n)" }
        if ($confirm -eq 'y') {
            & "$scriptDir\Submit-BugBountyReport.ps1" `
                -ReportFile   $reportResult.json `
                -FindingIndex $i `
                -DryRun       $false
        }
    }
}

Write-Host ""
Write-Host "[+] Workflow complete." -ForegroundColor Green
