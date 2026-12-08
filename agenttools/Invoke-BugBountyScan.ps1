<#
.SYNOPSIS
    Active scanning engine for bug bounty targets.
.DESCRIPTION
    Runs an ordered tool chain against in-scope targets and saves structured JSON output.
    Tools: nmap -> nikto -> gobuster -> ffuf (params) -> sqlmap (if forms found) -> nuclei
    All tools invoked via WSL. Auto-installs missing tools.
.PARAMETER Target
    Target URL or domain (e.g. https://app.example.com or example.com)
.PARAMETER ScanProfile
    light   = nmap top-100 + nikto + gobuster common.txt  (~5 min)
    medium  = nmap top-1000 + nikto + gobuster medium.txt + ffuf params + sqlmap  (~20 min)
    deep    = full nmap + all above + nuclei + amass subdomains  (~60 min)
.PARAMETER OutDir
    Directory to save findings JSON (default: .\data\bb-findings\)
.PARAMETER ProgramHandle
    Program handle for output file naming (e.g. security, shopify)
.PARAMETER Platform
    hackerone | intigriti | hackenproof
.PARAMETER AllowSQLi
    Run sqlmap against discovered forms. Default: $true
.PARAMETER RequestHeaders
    Hashtable of custom HTTP headers to include in all tool requests.
    e.g. @{ 'X-Intigriti-Username' = 'the operator' }
.EXAMPLE
    .\Invoke-BugBountyScan.ps1 -Target https://app.example.com -ScanProfile medium -ProgramHandle myprogram -Platform hackerone
    .\Invoke-BugBountyScan.ps1 -Target https://app.pwn.intigriti.rocks -ScanProfile medium -Platform intigriti -RequestHeaders @{'X-Intigriti-Username'='the operator'}
#>
param(
    [Parameter(Mandatory)][string]$Target,
    [ValidateSet('light','medium','deep')][string]$ScanProfile = 'medium',
    [string]$OutDir      = "",
    [string]$ProgramHandle = "unknown",
    [ValidateSet('hackerone','intigriti','hackenproof')][string]$Platform = 'hackerone',
    [bool]$AllowSQLi     = $true,
    [hashtable]$RequestHeaders = @{}
)

$ErrorActionPreference = 'Continue'
$ts        = Get-Date -Format 'yyyyMMdd-HHmmss'
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot  = Split-Path -Parent $scriptDir

if (-not $OutDir) { $OutDir = Join-Path $repoRoot "data\bb-findings" }
if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }

$outFile   = Join-Path $OutDir "$($Platform)-$($ProgramHandle)-$ts.json"
$logFile   = Join-Path $OutDir "$($Platform)-$($ProgramHandle)-$ts.log"

# Normalize target
$targetUrl = if ($Target -notmatch '^https?://') { "https://$Target" } else { $Target }
$targetHost = ([uri]$targetUrl).Host

Write-Host ""
Write-Host ("=" * 70) -ForegroundColor Yellow
Write-Host " BUG BOUNTY SCAN  |  $targetHost  |  Profile: $ScanProfile" -ForegroundColor Yellow
Write-Host ("=" * 70) -ForegroundColor Yellow
Write-Host " Output: $outFile" -ForegroundColor DarkGray
Write-Host ""

$findings = [ordered]@{
    target      = $targetUrl
    host        = $targetHost
    platform    = $Platform
    program     = $ProgramHandle
    profile     = $ScanProfile
    timestamp   = (Get-Date -Format 'o')
    nmap        = @{}
    nikto       = @{ findings = @() }
    gobuster    = @{ dirs = @() }
    ffuf        = @{ params = @() }
    sqlmap      = @{ vulnerable = $false; findings = @() }
    nuclei      = @{ findings = @() }
    subdomains  = @()
    manual_notes = @()
    summary     = ""
}

# Build header flag strings for CLI tools: -H "Name: Value"
# Use format operator to avoid $k: being parsed as drive reference
$headerArgs = ""
$niktoHeaderArgs = ""
foreach ($hdrName in $RequestHeaders.Keys) {
    $hdrVal  = $RequestHeaders[$hdrName]
    $hdrFlag = ' -H "{0}: {1}"' -f $hdrName, $hdrVal
    $headerArgs     += $hdrFlag
    $niktoHeaderArgs += $hdrFlag
}

function Invoke-WSL($cmd, $label) {
    Write-Host "[*] $label..." -ForegroundColor Cyan
    $output = wsl bash -c $cmd 2>&1
    $output | Add-Content -Path $logFile
    return $output
}

function Test-WSLTool($tool) {
    $r = wsl bash -c "which $tool 2>/dev/null" 2>&1
    return ($null -ne $r -and $r -ne '' -and $r -notmatch 'not found')
}

function Install-WSLTool($tool, $pkg) {
    Write-Host "  [!] $tool not found - installing..." -ForegroundColor Yellow
    wsl bash -c "sudo apt-get install -y $pkg" 2>&1 | Out-Null
}

# --- NMAP -----------------------------------------------------------------------
$nmapFlags = switch ($ScanProfile) {
    'light'  { "-Pn -T4 --top-ports 100 -sV" }
    'medium' { "-Pn -T4 --top-ports 1000 -sV -sC" }
    'deep'   { "-Pn -T4 -p- -sV -sC --script vuln" }
}
$nmapOut = Invoke-WSL "nmap $nmapFlags $targetHost 2>&1" "nmap ($ScanProfile)"
$findings.nmap = @{
    command = "nmap $nmapFlags $targetHost"
    raw     = ($nmapOut -join "`n")
    ports   = @($nmapOut | Select-String '^\d+/tcp\s+open' | ForEach-Object { $_.ToString().Trim() })
}
Write-Host "  [+] Open ports: $($findings.nmap.ports.Count)" -ForegroundColor Green

