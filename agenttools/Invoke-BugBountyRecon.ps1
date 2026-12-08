<#
.SYNOPSIS
    Generate a structured bug bounty recon and attack surface plan for a target.
.PARAMETER Target
    Target domain or URL (e.g., example.com or https://app.example.com).
.PARAMETER Scope
    In-scope assets description (e.g., "*.example.com, api.example.com, iOS app").
.PARAMETER TechStack
    Known technologies (e.g., "React frontend, Node.js API, AWS, Cloudflare").
.PARAMETER OutOfScope
    Out of scope assets or attack types.
.PARAMETER ContextFile
    Path to an engagement context JSON file (see engagements/sample.json).
.PARAMETER Model
    Model to use (default: reason for structured recon planning).
#>
param(
    [Parameter(Mandatory)][string]$Target,
    [string]$Scope = "All assets under target domain",
    [string]$TechStack = "Unknown",
    [string]$OutOfScope = "None specified",
    [string]$ContextFile = "",
    [string]$Model = "reason"
)

$promptPaths = @(
    (Join-Path $PSScriptRoot "..\..\RedTeam\prompts\bug-bounty-recon.txt"),
    "C:\Users\the operator\OneDrive\Documents\Code\Agents\RedTeam\prompts\bug-bounty-recon.txt"
)
$PromptTemplate = $null
foreach ($p in $promptPaths) {
    if (Test-Path $p) { $PromptTemplate = Get-Content $p -Raw; break }
}
if (-not $PromptTemplate) { Write-Error "Could not find bug-bounty-recon.txt prompt template."; return }

$extraContext = ""
if ($ContextFile -and (Test-Path $ContextFile)) {
    $ctx = Get-Content $ContextFile -Raw | ConvertFrom-Json -ErrorAction SilentlyContinue
    if ($ctx) { $extraContext = ($ctx | ConvertTo-Json -Depth 5) }
}

$prompt = $PromptTemplate `
    -replace '\{\{TARGET\}\}', $Target `
    -replace '\{\{SCOPE\}\}', $Scope `
    -replace '\{\{TECH_STACK\}\}', $TechStack `
    -replace '\{\{OOS\}\}', $OutOfScope

if ($extraContext) { $prompt += "`n`nEngagement context:`n$extraContext" }

Write-Host "Bug bounty recon plan for: $Target" -ForegroundColor Green
Write-Host "Sending to Foundry Qwen (fallback: $Model)" -ForegroundColor Cyan
Write-Host ("-" * 60)

& (Join-Path $PSScriptRoot "Invoke-FoundryQwen.ps1") -Prompt $prompt -FallbackModel $Model -TimeoutMs 180000
