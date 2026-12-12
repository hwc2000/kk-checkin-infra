# 로드맵 — KK 체크인 인프라 (인프라 설계 및 구축 최종 과제)

> 새 세션은 이 파일의 **진행 상황 체크리스트**부터 보고 이어서 한다. 끝낸 항목은 `[x]` + 한 줄 결과(수치)로 바로 갱신.

- 마감: **2026-12-13(토) 12:00 정오**, LMS zip 1개 `32234743_최현우_최종과제.zip` (지각 23:59까지 -20%)
- 시작: 2026-12-12 17:15 → 실제 쓸 수 있는 시간 약 18시간 (수면 포함)
- 클라우드: AWS `ap-southeast-2`(시드니), 인증 `aws login --remote` (default 프로필, 역할 AccountFullAccessRole, 루트 아님)
- 도구: Terraform 1.17.3, AWS CLI 2.43.7, Docker 29 (WSL). k6·Trivy·tflint·conftest·gitleaks는 필요할 때 `~/.local/bin`에 설치

---

## 1. 서비스 한 줄

**KK 체크인** — 학생이 "오늘 무슨 과목을 몇 분 했는지" 체크인을 남기고, 내 주간 통계를 보는 API.
(졸업 프로젝트 plannerkk의 체크인 기능을 인프라 과제용으로 작게 떼어 새로 만든 것. plannerkk 코드는 가져오지 않음)

- **고객**: 우리 학교 학생(학내 서비스). 가정 규모: 가입 3,000명, 하루 활성 1,000명
- **피크**: 시험기간 밤 21~24시에 체크인·통계 조회가 몰림
- **우선순위**: **1순위 가용성 / 2순위 비용 효율**
  - 가용성: 밤 피크에 멈추면 그날 기록을 못 남겨 학습 흐름이 끊김 → 서버 1대가 죽어도 계속 응답
  - 비용 효율: 학생 대상·AWS 지원 없음(본인 부담) → 비싼 이중화(Multi-AZ DB 등)는 수치로 따져서 보류
  - 트레이드오프: DB는 단일 AZ + 자동 백업·시점 복구(PITR)로 **"멈추면 몇 분 안에 되살린다"**를 택하고 **"절대 안 멈춘다"**는 양보 (Multi-AZ는 변수 하나로 켤 수 있게만 둠)

### 수치 목표 (요구사항)

| 항목 | 목표 | 근거 |
|---|---|---|
| 가용성 SLO | 월 99.9% (30일 중단 허용 43.2분) | 학내 서비스, 피크 시간 중요 |
| 응답 SLO | p95 < 300ms (시드니 리전 내부 기준), 에러율 < 1% | 체크인 한 번이 기다릴 만한 시간 |
| 피크 처리량 | 50 RPS 이상 | 활성 1,000명 × 피크 1시간에 몰림 × 1인 10요청 ≈ 3 RPS 평균, 순간 몰림 ×10배 여유 ≈ 30 RPS → 50 RPS 목표 |
| 서버 1대 장애 시 | 에러 요청 거의 0, 서비스 중단 < 30초 | 2대 + 헬스체크 |
| RPO / RTO | RPO ≤ 5분, RTO ≤ 30분 | RDS 자동 백업 + 시점 복구 |
| 비용 | 상시 운영 시 월 비용·사용자당 비용 산정, 측정 후 destroy | 본인 부담 |

---

## 2. 아키텍처 (설계)

```
 사용자(k6 부하 테스트) ──HTTP(S)──▶ [ALB: 공개 서브넷 2개 AZ]  ← 유일한 입구
                                        │  헬스체크 /healthz (DB까지 확인)
                     ┌──────────────────┴──────────────────┐
              [EC2 앱 a (AZ-a)]                    [EC2 앱 b (AZ-b)]     ← Auto Scaling Group, 최소 2대
              Docker: FastAPI                     Docker: FastAPI          사설 서브넷, SSH 없음(SSM만)
                     │  캐시 먼저 확인                       │
                     ├──────────▶ [ElastiCache Redis] ◀──────┤   통계 조회 캐시(TTL), 죽어도 DB로 대체
                     └──────────▶ [RDS PostgreSQL]  ◀────────┘   DB 전용 서브넷, 자동 백업+PITR
  사설 서브넷 → [NAT 1개] → 인터넷(이미지 받기)     비밀번호: Secrets Manager (코드·tfvars에 없음)
  관측: CloudWatch 지표·대시보드·알람(5xx, 비정상 대상 수) → SNS 메일 / ALB 접근 로그 → S3
```

