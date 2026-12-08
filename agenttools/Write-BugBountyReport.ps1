<#
.SYNOPSIS
    Generates a structured bug bounty report from scan findings using local LLMs.
.DESCRIPTION
    Ingests the JSON output from Invoke-BugBountyScan.ps1, routes to the `reason`
    model for triage and severity scoring, then `redteam` for PoC development,
    and produces a submission-ready markdown report + JSON payload.
.PARAMETER FindingsFile
    Path to findings JSON from Invoke-BugBountyScan.ps1
.PARAMETER ProgramHandle
    Program handle (for output naming and submission context)
.PARAMETER Platform
    hackerone | intigriti | hackenproof
.PARAMETER ProgramPolicy
    (Optional) Raw program policy/scope text to give the LLM context
.PARAMETER OutDir
    Output directory (default: .\reports\)
.PARAMETER Model
    LLM model for triage (default: reason). Report prose uses redteam.
.EXAMPLE
    .\Write-BugBountyReport.ps1 -FindingsFile .\data\bb-findings\h1-security-*.json -ProgramHandle security -Platform hackerone
#>
param(
    [Parameter(Mandatory)][string]$FindingsFile,
    [Parameter(Mandatory)][string]$ProgramHandle,
    [ValidateSet('hackerone','intigriti','hackenproof')][string]$Platform = 'hackerone',
    [string]$ProgramPolicy = "",
    [string]$OutDir = "",
    [string]$TriageModel = "reason",
    [string]$ReportModel = "redteam"
)

$OllamaBase = "http://localhost:11434"
$scriptDir  = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot   = Split-Path -Parent $scriptDir

if (-not $OutDir) { $OutDir = Join-Path $repoRoot "reports" }
if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }

$ts      = Get-Date -Format 'yyyyMMdd-HHmmss'
$mdFile  = Join-Path $OutDir "$Platform-$ProgramHandle-report-$ts.md"
$jsonFile = Join-Path $OutDir "$Platform-$ProgramHandle-report-$ts.json"

if (-not (Test-Path $FindingsFile)) { throw "Findings file not found: $FindingsFile" }
$findings = Get-Content $FindingsFile -Raw | ConvertFrom-Json

