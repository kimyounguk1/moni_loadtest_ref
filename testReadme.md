# MONI 주식 부하 테스트 자동화 포트폴리오 노트

이 문서는 `stock-service` 부하 테스트를 AI 에이전트로 분업해 자동화한 과정을 바로 설명할 수 있도록 정리한 문서입니다.

## 목표

- 단순히 k6 스크립트를 실행하는 수준이 아니라, 서비스 코드를 읽고 부하 시나리오를 설계한 뒤 실행과 보고까지 분리한다.
- 캐시 히트 경로와 외부 API 의존 경로를 분리해서 병목 지점을 구분한다.
- 에이전트마다 모델과 책임을 다르게 둬서, 고비용 추론은 설계 단계에만 쓰고 실행 단계는 저비용 모델로 처리한다.

## 왜 에이전트를 나눴는가

한 에이전트가 설계, 실행, 분석을 모두 맡으면 컨텍스트가 커지고 판단이 섞입니다.  
이 프로젝트는 그 문제를 일부러 분리했습니다.

- 시나리오 설계자는 서비스 코드를 분석해서 “무엇을 얼마나 때릴지”만 결정한다.
- 실행자는 승인된 시나리오를 Docker k6로 재현한다.
- 최종 보고자는 결과 JSON과 서비스 특성을 대조해서 “무엇이 병목인지”만 정리한다.

이렇게 나누면 다음 장점이 있습니다.

- 설계 단계에서는 도메인 이해도가 높은 모델을 써서 시나리오 품질을 올린다.
- 실행 단계에서는 가벼운 모델을 써서 토큰과 비용을 아낀다.
- 분석 단계에서는 다시 고추론 모델을 써서 결과 해석의 품질을 올린다.

## 에이전트 구성

| 역할 | 모델 | 이유 | 책임 |
| --- | --- | --- | --- |
| 시나리오 설계자 | `gpt-5.6` | 서비스 코드/문서 해석, 병목 가설 수립에 추론량이 필요함 | stock-service 분석, k6 시나리오 분해, 안전한 임계값 제안 |
| 테스트 실행자 | `gpt-5.6-terra` | 실행 자체는 추론보다 절차 수행이 중요함 | Docker k6 실행, summary JSON 저장, 실패 시 원인 분류 |
| 최종 보고자 | `gpt-5.6` | 결과 해석과 병목 판단은 다시 높은 추론이 필요함 | 결과 요약, 병목 지점 정리, 개선 우선순위 작성 |

## 시나리오 설계 원칙

`stock-service`는 단순 조회 서비스처럼 보이지만, 실제로는 캐시 여부와 외부 KIS 호출 여부에 따라 특성이 달라집니다.  
그래서 부하를 한 덩어리로 보지 않고, 경로별로 분리했습니다.

### 1. `smoke`

- 목적: 전체 경로가 정상 응답하는지 빠르게 검증
- 구성: `themes`, `top-volume`, `search`, `detail`, `chart`를 한 번씩 확인
- 포인트: “기능이 깨졌는가”와 “성능이 느린가”를 분리해서 본다

### 2. `market_overview`

- 목적: 홈 화면 진입 패턴 검증
- 구성: `themes` + `top-volume` 배치 호출 후 키워드 검색
- 포인트:
  - `themes`는 Redis 캐시 기반이라 상대적으로 안정적
  - `top-volume`은 매 요청 KIS 의존성이 있어 외부 제한에 민감함
  - 이 시나리오로 “캐시 경로는 괜찮은데 외부 API 경로가 무너지는지”를 본다

### 3. `detail_chart`

- 목적: 종목 상세 진입 + 차트 조회 병목 확인
- 구성: `/:ticker`와 `/:ticker/chart`를 배치 호출
- 포인트:
  - 종목 상세는 비교적 가볍고
  - 차트는 캐시 없이 KIS 실호출이어서 지연이 튀기 쉽다
  - 그래서 이 시나리오는 외부 의존성 한계를 드러내는 용도다

### 4. `search_stress`

- 목적: 검색 경로 자체의 병목 확인
- 구성: 키워드와 페이지를 바꿔가며 검색 반복
- 포인트:
  - 검색 응답시간, DB/캐시 hit ratio, gateway 처리량을 따로 본다
  - 실제로 이번 smoke에서도 가장 먼저 느려진 축이 검색이었다

## 이번 실행에서 확인한 결과

실행 명령:

```powershell
C:\WINDOWS\System32\WindowsPowerShell\v1.0\powershell.exe -ExecutionPolicy Bypass -File .\scripts\run-stock-k6.ps1 -Scenario smoke
```

생성 파일:

- `results/stock-smoke-20260716-151337.summary.json`
- `results/stock-smoke-20260716-151337.summary.report.md`

결과 요약:

- HTTP 요청 수: `63`
- HTTP 요청률: `1.24 req/s`
- HTTP p95: `2299.47 ms`
- 검색 p95: `4231.09 ms`
- 차트 p95: `1958.04 ms`
- HTTP 실패율: `0`
- Check 통과율: `1`
- Stock 오류율: `0`

해석:

- 기능 실패는 없었다. 모든 요청은 `200`으로 끝났다.
- 다만 성능 임계값은 일부 초과했다.
- 병목 우선순위는 `search` 경로 → gateway/캐시 warm 상태 → 외부 KIS 의존 경로 순으로 보는 게 타당하다.

## 재현 명령

```powershell
C:\WINDOWS\System32\WindowsPowerShell\v1.0\powershell.exe -ExecutionPolicy Bypass -File .\scripts\run-stock-k6.ps1 -Scenario smoke
```

```powershell
C:\WINDOWS\System32\WindowsPowerShell\v1.0\powershell.exe -ExecutionPolicy Bypass -File .\scripts\new-stock-report.ps1 -SummaryPath .\results\<summary-file>.json
```

## 다음 개선 방향

- `market_overview`와 `detail_chart`를 추가 실행해서 외부 의존성의 영향도를 더 분리한다.
- 검색 경로의 느린 응답이 반복되면 캐시 warm-up, 인덱스, gateway auth 비용을 우선 점검한다.
- 결과 리포트에 threshold 통과/실패를 자동 표기해, 읽는 사람이 바로 병목을 파악할 수 있게 만든다.
