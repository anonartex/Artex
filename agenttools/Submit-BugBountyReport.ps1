<#
.SYNOPSIS
    Submits a bug bounty report to HackerOne or Intigriti via API.
.DESCRIPTION
    Takes the JSON payload from Write-BugBountyReport.ps1, lets you select which
    finding to submit, and posts it to the platform API.
    ALWAYS review the report before submitting — submissions cannot be unsent.
.PARAMETER ReportFile
    Path to the report JSON from Write-BugBountyReport.ps1
.PARAMETER FindingIndex
    Which finding to submit (0-based index). Default: 0
.PARAMETER DryRun
    Preview the submission payload without actually posting. Default: $true (safety)
.PARAMETER SeverityOverride
    Override the LLM-assigned severity (none|low|medium|high|critical)
.EXAMPLE
    # Always dry-run first
    .\Submit-BugBountyReport.ps1 -ReportFile .\reports\h1-security-report.json -FindingIndex 0 -DryRun $true
    # Then submit for real
    .\Submit-BugBountyReport.ps1 -ReportFile .\reports\h1-security-report.json -FindingIndex 0 -DryRun $false
#>
param(
    [Parameter(Mandatory)][string]$ReportFile,
    [int]$FindingIndex    = 0,
    [bool]$DryRun         = $true,
    [ValidateSet('','none','low','medium','high','critical')][string]$SeverityOverride = ''
)

$CredBase = Join-Path (Split-Path $PSScriptRoot -Parent) "local-ops\SecureCredentialManager"

if (-not (Test-Path $ReportFile)) { throw "Report file not found: $ReportFile" }
$report   = Get-Content $ReportFile -Raw | ConvertFrom-Json
$platform = $report.platform
$program  = $report.program

if ($FindingIndex -ge $report.findings.Count) {
    throw "FindingIndex $FindingIndex out of range (report has $($report.findings.Count) findings)"
}
$finding  = $report.findings[$FindingIndex]
$severity = if ($SeverityOverride) { $SeverityOverride } else { $finding.finding.severity.ToLower() }

Write-Host ""
Write-Host ("=" * 70) -ForegroundColor $(if ($DryRun) { 'Yellow' } else { 'Red' })
Write-Host " $(if ($DryRun) { 'DRY RUN — no submission' } else { '!!! LIVE SUBMISSION !!!' })" -ForegroundColor $(if ($DryRun) { 'Yellow' } else { 'Red' })
Write-Host ("=" * 70) -ForegroundColor $(if ($DryRun) { 'Yellow' } else { 'Red' })
Write-Host " Platform : $platform" -ForegroundColor Cyan
Write-Host " Program  : $program" -ForegroundColor Cyan
Write-Host " Finding  : $($finding.finding.title)" -ForegroundColor Cyan
Write-Host " Severity : $severity" -ForegroundColor Cyan
Write-Host " Target   : $($finding.target)" -ForegroundColor Cyan
Write-Host ""

# Extract title + body from report_text
$reportText = $finding.report_text
$titleLine  = ($reportText -split "`n" | Select-Object -First 1).TrimStart('#').Trim()
if (-not $titleLine) { $titleLine = $finding.finding.title }

switch ($platform) {

    # ─── HACKERONE ────────────────────────────────────────────────────────────
    'hackerone' {
        $h1h = & "$CredBase\Get-HackerOneToken.ps1"

        # Map severity string to H1 rating
        $h1Severity = switch ($severity) {
            'critical' { 'critical' }
            'high'     { 'high' }
            'medium'   { 'medium' }
            'low'      { 'low' }
            default    { 'medium' }
        }

        $body = @{
            data = @{
                type       = 'report'
                attributes = @{
                    title                        = $titleLine
                    vulnerability_information    = $reportText
                    impact                       = "See vulnerability_information above."
                    severity_rating              = $h1Severity
                }
                relationships = @{
                    program = @{
                        data = @{ type = 'program'; id = "h1:$program" }
                    }
                }
            }
        } | ConvertTo-Json -Depth 6 -Compress

        Write-Host "=== PAYLOAD (HackerOne) ===" -ForegroundColor DarkGray
        $body | ConvertFrom-Json | ConvertTo-Json -Depth 6 | Write-Host

        if (-not $DryRun) {
            try {
                $resp = Invoke-RestMethod -Uri 'https://api.hackerone.com/v1/reports' `
                    -Method POST -Headers $h1h -Body $body -ContentType 'application/json'
                $reportId  = $resp.data.id
                $reportUrl = "https://hackerone.com/reports/$reportId"
                Write-Host ""
                Write-Host "[+] SUBMITTED: $reportUrl" -ForegroundColor Green
                return $reportUrl
            } catch {
                Write-Error "HackerOne submission failed: $_"
            }
        }
    }

    # ─── INTIGRITI ────────────────────────────────────────────────────────────
    'intigriti' {
        $igh = & "$CredBase\Get-IntigritiToken.ps1"

        # Map severity to Intigriti severity ID
        $igSeverityId = switch ($severity) {
            'critical' { 5 }
            'high'     { 4 }
            'medium'   { 3 }
            'low'      { 2 }
            default    { 3 }
        }

        $body = @{
            programId              = $program
            title                  = $titleLine
            description            = $reportText
            severityId             = $igSeverityId
            type                   = 'bug_bounty'
        } | ConvertTo-Json -Compress

        Write-Host "=== PAYLOAD (Intigriti) ===" -ForegroundColor DarkGray
        $body | ConvertFrom-Json | ConvertTo-Json -Depth 4 | Write-Host

        if (-not $DryRun) {
            try {
                $resp = Invoke-RestMethod -Uri 'https://api.intigriti.com/external/researcher/v1/submissions' `
                    -Method POST -Headers $igh -Body $body -ContentType 'application/json'
                Write-Host ""
                Write-Host "[+] SUBMITTED — Response:" -ForegroundColor Green
                $resp | ConvertTo-Json -Depth 4 | Write-Host
                return $resp
            } catch {
                Write-Error "Intigriti submission failed: $_"
            }
        }
    }

    'hackenproof' {
        Write-Warning "HackenProof API is behind Cloudflare — automated submission not supported."
        Write-Host "Manual submission required at: https://hackenproof.com/programs/$program/reports/new" -ForegroundColor Yellow
        Write-Host "Report text copied above for paste." -ForegroundColor Gray
    }
}

if ($DryRun) {
    Write-Host ""
    Write-Host "[DRY RUN] To submit for real: -DryRun `$false" -ForegroundColor Yellow
}
