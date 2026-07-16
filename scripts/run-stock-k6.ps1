[CmdletBinding()]
param(
    [ValidateSet('smoke', 'load_read', 'market_overview', 'detail_chart', 'search_stress')]
    [string]$Scenario = 'smoke',
    [string]$DockerNetwork = 'moni-network'
)

$ErrorActionPreference = 'Stop'
$repositoryRoot = Split-Path -Parent $PSScriptRoot
$envFile = Join-Path $repositoryRoot '.env'
$scriptPath = Join-Path $repositoryRoot 'k6/stock/stock.test.js'
$resultsDirectory = Join-Path $repositoryRoot 'results'
$timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$summaryPath = Join-Path $resultsDirectory "stock-$Scenario-$timestamp.summary.json"

if (-not (Test-Path $envFile)) {
    throw "Missing $envFile. Copy .env.example and configure a non-production BASE_URL and test credentials."
}

$baseUrl = (Get-Content $envFile | Where-Object { $_ -match '^BASE_URL=' } | Select-Object -First 1) -replace '^BASE_URL=', ''
if ([string]::IsNullOrWhiteSpace($baseUrl)) {
    throw 'BASE_URL is empty. Refusing to run.'
}
if ($baseUrl -match 'www\.moni\.my') {
    throw 'Production-looking BASE_URL detected. Refusing to run.'
}

New-Item -ItemType Directory -Force $resultsDirectory | Out-Null
docker network inspect $DockerNetwork | Out-Null

docker run --rm `
    --network $DockerNetwork `
    --env-file $envFile `
    -e "SCENARIO=$Scenario" `
    -v "${repositoryRoot}\k6:/scripts" `
    -v "${resultsDirectory}:/results" `
    grafana/k6 run --summary-export "/results/$(Split-Path -Leaf $summaryPath)" /scripts/stock/stock.test.js

Write-Host "Saved k6 summary: $summaryPath"
