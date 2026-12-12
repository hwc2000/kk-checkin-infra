# AI 활용 기록 (ai-log.md)

도구: Claude Code (VS Code 확장, 에이전트형). 자동 승인 없이 명령마다 확인하며 사용.

## 1. AI에게 일을 맡기기 전에 정한 것 (사전 설계·지침)
- **작업 규칙 파일** `CLAUDE.md`: Terraform으로만 자원 생성, apply 전 plan 확인, 비밀값·계정번호 금지, 측정값만 기록
- **로드맵** `docs/ROADMAP.md`: 우선순위·수치 목표·배점 매핑·체크리스트를 먼저 정하고 그 안에서 작업
- **설계 지식 스킬**: 수업(인프라 설계, 분산처리) 강의 정리를 Claude Code 스킬(`design-scaling`, `design-failure`, `design-security`, `design-deployment` 등)로 직접 만들어 두고, 설계 때 그 질문 목록으로 점검하게 함. 예: 강의의 "S1 완성 예시(1대→2대 개선, 에러버짓 계산)"를 그대로 시나리오 S1 설계에 사용
- **통과 조건**: `terraform fmt`/`validate`, Trivy·tflint, Conftest 정책, 실제 측정

## 2. 맡긴 일과 확인 방법
| 날짜·시각 | 맡긴 일 | 확인 방법 | 결과 |
|---|---|---|---|
| 12-12 17:00 | AWS 가입 후 뜬 "에이전트 툴킷 설정" 문구가 무엇인지 조사 | 원문 setup.md를 직접 읽게 함 | AI가 AWS를 직접 조작하는 MCP 설정임을 확인 → 콘솔/MCP로 만든 자원은 Terraform으로 인정되지 않으므로 **쓰지 않기로 결정** |
| 12-12 17:05 | AWS CLI·Terraform 설치 | Terraform 공식 SHA256 체크섬 대조, 버전 출력 | 통과 |
| 12-12 17:10 | `aws login`이 루트 계정인지 확인, Terraform이 이 로그인을 쓸 수 있는지 | `aws sts get-caller-identity`, 읽기 전용 `data "aws_caller_identity"`로 `terraform plan` | 루트 아님(AccountFullAccessRole), Terraform 인증 동작 확인 |
| 12-12 17:15 | 주제 선정 | AI가 기존 plannerkk 코드를 열어 보고 판단 | SQLite 파일 DB라 서버 2대 구성이 어려움 → 작은 새 서비스로 결정 |

## 3. AI가 틀렸거나 확인이 필요했던 사례 (2건 이상)
<!-- 형식: 상황 / AI가 한 말·만든 것 / 무엇이 틀렸나 / 어떻게 알아냈나 / 어떻게 고쳤나 -->
1. **캐시 장애 대체 코드가 실제로는 7.8초씩 걸림** (12-12 17:40)
   - AI가 만든 것: Redis 오류 시 DB로 대체하는 코드 + 타임아웃 0.2초. "캐시가 죽어도 느려질 뿐 멈추지 않는다"고 설명함
   - 틀린 점: 로컬에서 Redis를 멈추고 재 보니 통계 요청 하나가 **7.8초** 걸림. 원인: 0.2초 타임아웃은 '접속'에만 걸리고 주소 이름 조회(DNS) 실패에는 안 걸려서, 캐시 조회 약 4초 + 캐시 저장 약 4초가 한 요청에서 연달아 일어남(≈7.8초). 그리고 이게 **매 요청마다** 반복되는 구조였음. AI의 설명(0.2초면 끝난다)은 측정 없이 한 추측이었음
   - 알아낸 방법: docker compose로 Redis 정지·일시정지를 직접 주입하고 curl로 응답 시간 측정
   - 고친 것: redis-py 재시도 0회 명시 + 한 번 실패하면 10초간 캐시를 건너뛰는 차단기 추가 → Redis 멈춤(응답 없음) 시 첫 요청 **0.21초**, 이후 **약 5ms** (컨테이너를 아예 지워 이름 조회가 실패하는 경우는 첫 요청 4초 — AWS ElastiCache는 주소 이름이 남아 있어 해당 없음, 측정으로 확인 예정)