### 설계 근거 (design-* 스킬 질문으로 점검)
- **나눠 주는 장치**: ALB(L7). 여러 AZ에 걸친 관리형이라 분배 장치 자체가 SPOF가 아님 (design-scaling Q4)
- **서버 상태**: 앱은 상태 없음(stateless). 기록은 DB, 캐시는 Redis → 아무 서버로나 보내도 됨 (Q3)
- **죽은 서버 빼기**: 헬스체크가 `/healthz`에서 DB 연결까지 확인. 주기 10초·2번 실패면 제외 → 근거: 20초 안에 감지, 1번 흔들림엔 안 빠짐 (design-failure Q2)
- **재시도 중복**: 체크인 POST에 `request_id`를 받아 DB에서 중복 거절(멱등) → 클라이언트 재시도 안전 (design-failure 함정)
- **SPOF 목록과 처리**
  | 구성 | 죽으면 | 처리 |
  |---|---|---|
  | EC2 1대 | 남은 1대가 처리 | ASG 최소 2대·2개 AZ, 자동 교체 |
  | ALB | 관리형 다중 AZ | AWS 책임 (책임 공유 모델) |
  | Redis | 캐시만 사라짐 | 앱이 DB로 대체 조회 (느려질 뿐 안 멈춤) |
  | RDS (단일 AZ) | **쓰기·읽기 중단** | **남은 SPOF**. PITR 복구로 RTO 측정, Multi-AZ는 비용 비교 후 보류 (트레이드오프) |
  | NAT 1개 | 새 이미지 받기만 실패 | 서비스 요청 경로엔 없음, 비용 때문에 1개 |
- **네트워크 분리**: 공개(ALB, NAT) / 앱 사설 / DB 사설 3층. SG는 "ALB→앱 8000", "앱→DB 5432", "앱→Redis 6379"만 허용
- **접근 경로 분리**: 사용자는 ALB만, 운영자는 SSM Session Manager만(22번 포트 없음), Terraform은 내 PC에서
- **대안 비교** (보고서용): VM+ASG vs ECS/EKS (하루 마감·학습 비용) / RDS Multi-AZ vs 단일+PITR (비용 2배 vs RTO) / ElastiCache vs 앱 내부 캐시(서버마다 따로라 히트율 낮음) / NAT 1개 vs 2개

---

## 3. 배점 ↔ 할 일 매핑 (100점)

| 항목 | 배점 | 이걸로 채운다 | 증거 |
|---|---|---|---|
| ① 기획 | 8 | 위 1장 (문제·사용자 2, 우선순위·수치 3, 규모 산정 3) | REPORT 1장 |
| ② 설계 | 20 | 구성도=Terraform 일치 4 · 2대/2AZ+SPOF 표 5 · ALB+ASG+Redis 5 · 3층 서브넷/SSM 3 · 대안 비교 3 | 구성도, 흐름도(요청·배포·시나리오) |
| ③ 구축 | 12 | 서비스 동작 4 · destroy→apply 재생성(시간 측정) 5 · fmt/validate·variables/outputs·tfvars.example 3 | 캡처, 로그 |
| ④ 검증 | 15 | k6 부하+병목(캐시 끄기/켜기 전후) 5 · 인스턴스 종료 페일오버 4 · SLI/SLO 달성표 3 · PITR 복구 RPO/RTO 3 | k6 결과, CloudWatch 캡처 |
| ⑤ 보안 | 10 | SG 최소·SSM·사설 서브넷 3 · Trivy/tflint 결과와 조치 3 · Conftest 정책 2개+GitHub Actions 2 · Secrets Manager+THIRD_PARTY.md 2 | 스캔 캡처, 정책 실패 예시 |
| ⑥ AI | 8 | CLAUDE.md·design 스킬·ROADMAP을 먼저 정함 2 · validate/plan/스캔/실측으로 확인 3 · AI가 틀린 사례 2건+ 3 | ai-log.md |
| ⑦ 상용화 | 7 | 차별점 2 · 월 비용·사용자당 비용(AWS 가격표, 날짜 표기) 3 · 10배 성장 시 변화·위험 2 | 비용표 |
| ⑧ 시나리오 | 20 | **S1 장애** + **S4 보안사고** (각각 목표·분 단위 타임라인·Terraform 변경·전후 수치·포스트모템) | scenarios/ |
| 가산 | +2 | 공개 GitHub 주소를 README에 (공개 전 gitleaks) | |

