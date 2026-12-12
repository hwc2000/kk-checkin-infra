# 사용한 오픈소스 (THIRD_PARTY.md)

| 이름 | 버전 | 라이선스 | 출처 | 쓰는 곳 |
|---|---|---|---|---|
| FastAPI | 0.168.0 | MIT | https://github.com/fastapi/fastapi | 앱 웹 프레임워크 |
| Uvicorn | 0.56.0 | BSD-3-Clause | https://github.com/encode/uvicorn | 앱 서버 |
| psycopg / psycopg-pool | 3.3.10 / 3.3.4 | LGPL-3.0 | https://github.com/psycopg/psycopg | PostgreSQL 드라이버 (수정 없이 라이브러리로만 사용 → LGPL 조건상 앱 코드 공개 의무 없음) |
| redis-py | 8.2.0 | MIT | https://github.com/redis/redis-py | 캐시 클라이언트 |
| boto3 | 1.44.23 | Apache-2.0 | https://github.com/boto/boto3 | Secrets Manager 조회 |
| python (Docker 이미지 python:3.12-slim) | 3.12 | PSF | https://hub.docker.com/_/python | 앱 컨테이너 기반 |
| PostgreSQL / Redis (Docker 이미지, 로컬 테스트용) | 16 / 7 | PostgreSQL / BSD-3 (Redis 7.2까지) | Docker Hub 공식 이미지 | 로컬 동작 확인만 |
| Terraform / AWS Provider | 1.17.3 / 6.x | BUSL-1.1 / MPL-2.0 | https://github.com/hashicorp | 인프라 코드 (과제·비상업 사용) |


## 개발·검증 도구 (배포물에 포함하지 않고 실행만 함)
| 이름 | 버전 | 라이선스 | 출처 | 쓰는 곳 |
|---|---|---|---|---|
| k6 | 2.4.0 | AGPL-3.0 | https://github.com/grafana/k6 | 부하 테스트. 수정·재배포 없이 실행만 하므로 AGPL 소스 공개 의무는 해당 없음. 테스트 스크립트는 직접 작성 |
| k6-utils (jslib) | 1.4.0 | Apache-2.0 | https://jslib.k6.io | k6 스크립트의 uuidv4 |
| Checkov | 3.4.14 | Apache-2.0 | https://github.com/bridgecrewio/checkov | Terraform 정적 분석 |
| TFLint / tflint-ruleset-aws | 0.66.0 / 0.50.0 | MPL-2.0 | https://github.com/terraform-linters | Terraform 린트 |
| Conftest (OPA) | 0.71.1 | Apache-2.0 | https://github.com/open-policy-agent/conftest | Policy as Code |
| Gitleaks | 8.30.1 | MIT | https://github.com/gitleaks/gitleaks | 시크릿 검사 (CI, 커밋 훅) |
| GitHub Actions: actions/checkout, hashicorp/setup-terraform | v4 / v3 | MIT / MPL-2.0 | GitHub | CI |
| Pillow | 최신 | MIT-CMU (HPND) | https://github.com/python-pillow/Pillow | 캡처 속 계정번호 가리기 |
| Python-Markdown | 최신 | BSD-3-Clause | https://github.com/Python-Markdown/markdown | 보고서 PDF 변환 |

버전은 2026-12-12 PyPI·GitHub 릴리스 기준. 다른 서비스의 코드·디자인·이미지·상표는 쓰지 않았다. 서비스 이름 "KK 체크인"은 이 과제용으로 지었다.
