# Stock 부하 테스트 멀티 에이전트 워크플로

이 워크플로는 `stock-service` 부하 테스트를 설계, 실행, 분석으로 분리해서 수행하기 위한 절차다.

Codex에게 아래처럼 명시적으로 요청한다.

```text
stock-scenario-designer, k6-load-executor, stock-load-reporter 역할을 순서대로 사용해
stock-service 부하 테스트를 수행해줘.
대상은 <staging gateway URL>이고, 실행 전 시나리오와 KIS 영향도를 내게 승인받아.
```

1. `stock-scenario-designer` (`gpt-5.6`, high): 실제 서비스 코드와 기존 k6 파일을 검토해 안전한 시나리오·임계값을 제안한다.
2. 사용자가 대상 환경과 시나리오를 승인한다.
3. `k6-load-executor` (`gpt-5.6-terra`, medium): Docker k6로 실행하고 `results/*.summary.json`을 남긴다.
4. `stock-load-reporter` (`gpt-5.6`, high): 원본 결과와 초안 보고서를 검토해 최종 보고서를 작성한다.

## Docker 실행

```powershell
.\scripts\run-stock-k6.ps1 -Scenario smoke -DockerNetwork moni-network
.\scripts\new-stock-report.ps1 -SummaryPath .\results\stock-smoke-<timestamp>.summary.json
```

`BASE_URL`에는 production 주소를 넣지 않는다. 대상은 gateway를 통해 호출해야 하며, `.env`의 테스트 계정은 일반 권한 계정이어야 한다.

## 모델 분리 기준

- 설계와 보고는 높은 추론력이 필요하므로 `gpt-5.6`을 쓴다.
- 실행은 절차 수행 중심이므로 `gpt-5.6-terra`를 쓴다.
- 각 에이전트는 자기 역할에 필요한 파일만 본다.
  - 설계자: 서비스 코드, API 명세, stock k6 README
  - 실행자: 승인된 스크립트와 `.env`
  - 보고자: summary JSON, report draft, 결과 파일