### 시나리오 설계
- **S1 장애 (강의 완성 예시와 같은 흐름)**: 처음엔 `app_min_size=1`(1대)로 운영 → 새벽에 인스턴스 강제 종료 → ASG가 새로 띄울 때까지 중단 시간 측정 → Terraform 변수 `1→2`, 2개 AZ 분산 → 같은 장애 재주입 → 중단 시간·에러 수·에러버짓 소진율 전후 비교 → 포스트모템(5 Whys)
- **S4 보안사고**: 더미 시크릿(가짜 키)을 커밋 → gitleaks(CI)가 잡음 + 앱 서버에서 낯선 외부 주소로 나가는 통신(본인 소유 엔드포인트로 모의) → VPC Flow Logs로 발견 → 대응: 시크릿 교체(Secrets Manager), 앱 SG의 나가는 규칙을 "전부 허용 → 필요한 곳만"으로 Terraform 변경 → 전후: 같은 외부 통신 성공→차단, 탐지까지 걸린 시간
- 안전 규칙: 실제 공격 도구·타인 시스템 금지, 테스트 데이터만, 가짜 키만

---

## 4. 진행 상황 체크리스트 (시간은 계획, 밀리면 5장 순서로 자른다)

### P0. 준비 (12일 17:15~17:45)
- [x] AWS 가입·MFA·예산 알림 (사용자)
- [x] AWS CLI·Terraform 설치, `aws login`, Terraform 인증 확인
- [x] 레포 뼈대, .gitignore, CLAUDE.md, ROADMAP, ai-log
- [x] GitHub 레포 생성 (private hwc2000/kk-checkin-infra, 제출 직전 public 전환 예정) (Actions 실행 확인에 필요) (공개는 마지막에 gitleaks 후)

### P1. 앱 (~19:00)
- [x] FastAPI: `POST /checkins`(멱등 request_id), `GET /users/{id}/stats`(Redis 캐시, `CACHE_ENABLED` 끄기 가능), `GET /healthz`(DB 확인), 응답에 `instance_id` 표시(분산 확인용)
- [x] Dockerfile(비루트 사용자), docker compose로 로컬 Postgres+Redis 동작 확인 — 멱등(같은 request_id 2번→1건), 캐시 MISS→HIT, Redis 멈춤 시 0.21초→5ms(차단기), DB 끊김 시 /healthz 503 확인
- [ ] 테스트 데이터 생성 스크립트 (가짜 사용자만) — k6 스크립트에서 함께 생성 예정

### P2. Terraform 기본 배포 (~21:30)
- [x] network: VPC, 공개/앱/DB 서브넷 ×2 AZ, IGW, NAT 1, 라우팅
- [x] ECR + 이미지 push 스크립트
- [x] ALB + 대상 그룹(헬스체크) + 리스너
- [x] Launch Template(user_data: docker, ECR 로그인, Secrets Manager에서 DB 접속정보) + ASG
- [x] RDS PostgreSQL(manage_master_user_password, 백업 보존, 암호화) + ElastiCache Redis
- [x] IAM: 인스턴스 역할(ECR 읽기, 해당 시크릿만 읽기, SSM)
- [x] CloudWatch 대시보드·알람·SNS, ALB 접근 로그 S3
- [x] `variables.tf`·`outputs.tf`·`terraform.tfvars.example`, fmt/validate 통과
- [x] apply → ALB 주소로 동작 확인 (캡처는 아직) — 12-12 17:58 정상: 서버 2대 healthy, 요청이 두 서버로 나뉨, Redis 캐시를 두 서버가 공유(다른 서버에서 HIT), DB 비번은 Secrets Manager에서 읽음. 1차 apply 636초(RDS 10분18초, ElastiCache는 AWS 일시 오류 408로 실패→재시도 7분47초), ASG는 서비스 연결 역할 생성 직후 경합으로 실패→재적용 62초, 타깃 healthy까지 93초
  - 위 코드 작성·fmt·validate 통과, plan = 63개 생성 (12-12 18:20). 순서: ① `terraform apply -target=aws_ecr_repository.app` ② `scripts/push-image.sh v1` ③ 전체 apply (이미지 없이 ASG가 뜨면 헬스체크 실패로 서버 교체가 반복되므로)
  - terraform.tfvars 에는 내 IP/32만 (gitignore). 알람 메일은 사용자 확인 후

