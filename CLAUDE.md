# CLAUDE.md — KK 체크인 인프라 (인프라 설계 및 구축 최종 과제)

## 세션 시작할 때
1. `docs/ROADMAP.md`의 **4. 진행 상황 체크리스트**를 읽고 첫 `[ ]` 항목부터 이어서 한다.
2. 마감 **2026-12-13 12:00**. 시간이 밀리면 ROADMAP 5장 순서로 자른다.
3. 항목을 끝내면 바로 ROADMAP에 `[x]` + 한 줄 결과(수치)를 적고, AI가 틀렸거나 고친 일이 있으면 `ai-log.md`에 추가한다.
4. 사용자에게는 한국어로, 쉬운 말로 답한다.

## 절대 규칙 (어기면 감점)
- **AWS 자원은 Terraform으로만 만든다.** 콘솔·AWS CLI·MCP로 자원을 만들거나 고치지 않는다 (구축 12점 0점). CLI는 조회·측정·장애 주입(인스턴스 종료 등 시나리오용)에만 쓰고, 그때는 scenarios/ 기록에 명령을 남긴다.
- `terraform apply`/`destroy`는 **plan을 사용자에게 요약해 보여 주고 확인받은 뒤** 실행한다.
- 비밀값(API 키, 비밀번호, tfvars, tfstate, .env, 키 파일)을 코드·문서·캡처·커밋·AI 대화에 넣지 않는다 (-10점). DB 비밀번호는 RDS `manage_master_user_password`(Secrets Manager)로만 다룬다.
- **AWS 계정번호(12자리)와 실제 IP는 출력·문서에서 가린다.** 명령 출력은 `sed -E 's/[0-9]{12}/************/g'`로 거른다.
- 시나리오 재현은 내 환경에서만, 가짜 시크릿·테스트 데이터만. 실제 공격 도구·타인 시스템 금지.
- 오픈소스를 쓰면 `THIRD_PARTY.md`에 이름·버전·라이선스·출처를 바로 적는다.
- 수치는 실제 측정값만 쓴다. 추정이면 "추정"이라고 쓰고 근거를 적는다. 가격은 출처와 조회 날짜를 붙인다.

## 구조
- `app/` FastAPI 앱 + Dockerfile · `terraform/` 인프라 코드 (`policy/` Conftest 정책) · `tests/load/` k6
- `scenarios/s1-instance-failure/`, `scenarios/s4-secret-leak/` 시나리오 기록 · `evidence/` 캡처 · `docs/REPORT.md` 보고서
- `scripts/` 이미지 push, 측정 보조 스크립트

## 환경
- AWS `ap-southeast-2`, 인증 `aws login --remote` (default 프로필). Terraform 1.17.3, AWS provider 6.x
- 도구는 sudo 없이 `~/.local/bin`에 설치
- 비용: 측정이 끝나면 `terraform destroy`. NAT·ALB·RDS·ElastiCache는 켜 둔 시간만큼 과금

## 설계할 때
- 판단이 필요한 설계는 `design-*` 스킬(scaling, failure, security, deployment, observability, performance, replication)의 질문으로 점검하고, 끝나면 `design-review`로 캐묻는다. 근거는 보고서의 "설계 근거"에 남긴다.