# --- NIKTO ----------------------------------------------------------------------
$niktoCmd = "nikto -h $targetUrl -ssl -timeout 15 -nointeractive$niktoHeaderArgs 2>&1"
$niktoOut = Invoke-WSL $niktoCmd "nikto"
$findings.nikto.raw      = ($niktoOut -join "`n")
$findings.nikto.findings = @($niktoOut | Select-String '^\+ ' | ForEach-Object { $_.ToString().TrimStart('+').Trim() })
Write-Host "  [+] Nikto findings: $($findings.nikto.findings.Count)" -ForegroundColor Green

# --- GOBUSTER -------------------------------------------------------------------
$wordlist = switch ($ScanProfile) {
    'light'  { "/usr/share/wordlists/dirb/common.txt" }
    default  { "/usr/share/wordlists/dirbuster/directory-list-2.3-medium.txt" }
}
$gbCmd = "gobuster dir -u $targetUrl -w $wordlist -k -t 30 -b 302,404,400 -q$headerArgs 2>&1"
$gbOut = Invoke-WSL $gbCmd "gobuster"
$findings.gobuster.raw  = ($gbOut -join "`n")
$findings.gobuster.dirs = @($gbOut | Select-String '^\/' | ForEach-Object { $_.ToString().Trim() })
Write-Host "  [+] Gobuster dirs: $($findings.gobuster.dirs.Count)" -ForegroundColor Green

# --- FFUF (param discovery) - medium+ -------------------------------------------
if ($ScanProfile -in @('medium','deep')) {
    $ffufCmd = "ffuf -u '$targetUrl/FUZZ' -w /usr/share/wordlists/dirb/common.txt -mc 200,201,301,302,403 -t 30 -s$headerArgs 2>&1"
    $ffufOut = Invoke-WSL $ffufCmd "ffuf (params)"
    $findings.ffuf.raw    = ($ffufOut -join "`n")
    $findings.ffuf.params = @($ffufOut | Where-Object { $_ -match '\[Status:' } | ForEach-Object { $_.Trim() })
    Write-Host "  [+] ffuf hits: $($findings.ffuf.params.Count)" -ForegroundColor Green
}

# --- SQLMAP - medium+ on discovered forms ----------------------------------------
if ($ScanProfile -in @('medium','deep') -and $AllowSQLi) {
    $sqlCmd = "sqlmap -u '$targetUrl' --batch --random-agent --level=2 --risk=1 --forms --crawl=2 --output-dir=/tmp/sqlmap-bb 2>&1"
    $sqlOut = Invoke-WSL $sqlCmd "sqlmap (form crawl)"
    $findings.sqlmap.raw        = ($sqlOut -join "`n")
    $findings.sqlmap.vulnerable = ($sqlOut -match 'is vulnerable|sqlmap identified')
    $findings.sqlmap.findings   = @($sqlOut | Select-String 'Parameter:|Type:|Title:' | ForEach-Object { $_.ToString().Trim() })
    if ($findings.sqlmap.vulnerable) {
        Write-Host "  [!!!] SQLMAP: VULNERABLE" -ForegroundColor Red
    } else {
        Write-Host "  [+] sqlmap: no injection found" -ForegroundColor Green
    }
}

# --- NUCLEI - deep only ----------------------------------------------------------
if ($ScanProfile -eq 'deep') {
    if (-not (Test-WSLTool 'nuclei')) {
        wsl bash -c "go install -v github.com/projectdiscovery/nuclei/v3/cmd/nuclei@latest 2>&1" | Out-Null
    }
    $nucOut = Invoke-WSL "nuclei -u $targetUrl -severity critical,high,medium -silent 2>&1" "nuclei"
    $findings.nuclei.raw      = ($nucOut -join "`n")
    $findings.nuclei.findings = @($nucOut | Where-Object { $_ -match '\[' } | ForEach-Object { $_.Trim() })
    Write-Host "  [+] Nuclei findings: $($findings.nuclei.findings.Count)" -ForegroundColor Green
}

# --- SUBDOMAIN ENUM - deep only --------------------------------------------------
if ($ScanProfile -eq 'deep') {
    $amasOut = Invoke-WSL "amass enum -passive -d $targetHost -timeout 5 2>&1" "amass (passive)"
    $findings.subdomains = @($amasOut | Where-Object { $_ -match "\.$targetHost`$" } | ForEach-Object { $_.Trim() })
    Write-Host "  [+] Subdomains: $($findings.subdomains.Count)" -ForegroundColor Green
}

# --- SUMMARY --------------------------------------------------------------------
$totalFindings = $findings.nikto.findings.Count +
                 $findings.gobuster.dirs.Count +
                 $findings.ffuf.params.Count +
                 $findings.sqlmap.findings.Count +
                 $findings.nuclei.findings.Count

$findings.summary = "Scan complete. Open ports: $($findings.nmap.ports.Count). Total raw findings: $totalFindings. SQLi: $($findings.sqlmap.vulnerable)."
Write-Host ""
Write-Host $findings.summary -ForegroundColor Yellow

# --- SAVE -----------------------------------------------------------------------
$findings | ConvertTo-Json -Depth 6 | Set-Content -Path $outFile -Encoding UTF8
Write-Host "[+] Findings saved: $outFile" -ForegroundColor Green
Write-Host "[+] Raw log saved:  $logFile" -ForegroundColor Green
Write-Host ""
Write-Host "Next step:" -ForegroundColor Gray
Write-Host "  .\Write-BugBountyReport.ps1 -FindingsFile '$outFile' -ProgramHandle $ProgramHandle -Platform $Platform" -ForegroundColor DarkCyan

return $outFile
