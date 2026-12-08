<#
.SYNOPSIS
    Discovers and scores bug bounty programs across HackerOne and Intigriti.
.DESCRIPTION
    Queries both platforms, normalizes into a common schema, scores each program
    based on bounty amounts, scope quality, and testability with our tool stack,
    then outputs a ranked list.
.PARAMETER Platform
    Which platforms to query: All, HackerOne, Intigriti (default: All)
.PARAMETER MinBounty
    Minimum max-bounty to include (USD equivalent, default: 100)
.PARAMETER BountyOnly
    Skip VDP programs (no monetary bounty). Default: $true
.PARAMETER Top
    Return only the top N programs by score (default: 20)
.PARAMETER OutFile
    Save normalized JSON to this path (optional)
.EXAMPLE
    .\Get-BugBountyPrograms.ps1 -MinBounty 500 -Top 10
    .\Get-BugBountyPrograms.ps1 -Platform Intigriti -BountyOnly $false -OutFile .\data\programs.json
#>
param(
    [ValidateSet('All','HackerOne','Intigriti')][string]$Platform = 'All',
    [int]$MinBounty = 100,
    [bool]$BountyOnly = $true,
    [int]$Top = 20,
    [string]$OutFile = ""
)

$CredBase = Join-Path (Split-Path $PSScriptRoot -Parent) "local-ops\SecureCredentialManager"
$programs  = [System.Collections.Generic.List[hashtable]]::new()

function ConvertTo-USD($value, $currency) {
    # Rough conversion — EUR/GBP to USD
    switch ($currency.ToUpper()) {
        'EUR' { return [int]($value * 1.08) }
        'GBP' { return [int]($value * 1.26) }
        default { return [int]$value }
    }
}

function Get-ProgramScore($p) {
    $score = 0
    # Bounty value
    if ($p.maxBountyUSD -ge 10000) { $score += 8 }
    elseif ($p.maxBountyUSD -ge 5000) { $score += 6 }
    elseif ($p.maxBountyUSD -ge 1000) { $score += 4 }
    elseif ($p.maxBountyUSD -ge 500)  { $score += 2 }
    elseif ($p.maxBountyUSD -ge 100)  { $score += 1 }
    # Paid bounty (not VDP)
    if ($p.type -eq 'BugBounty') { $score += 4 }
    # Open/active
    if ($p.status -eq 'Open') { $score += 2 }
    # Has scannable web scope
    $webScopes = $p.scopes | Where-Object { $_.type -in @('url','domain','web') }
    $score += [Math]::Min($webScopes.Count, 3)
    # Specific (non-wildcard) targets are easier/faster to test
    $specific = $webScopes | Where-Object { $_.value -notmatch '^\*\.' }
    $score += [Math]::Min($specific.Count, 2)
    return $score
}

# ─── HackerOne ───────────────────────────────────────────────────────────────
if ($Platform -in @('All','HackerOne')) {
    Write-Host "[*] Querying HackerOne..." -ForegroundColor Cyan
    try {
        $h1h = & "$CredBase\Get-HackerOneToken.ps1"
        $page = 1; $pageSize = 100; $hasMore = $true
        while ($hasMore) {
            $uri  = "https://api.hackerone.com/v1/hackers/programs?page[number]=$page&page[size]=$pageSize"
            $resp = Invoke-RestMethod -Uri $uri -Headers $h1h
            foreach ($item in $resp.data) {
                $attr = $item.attributes
                $offBounty = $attr.offers_bounties -eq $true
                if ($BountyOnly -and -not $offBounty) { continue }
                # H1 basic listing doesn't include bounty amounts — tag for detail fetch
                $p = @{
                    platform     = 'hackerone'
                    id           = $item.id
                    handle       = $attr.handle
                    name         = $attr.name
                    type         = $(if ($offBounty) { 'BugBounty' } else { 'VDP' })
                    status       = $(if ($attr.submission_state -eq 'open') { 'Open' } else { 'Paused' })
                    minBountyUSD = 0
                    maxBountyUSD = 0
                    currency     = $(if ($attr.currency) { $attr.currency.ToUpper() } else { 'USD' })
                    scopes       = @()
                    detailUrl    = "https://hackerone.com/$($attr.handle)"
                    score        = 0
                }
                $programs.Add($p)
            }
            $hasMore = ($resp.links.next -ne $null) -and ($resp.data.Count -eq $pageSize)
            $page++
        }
        Write-Host "  [+] HackerOne: $($programs | Where-Object { $_.platform -eq 'hackerone' } | Measure-Object | Select-Object -Exp Count) programs loaded" -ForegroundColor Green
    } catch {
        Write-Warning "HackerOne query failed: $_"
    }
}

