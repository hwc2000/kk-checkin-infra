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

버전은 2026-12-12 PyPI 기준.
