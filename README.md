# KK 체크인 — 인프라 설계 및 구축 최종 과제

학생이 "오늘 무슨 과목을 몇 분 공부했는지" 체크인을 남기고 주간 통계를 보는 학내 서비스.
AWS(ap-southeast-2)에 **Terraform으로만** 배포했고, 1순위 **가용성** / 2순위 **비용 효율**로 설계했다.

- 보고서: [docs/REPORT.md](docs/REPORT.md) (PDF: docs/REPORT.pdf)
- 로드맵·진행 기록: [docs/ROADMAP.md](docs/ROADMAP.md) · AI 활용 기록: [ai-log.md](ai-log.md) · 오픈소스: [THIRD_PARTY.md](THIRD_PARTY.md)

## 구성도
```
 사용자 ──HTTP──▶ ALB (공개 서브넷, 2 AZ) ── /healthz(DB까지 확인) 헬스체크
                    ├──▶ EC2 앱 (AZ-a) ─┐  Auto Scaling Group 최소 2대, 사설 서브넷, SSH 없음(SSM)
                    └──▶ EC2 앱 (AZ-b) ─┤
                                        ├──▶ ElastiCache Redis (통계 캐시, 죽으면 DB로 대체)
                                        └──▶ RDS PostgreSQL (DB 서브넷, 암호화, 자동 백업·PITR)
 비밀번호: Secrets Manager · 관측: CloudWatch 대시보드·알람→SNS, ALB 로그→S3, VPC Flow Logs
```

## 주요 수치
(측정 후 채움)

## 실행 방법
```bash
aws login --remote                                  # 브라우저 로그인 (액세스 키 없음)
cd terraform && cp terraform.tfvars.example terraform.tfvars   # 내 IP 등 실제 값 입력 (커밋 금지)
terraform init
terraform apply -target=aws_ecr_repository.app      # ① 이미지 저장소 먼저
../scripts/push-image.sh v1                          # ② 앱 이미지 올리기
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