2. **DB 파라미터 그룹이 apply할 때마다 '변경 있음'으로 잡힘** (12-12 17:45)
   - AI가 만든 것: `rds.force_ssl = 1` 파라미터를 이름·값만으로 작성
   - 틀린 점: 이 파라미터는 재부팅이 필요한 정적 파라미터라 AWS가 `apply_method = pending-reboot`로 저장함 → 코드와 실제가 매번 달라 보여 plan에 끝없이 변경이 뜸(drift처럼 보이는 가짜 변경). 이대로 두면 진짜 변경을 plan에서 놓치기 쉬움
   - 알아낸 방법: 1차 apply 후 다시 `terraform plan`을 돌려 "바꾼 적 없는 자원이 바뀐다"는 것을 확인, `terraform show`로 차이 확인
   - 고친 것: `apply_method = "pending-reboot"` 명시 → 이후 plan에서 해당 변경 사라짐
3. **대시보드의 캐시 그래프가 비어 있음 — 지표 차원(dimension)을 잘못 지정** (12-12 18:27)
   - AI가 만든 것: CloudWatch 대시보드·측정 스크립트에서 ElastiCache 지표를 `ReplicationGroupId` 기준으로 조회
   - 틀린 점: ElastiCache의 CacheHits·CPU 지표는 복제 그룹이 아니라 **노드(`CacheClusterId` = kk-checkin-cache-001)** 단위로 나옴 → 그래프와 측정값이 "no data"
   - 알아낸 방법: 부하 테스트 뒤 측정 스크립트가 ALB·EC2·RDS는 값을 냈는데 Redis만 "no data" → 차원을 바꿔 다시 조회하니 값이 나옴 (히트 최대 3,822/분)
   - 고친 것: Terraform에서 `tolist(aws_elasticache_replication_group.main.member_clusters)[0]`를 차원으로 사용 (하드코딩 대신 자원 속성 참조)
4. **끊긴 DB 연결을 그대로 빌려줘서 500 에러** (12-12 19:20, S4 중)
   - AI가 만든 것: DB 연결 풀(psycopg_pool)을 기본 설정으로 생성. 비밀번호 교체 대응 코드만 넣고 "교체 중에도 서비스가 멈추지 않는다"고 설명함
   - 틀린 점: 비밀번호 재읽기는 동작했지만(앱 로그 `re-reading secret` 5건), DB 쪽에서 연결이 끊기면 풀이 **죽은 연결을 확인 없이 요청에 빌려줘서** 그 분에 서버 5xx 9건 발생. DB 재시작·장애 전환 때도 똑같이 일어날 문제
   - 알아낸 방법: 프로브는 0건 실패(캐시 HIT 경로라 DB를 안 탐)였지만, ALB 지표 `HTTPCode_Target_5XX_Count`를 분 단위로 다시 보니 19:20에 9건 → 프로브만 믿으면 놓칠 뻔함
   - 고친 것: `check=ConnectionPool.check_connection` (빌려주기 전에 확인) → v3 배포 후 같은 시험 재실행
5. **외부 통신 알람이 울리지 않음 — 늦게 도착하는 로그를 고려하지 않음** (12-12 19:34, S4 중)
   - AI가 만든 것: Flow Logs 지표 필터 + 알람(최근 1분, 1회). 필터 패턴은 `test-metric-filter`로 시험해 맞는 줄만 걸리는 것까지 확인함
   - 틀린 점: 패턴은 맞았고 지표도 19:31에 2로 찍혔지만, **알람은 10분 넘게 OK**. Flow Logs가 1~2분 늦게 도착해 지표가 과거 시각에 기록되는데, 알람은 최근 1분만 평가해서 늦게 온 값을 영영 보지 않음
   - 알아낸 방법: 알람 상태(OK) ↔ Logs Insights(REJECT 2줄 있음) ↔ 지표 데이터(19:31=2.0)를 차례로 비교해 "필터는 맞고 평가 창이 문제"로 좁힘
   - 고친 것: `evaluation_periods = 5`, `datapoints_to_alarm = 1` (최근 5분 중 1개) → 재시험 결과는 scenarios/s4-secret-leak
6. **(진행 중 추가 예정)**
