"""KK 체크인 API — 학생이 공부 체크인을 남기고 주간 통계를 본다.

인프라 과제용 작은 서비스. 상태는 모두 밖(PostgreSQL, Redis)에 두어 서버를 몇 대로 늘려도 된다(stateless).
"""

import json
import os
import socket
import time
import urllib.request
import uuid
from contextlib import asynccontextmanager

import psycopg
import redis
from redis.backoff import NoBackoff
from redis.retry import Retry
from fastapi import FastAPI, HTTPException, Response
from psycopg_pool import ConnectionPool
from pydantic import BaseModel, Field

CACHE_ENABLED = os.getenv("CACHE_ENABLED", "true").lower() == "true"
CACHE_TTL = int(os.getenv("CACHE_TTL_SECONDS", "30"))
STATS_DAYS = 7
CACHE_COOLDOWN = 10  # 캐시 오류 뒤 이 시간(초) 동안은 캐시를 건너뛴다 (차단기)
_cache_down_until = 0.0

pool: ConnectionPool | None = None
cache: redis.Redis | None = None
INSTANCE_ID = socket.gethostname()


def _instance_id() -> str:
    """EC2면 인스턴스 ID(IMDSv2), 아니면 호스트 이름. 응답에 넣어 어느 서버가 처리했는지 보이게 한다."""
    try:
        req = urllib.request.Request(
            "http://169.254.169.254/latest/api/token",
            method="PUT",
            headers={"X-aws-ec2-metadata-token-ttl-seconds": "60"},
        )
        token = urllib.request.urlopen(req, timeout=0.5).read().decode()
        req = urllib.request.Request(
            "http://169.254.169.254/latest/meta-data/instance-id",
            headers={"X-aws-ec2-metadata-token": token},
        )
        return urllib.request.urlopen(req, timeout=0.5).read().decode()
    except Exception:
        return socket.gethostname()


_creds: tuple[str, str] | None = None
_creds_fetched_at = 0.0


def _db_credentials(force: bool = False) -> tuple[str, str]:
    """DB 계정. AWS에서는 Secrets Manager에서 직접 읽어 비밀번호가 코드·환경변수·디스크에 남지 않게 한다.
    한 번 읽은 값은 기억해 두고, 로그인 실패(비밀번호가 교체됨) 때만 다시 읽는다."""
    global _creds, _creds_fetched_at
    if _creds is not None and not force:
        return _creds
    secret_arn = os.getenv("DB_SECRET_ARN")
    if secret_arn:
        import boto3

        client = boto3.client("secretsmanager", region_name=os.getenv("AWS_REGION"))
        secret = json.loads(client.get_secret_value(SecretId=secret_arn)["SecretString"])
        _creds = (secret["username"], secret["password"])
    else:
        _creds = (os.environ["DB_USER"], os.environ["DB_PASSWORD"])
    _creds_fetched_at = time.monotonic()
    return _creds


class SecretAwareConnection(psycopg.Connection):
    """새 DB 연결을 만들 때마다 현재 비밀번호를 넣는다. 비밀번호 교체(rotation)로 로그인이 실패하면
    Secrets Manager에서 새 값을 한 번 다시 읽고 재시도한다 → 교체 중에도 서비스가 멈추지 않는다.
    (이미 열려 있는 연결은 비밀번호가 바뀌어도 끊기지 않는다)"""

    @classmethod
    def connect(cls, conninfo: str = "", **kwargs):
        user, password = _db_credentials()
        try:
            return super().connect(conninfo, user=user, password=password, **kwargs)
        except psycopg.OperationalError as e:
            # 너무 자주 다시 읽지 않도록 5초 간격 제한
            if "password authentication failed" not in str(e) or time.monotonic() - _creds_fetched_at < 5:
                raise
            print("db auth failed: re-reading secret (rotation?)", flush=True)
            user, password = _db_credentials(force=True)
            return super().connect(conninfo, user=user, password=password, **kwargs)


def _conninfo() -> str:
    sslmode = os.getenv("DB_SSLMODE", "prefer")
    return (
        f"host={os.environ['DB_HOST']} port={os.getenv('DB_PORT', '5432')} "
        f"dbname={os.getenv('DB_NAME', 'checkin')} sslmode={sslmode} connect_timeout=3"
    )


SCHEMA = """
CREATE TABLE IF NOT EXISTS checkins (
    id          BIGSERIAL PRIMARY KEY,
    request_id  UUID NOT NULL UNIQUE,
    user_id     INTEGER NOT NULL,
    subject     TEXT NOT NULL,
    minutes     INTEGER NOT NULL,
    done_ratio  INTEGER NOT NULL,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS checkins_user_time ON checkins (user_id, created_at);
"""


