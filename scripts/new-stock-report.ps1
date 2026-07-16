[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$SummaryPath
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path $SummaryPath)) {
    throw "Summary file not found: $SummaryPath"
}

$summary = Get-Content -Raw $SummaryPath | ConvertFrom-Json
$reportPath = [System.IO.Path]::ChangeExtension($SummaryPath, '.report.md')
$metrics = $summary.metrics
$checks = $summary.root_group.checks
$summaryBaseName = [System.IO.Path]::GetFileNameWithoutExtension($SummaryPath)
$scenarioName = 'unknown'
if ($summaryBaseName -match '^stock-(.+)-\d{8}-\d{6}\.summary$') {
    $scenarioName = $Matches[1]
}

function Get-MetricValue([string]$metricName, [string]$valueName) {
    $metricProperty = $metrics.PSObject.Properties[$metricName]
    if ($null -eq $metricProperty) { return 'n/a' }

    $metric = $metricProperty.Value
    if ($null -eq $metric) { return 'n/a' }

    $property = $metric.PSObject.Properties[$valueName]
    if ($null -eq $property -and $valueName -eq 'rate') {
        $property = $metric.PSObject.Properties['value']
    }
    if ($null -eq $property) { return 'n/a' }

    return [math]::Round([double]$property.Value, 2)
}

function Get-CheckCount([string]$checkName, [string]$fieldName) {
    $checkProperty = $checks.PSObject.Properties[$checkName]
    if ($null -eq $checkProperty) { return 'n/a' }

    $check = $checkProperty.Value
    $property = $check.PSObject.Properties[$fieldName]
    if ($null -eq $property) { return 'n/a' }

    return $property.Value
}

$content = @"
# Stock k6 실행 초안 보고서

- 결과 파일: ``$SummaryPath``
- 생성 시각: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss K')
- 해석 주의: chart/top-volume 결과는 KIS 외부 의존성 부하이므로 캐시 조회 처리량과 합산하지 않는다.
- 실행 경로: `C:\spring\moni-loadtest\scripts\run-stock-k6.ps1 -Scenario $scenarioName`

| 지표 | 값 |
| --- | ---: |
| HTTP 요청 수 | $(Get-MetricValue 'http_reqs' 'count') |
| HTTP 요청률 (req/s) | $(Get-MetricValue 'http_reqs' 'rate') |
| HTTP p95 (ms) | $(Get-MetricValue 'http_req_duration' 'p(95)') |
| HTTP p99 (ms) | $(Get-MetricValue 'http_req_duration' 'p(99)') |
| HTTP 실패율 | $(Get-MetricValue 'http_req_failed' 'rate') |
| Check 통과율 | $(Get-MetricValue 'checks' 'rate') |
| 검색 p95 (ms) | $(Get-MetricValue 'stock_search_duration_ms' 'p(95)') |
| 차트 p95 (ms) | $(Get-MetricValue 'stock_chart_duration_ms' 'p(95)') |
| Stock 오류율 | $(Get-MetricValue 'stock_error_rate' 'rate') |

## Check 결과

| 항목 | pass | fail |
| --- | ---: | ---: |
| load/detail [200|404] | $(Get-CheckCount 'load/detail [200|404]' 'passes') | $(Get-CheckCount 'load/detail [200|404]' 'fails') |
| load/chart [200|404] | $(Get-CheckCount 'load/chart [200|404]' 'passes') | $(Get-CheckCount 'load/chart [200|404]' 'fails') |
| load/search [200] | $(Get-CheckCount 'load/search [200]' 'passes') | $(Get-CheckCount 'load/search [200]' 'fails') |
| load/themes [200] | $(Get-CheckCount 'load/themes [200]' 'passes') | $(Get-CheckCount 'load/themes [200]' 'fails') |
| load/top-volume [200] | $(Get-CheckCount 'load/top-volume [200]' 'passes') | $(Get-CheckCount 'load/top-volume [200]' 'fails') |

## 해석 메모

1. 실행 시나리오와 대상 환경(게이트웨이, Redis/KIS cache warm 상태)을 기록한다.
2. 임계값 충족 여부와 실패 응답 코드를 원본 k6 요약 및 서비스 관측값으로 교차 검증한다.
3. 병목 원인은 gateway, Redis, PostgreSQL, KIS 중 관측 근거가 있는 경우에만 결론으로 표시한다.
"@

Set-Content -Path $reportPath -Value $content -Encoding utf8
Write-Host "Created report draft: $reportPath"