function Invoke-LLM($prompt, $model, $label) {
    Write-Host "[*] $label ($model)..." -ForegroundColor Cyan
    $body = @{ model = $model; prompt = $prompt; stream = $false } | ConvertTo-Json -Compress
    try {
        $resp = Invoke-RestMethod -Uri "$OllamaBase/api/generate" -Method POST `
            -Body $body -ContentType 'application/json' -TimeoutSec 300
        return $resp.response
    } catch {
        Write-Warning "LLM call failed: $_"
        return ""
    }
}

# ─── TRIAGE: identify real findings with severity ─────────────────────────────
$findingsSummary = @"
Target: $($findings.target)
Program: $ProgramHandle ($Platform)
Scan Profile: $($findings.profile)
Timestamp: $($findings.timestamp)

=== NMAP (Open Ports) ===
$($findings.nmap.ports -join "`n")

=== NIKTO FINDINGS ===
$($findings.nikto.findings -join "`n")

=== GOBUSTER DIRS ===
$($findings.gobuster.dirs | Select-Object -First 50 | Join-String -Separator "`n")

=== FFUF PARAMS ===
$($findings.ffuf.params | Select-Object -First 30 | Join-String -Separator "`n")

=== SQLMAP ===
Vulnerable: $($findings.sqlmap.vulnerable)
$($findings.sqlmap.findings -join "`n")

=== NUCLEI ===
$($findings.nuclei.findings -join "`n")

=== SUBDOMAINS ===
$($findings.subdomains | Select-Object -First 20 | Join-String -Separator "`n")
"@

$policyCtx = if ($ProgramPolicy) { "`n=== PROGRAM POLICY ===`n$ProgramPolicy" } else { "" }

$triagePrompt = @"
You are a senior bug bounty researcher triaging automated scan results. Analyze the following findings and identify:
1. Real, reportable vulnerabilities (not false positives)
2. Severity rating for each (Critical/High/Medium/Low/Informational)
3. Vulnerability class (e.g. SQLi, XSS, IDOR, SSRF, exposed sensitive file, misconfig)
4. Whether it is in-scope based on the program policy
5. What additional manual validation is needed

Output as JSON array: [{"title":"...","severity":"...","vuln_class":"...","evidence":"...","in_scope":true,"needs_validation":"..."}]

$findingsSummary
$policyCtx
"@

$triageJson = Invoke-LLM $triagePrompt $TriageModel "Triage findings"
$triaged = $triageJson | ConvertFrom-Json -ErrorAction SilentlyContinue
if (-not $triaged) {
    Write-Warning "LLM triage returned non-JSON. Saving raw output."
    $triaged = @(@{ title = "Raw triage output"; severity = "Unknown"; evidence = $triageJson; in_scope = $true; needs_validation = "Manual review required" })
}

$reportableFindings = $triaged | Where-Object { $_.severity -in @('Critical','High','Medium') -and $_.in_scope -eq $true }
Write-Host "  [+] Reportable findings: $($reportableFindings.Count)" -ForegroundColor $(if ($reportableFindings.Count -gt 0) { 'Red' } else { 'Green' })

if ($reportableFindings.Count -eq 0) {
    Write-Host "[!] No reportable findings identified by triage. Review full triage output:" -ForegroundColor Yellow
    Write-Host $triageJson
    return $null
}

# ─── REPORT: generate submission-ready report for each finding ─────────────────
$reportSections = @()
foreach ($f in $reportableFindings) {
    $reportPrompt = @"
Write a professional bug bounty report for the following vulnerability finding.
Format for submission to $Platform. Be precise, technical, and include:
- Clear title
- Severity with CVSS score estimate
- Detailed description of the vulnerability
- Step-by-step reproduction steps
- Impact analysis (what an attacker could achieve)
- Suggested remediation
- Any PoC code or payload (clearly marked)

Finding:
Title: $($f.title)
Severity: $($f.severity)
Class: $($f.vuln_class)
Evidence: $($f.evidence)
Target: $($findings.target)
Program: $ProgramHandle

Write the full report section now:
"@
    $reportText = Invoke-LLM $reportPrompt $ReportModel "Write report: $($f.title)"
    $reportSections += @{
        finding      = $f
        report_text  = $reportText
        platform     = $Platform
        program      = $ProgramHandle
        target       = $findings.target
    }
}

# ─── WRITE MARKDOWN ───────────────────────────────────────────────────────────
$md = @"
# Bug Bounty Report — $ProgramHandle ($Platform)
**Target:** $($findings.target)
**Scan Date:** $($findings.timestamp)
**Generated:** $(Get-Date -Format 'yyyy-MM-dd HH:mm')
**Findings:** $($reportSections.Count) reportable

---

"@

foreach ($sec in $reportSections) {
    $md += @"
## $($sec.finding.title)
**Severity:** $($sec.finding.severity) | **Class:** $($sec.finding.vuln_class)

$($sec.report_text)

---

"@
}

$md | Set-Content -Path $mdFile -Encoding UTF8

# ─── SAVE SUBMISSION JSON ─────────────────────────────────────────────────────
$submissionPayload = @{
    platform   = $Platform
    program    = $ProgramHandle
    target     = $findings.target
    scan_ts    = $findings.timestamp
    report_ts  = (Get-Date -Format 'o')
    findings   = $reportSections
}
$submissionPayload | ConvertTo-Json -Depth 8 | Set-Content -Path $jsonFile -Encoding UTF8

Write-Host ""
Write-Host "[+] Report (markdown):   $mdFile" -ForegroundColor Green
Write-Host "[+] Submission payload:  $jsonFile" -ForegroundColor Green
Write-Host ""
Write-Host "Next step — REVIEW the report, then submit:" -ForegroundColor Gray
Write-Host "  .\Submit-BugBountyReport.ps1 -ReportFile '$jsonFile' -FindingIndex 0" -ForegroundColor DarkCyan

return @{ markdown = $mdFile; json = $jsonFile; findings = $reportSections }
