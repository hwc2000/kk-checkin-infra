# KK 체크인 — 인프라 설계 및 구축 최종 과제

학생이 "오늘 무슨 과목을 몇 분 공부했는지" 체크인을 남기고 주간 통계를 보는 학내 서비스.
AWS(ap-southeast-2)에 **Terraform으로만** 배포했고, 1순위 **가용성** / 2순위 **비용 효율**로 설계했다.

- **공개 저장소: https://github.com/hwc2000/kk-checkin-infra**
- 보고서: [docs/REPORT.md](docs/REPORT.md) (PDF: docs/REPORT.pdf) · 구성도: [docs/architecture.svg](docs/architecture.svg)
- 시나리오: [S1 장애](scenarios/s1-instance-failure/README.md) · [S4 보안 사고](scenarios/s4-secret-leak/README.md)
- 로드맵·진행 기록: [docs/ROADMAP.md](docs/ROADMAP.md) · AI 활용 기록: [ai-log.md](ai-log.md) · 오픈소스: [THIRD_PARTY.md](THIRD_PARTY.md)

## 구성도
![구성도](docs/architecture.svg)

## 주요 수치 (2026-12-12 실측)
| 항목 | 결과 |
|---|---|
| 처리량 | 800 RPS 피크(평균 548 RPS)에서 에러 0%, 서버 p95 9~16ms (목표 50 RPS) |
| 수평 확장 | 1,300 RPS에서 CPU 92% 포화 → 서버 2→4대 자동 확장, p95 1.03초 → 0.08초 (확장까지 약 6분) |
| 캐시 효과 | 같은 부하에서 DB CPU 37% → 24%, 히트율 약 65% |
| 서버 1대 장애 (S1) | 완전 중단 149.9초(1대) → **2.4초**(2대·2 AZ·헬스체크 5초), 에러버짓 5.78% → 0.09% |
| 재현성 | destroy 5분 47초, 빈 상태에서 재생성 → 서비스 정상까지 13분 14초 |
| 무중단 배포 | 프로브를 켠 롤링 교체 2회(v2 배포, S4 서버 교체) 모두 실패 0건 |
| 백업·복구 | RTO **14분 38초** (목표 30분 달성) · RPO **5분 10초** (목표 5분, 10초 미달) |
| 보안 사고 (S4) | 외부 유출 성공 → 차단, 탐지: 없음 → 알람 96초, DB 비밀번호 교체 중 실패 0건 |
| 가용성 SLI | 99.950% (장애 주입 포함, 550,586 요청) |
| 정적 분석 | Checkov 161 통과 / 30 사유 명시, tflint 0, Conftest 7규칙 (위반 예시 6건 모두 차단) |
| 비용 | 월 $163.82, 사용자당 약 $0.055 (3,000명) |

## 실행 방법
```bash
aws login --remote                                  # 브라우저 로그인 (액세스 키 없음)
cd terraform && cp terraform.tfvars.example terraform.tfvars   # 내 IP 등 실제 값 입력 (커밋 금지)
terraform init
terraform apply -target=aws_ecr_repository.app      # ① 이미지 저장소 먼저
../scripts/push-image.sh v3                          # ② 앱 이미지 올리기
terraform plan -out tfplan && terraform apply tfplan # ③ 나머지 전체 (plan 확인 후)
curl "$(terraform output -raw service_url)/healthz"
k6 run -e BASE_URL="$(terraform output -raw service_url)" ../tests/load/checkin_load.js
terraform destroy                                    # 끝나면 정리
```

## 폴더
| 폴더 | 내용 |
|---|---|
| `app/` | FastAPI 앱, Dockerfile, 로컬 테스트용 docker-compose |
| `terraform/` | 인프라 코드, `policy/` Conftest 정책 |
| `tests/load/` | k6 부하 테스트 |
| `scripts/` | 이미지 push, 가용성 프로브 |
| `scenarios/` | S1 장애, S4 보안사고 기록 |
| `evidence/` | 캡처 |
| `.github/workflows/` | push마다 fmt·validate·tflint·Checkov·Conftest·gitleaks |