@asynccontextmanager
async def lifespan(_: FastAPI):
    global pool, cache, INSTANCE_ID
    INSTANCE_ID = _instance_id()
    # 프로세스당 연결 상한. 서버 4대 × 프로세스 2개 × 4 = 32 < DB 최대 연결 79 (설계 검토 Q1)
    pool = ConnectionPool(
        _conninfo(),
        connection_class=SecretAwareConnection,
        min_size=1,
        max_size=int(os.getenv("DB_POOL_MAX", "4")),
        # v3: 연결을 빌려줄 때마다 살아 있는지 확인. DB 재시작·장애 전환·강제 종료로 끊긴 연결을 쓰다가 500이 나는 것을 막는다 (S4에서 발견)
        check=ConnectionPool.check_connection,
        open=True,
    )
    with pool.connection() as conn:
        # 여러 서버가 동시에 떠도 테이블 생성이 한 번만 일어나게 advisory lock
        conn.execute("SELECT pg_advisory_lock(424242)")
        conn.execute(SCHEMA)
        conn.execute("SELECT pg_advisory_unlock(424242)")
    if os.getenv("REDIS_URL"):
        cache = redis.Redis.from_url(
            os.environ["REDIS_URL"], socket_timeout=0.2, socket_connect_timeout=0.2, retry=Retry(NoBackoff(), 0)
        )
    yield
    pool.close()


app = FastAPI(title="KK 체크인", lifespan=lifespan)


class CheckinIn(BaseModel):
    request_id: uuid.UUID = Field(description="클라이언트가 만든 고유 ID. 재시도해도 한 번만 저장(멱등)")
    user_id: int = Field(ge=1)
    subject: str = Field(min_length=1, max_length=50)
    minutes: int = Field(ge=1, le=1440)
    done_ratio: int = Field(ge=0, le=100, description="계획 대비 달성률(%)")


@app.get("/")
def root():
    return {"service": "kk-checkin", "instance": INSTANCE_ID}


@app.get("/healthz")
def healthz(response: Response):
    """로드밸런서 헬스체크. 포트만이 아니라 DB까지 닿는지 확인한다. 캐시는 죽어도 서비스가 되므로 보지 않는다."""
    try:
        with pool.connection() as conn:
            conn.execute("SELECT 1")
        return {"status": "ok", "instance": INSTANCE_ID}
    except Exception:
        response.status_code = 503
        return {"status": "db_unreachable", "instance": INSTANCE_ID}


@app.post("/checkins", status_code=201)
def create_checkin(body: CheckinIn, response: Response):
    with pool.connection() as conn:
        row = conn.execute(
            """INSERT INTO checkins (request_id, user_id, subject, minutes, done_ratio)
               VALUES (%s, %s, %s, %s, %s)
               ON CONFLICT (request_id) DO NOTHING RETURNING id""",
            (body.request_id, body.user_id, body.subject, body.minutes, body.done_ratio),
        ).fetchone()
    if row is None:
        response.status_code = 200  # 같은 request_id 재시도: 이미 저장됨
        return {"duplicate": True, "instance": INSTANCE_ID}
    _cache_delete(f"stats:{body.user_id}")
    return {"id": row[0], "instance": INSTANCE_ID}


@app.get("/users/{user_id}/stats")
def user_stats(user_id: int, response: Response):
    key = f"stats:{user_id}"
    cached = _cache_get(key)
    response.headers["X-Instance"] = INSTANCE_ID
    if cached is not None:
        response.headers["X-Cache"] = "HIT"
        return json.loads(cached)
    response.headers["X-Cache"] = "MISS" if _cache_ok() else ("OFF" if not CACHE_ENABLED else "BYPASS")
    with pool.connection() as conn:
        rows = conn.execute(
            """SELECT subject, SUM(minutes)::int AS minutes, ROUND(AVG(done_ratio))::int AS avg_done, COUNT(*)::int AS count
               FROM checkins
               WHERE user_id = %s AND created_at > now() - make_interval(days => %s)
               GROUP BY subject ORDER BY minutes DESC""",
            (user_id, STATS_DAYS),
        ).fetchall()
    if rows is None:
        raise HTTPException(500)
    data = {
        "user_id": user_id,
        "days": STATS_DAYS,
        "total_minutes": sum(r[1] for r in rows),
        "subjects": [{"subject": r[0], "minutes": r[1], "avg_done": r[2], "count": r[3]} for r in rows],
        "generated_at": time.time(),
    }
    _cache_set(key, json.dumps(data, ensure_ascii=False))
    return data


def _cache_ok() -> bool:
    return CACHE_ENABLED and cache is not None and time.monotonic() >= _cache_down_until


def _cache_failed():
    """캐시가 한 번 실패하면 잠시 건너뛴다. 요청마다 죽은 캐시를 기다리지 않게 하는 간단한 차단기."""
    global _cache_down_until
    _cache_down_until = time.monotonic() + CACHE_COOLDOWN


def _cache_get(key: str):
    if not _cache_ok():
        return None
    try:
        return cache.get(key)
    except redis.RedisError:
        _cache_failed()
        return None  # 캐시가 죽으면 DB로 대체 (느려질 뿐 멈추지 않음)


def _cache_set(key: str, value: str):
    if _cache_ok():
        try:
            cache.setex(key, CACHE_TTL, value)
        except redis.RedisError:
            _cache_failed()


def _cache_delete(key: str):
    if _cache_ok():
        try:
            cache.delete(key)
        except redis.RedisError:
            _cache_failed()