# ─── Intigriti ───────────────────────────────────────────────────────────────
if ($Platform -in @('All','Intigriti')) {
    Write-Host "[*] Querying Intigriti..." -ForegroundColor Cyan
    try {
        $igh = & "$CredBase\Get-IntigritiToken.ps1"
        $limit = 100; $offset = 0; $hasMore = $true
        while ($hasMore) {
            $uri  = "https://api.intigriti.com/external/researcher/v1/programs?limit=$limit&offset=$offset"
            $resp = Invoke-RestMethod -Uri $uri -Headers $igh
            foreach ($item in $resp.records) {
                $isBounty = $item.type.value -eq 'Bug Bounty'
                if ($BountyOnly -and -not $isBounty) { continue }
                $maxUSD = ConvertTo-USD $item.maxBounty.value $item.maxBounty.currency
                if ($maxUSD -lt $MinBounty) { continue }
                $p = @{
                    platform     = 'intigriti'
                    id           = $item.id
                    handle       = $item.handle
                    name         = $item.name
                    type         = if ($isBounty) { 'BugBounty' } else { 'VDP' }
                    status       = $item.status.value
                    minBountyUSD = ConvertTo-USD $item.minBounty.value $item.minBounty.currency
                    maxBountyUSD = $maxUSD
                    currency     = $item.maxBounty.currency
                    scopes       = @()
                    detailUrl    = $item.webLinks.detail
                    score        = 0
                }
                $programs.Add($p)
            }
            $hasMore = ($resp.records.Count -eq $limit)
            $offset += $limit
        }
        Write-Host "  [+] Intigriti: $($programs | Where-Object { $_.platform -eq 'intigriti' } | Measure-Object | Select-Object -Exp Count) programs loaded" -ForegroundColor Green
    } catch {
        Write-Warning "Intigriti query failed: $_"
    }
}

# ─── Score + rank ─────────────────────────────────────────────────────────────
foreach ($p in $programs) {
    $p.score = Get-ProgramScore $p
}

$ranked = $programs |
    Where-Object { $_.maxBountyUSD -ge $MinBounty -or $_.platform -eq 'hackerone' } |
    Sort-Object -Property score -Descending |
    Select-Object -First $Top

# ─── Display ──────────────────────────────────────────────────────────────────
Write-Host ""
Write-Host ("=" * 72) -ForegroundColor Yellow
Write-Host " TOP $Top BUG BOUNTY PROGRAMS (scored for our tool stack)" -ForegroundColor Yellow
Write-Host ("=" * 72) -ForegroundColor Yellow

$i = 1
foreach ($p in $ranked) {
    $bountyStr   = if ($p.maxBountyUSD -gt 0) { "up to `$$($p.maxBountyUSD)" } else { "bounty (amount TBD)" }
    Write-Host "`n[$i] " -NoNewline -ForegroundColor White
    Write-Host "$($p.name)" -ForegroundColor Cyan -NoNewline
    Write-Host "  |  $($p.platform.ToUpper().PadRight(10))  |  Score: $($p.score)  |  $bountyStr" -ForegroundColor Gray
    Write-Host "    Handle: $($p.handle)   Status: $($p.status)   Type: $($p.type)" -ForegroundColor DarkGray
    Write-Host "    $($p.detailUrl)" -ForegroundColor DarkGray
    $i++
}

Write-Host ""

# ─── Save output ──────────────────────────────────────────────────────────────
if ($OutFile) {
    $ranked | ConvertTo-Json -Depth 5 | Set-Content -Path $OutFile -Encoding UTF8
    Write-Host "[+] Saved $($ranked.Count) programs to: $OutFile" -ForegroundColor Green
}

return $ranked