### P3. 보안·DevSecOps (~22:30, 인프라 없어도 가능)
- [x] Checkov + tflint 실행 → 조치/미조치 사유 표 (docs/static-analysis.md): Checkov 29→26 실패(3건 조치), tflint 0건. Trivy 대신 Checkov 사용
- [x] Conftest 정책 2개+ (SSH 0.0.0.0/0 금지, 필수 태그, 인스턴스 크기 상한) + 일부러 어기는 예시로 실패 확인 — 정책 4종(rego 7규칙). 실제 전체 plan(66개) 통과 7/7, 위반 예시 6건 전부 걸림 (evidence/raw/conftest-bad.txt, testdata는 계정번호·IP·메일 마스킹)
- [x] GitHub Actions: fmt·validate·tflint·checkov·conftest·gitleaks — 워크플로 작성 완료, **GitHub에 push해서 실행 확인 필요**
- [x] THIRD_PARTY.md (FastAPI, psycopg, redis-py, k6 등 라이선스)

### P4. 측정 (~01:00)
- [x] k6 단계 부하: 캐시 OFF vs ON → RPS, p95, 에러율, 앱 CPU, DB CPU, 캐시 히트율 → 병목 찾기
- [x] 페일오버: 2대 중 1대 종료 → 에러 수·중단 시간 (S1과 겸함: 완전 중단 149.9초→6.6초→2.4초)
- [x] SLI/SLO 표: 측정 구간의 가용성·p95·에러율 vs 목표
- [x] 백업·복구: 데이터 쓰면서 시각 기록 → PITR로 새 DB 복원 → 잃은 데이터 구간(RPO)·복원 시간(RTO) — docs/backup-restore.md: RTO 14분38초(달성), RPO 5분10초(미달 10초), Terraform restore_drill.tf로 수행·삭제
- [x] destroy → apply 재생성 시간 측정 (③ 5점) — destroy 347초, 재생성 13분 14초 (중간에 지출 한도 $20 발동, 상향 후 재시도)
- [x] 오토스케일 실측 — 1,300 RPS: 2→4대, p95 1.03→0.08초, 확장까지 약 6분

- [x] 설계 검토(design-review) Q1~Q5 결정 → docs/design-review.md. Q1 풀 10→4, Q2 비밀번호 재읽기(v2 배포, 롤링 320초 실패 0건)

### P5. 시나리오 (~03:00)
- [x] S1 (위 설계대로) — scenarios/s1-instance-failure/README.md 완료 (12-12 18:20). 알람 메일 캡처 evidence/03-alerts/ (마스킹). 남은 캡처: CloudWatch 대시보드(정상 서버 수 그래프)
- [x] S4 (위 설계대로) — scenarios/s4-secret-leak/

- 12-12 20:10 상태: S4 문서·보고서 채움, 구성도 SVG, 부록 캡처, PDF 변환 스크립트(scripts/md2pdf.py, Windows Chrome) 완료. destroy→apply 재현 측정 진행 중(19:57 시작, 로그 evidence/raw/repro/). 남은 것: {{REPRO}} 채우기 → PDF 재생성 → 커밋·push → gitleaks 이력 검사 → public 전환 → `git archive`로 zip(/home/kyung/workspace/hw/submission/32234743_최현우_최종과제.zip) → 최종 destroy
- (이전) 12-12 19:55 상태: S4 완료(scenarios/s4-secret-leak/README.md), REPORT.md 초안에 {{REPRO}}·{{GITLEAKS}}만 남음. 다음: destroy→apply 재생성 측정 → PDF → zip → public 전환

### P6. 보고서·제출 (13일 08:00~11:30)
- [ ] docs/REPORT.md (10~30쪽) → PDF 변환, 내용 동일
- [ ] README: 소개·구성도·주요 수치·실행 방법·(공개 주소)
- [ ] 비용표: 월 비용·사용자당 비용 (가격 출처·조회 날짜)
- [ ] ai-log.md 정리 (틀린 사례 2건+)
- [ ] gitleaks 전체 이력 스캔, 캡처 속 계정번호·IP 가림 확인
- [ ] zip 생성(제외: .terraform, tfstate, tfvars, .env, 키) → **11:30까지 LMS 업로드**
- [x] `terraform destroy` + 비용 0 확인 — 12-12 20:4x 최종 destroy 372초, state 0, EC2·RDS·Redis·NAT·ALB 0개 확인

---

## 5. 밀리면 자르는 순서 (점수 영향 작은 것부터)
1. HTTPS(자체 서명 인증서) — 안 함, 보고서에 "도메인 없음, 상용화 시 ACM" 한계로 적기
2. 오토스케일 정책 실측 — 정책만 두고 측정은 생략
3. GitHub Actions — Conftest 로컬 실행만 남겨도 ⑤의 2점 유지
4. S4의 Flow Logs 부분 — gitleaks 탐지 + 시크릿 교체 + SG 축소만
5. 시연 영상 — 권장일 뿐
**자르면 안 되는 것**: Terraform 배포·재생성, 측정 수치, S1, 시크릿 제거, 정오 제출
