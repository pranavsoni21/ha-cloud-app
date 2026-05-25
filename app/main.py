"""
High-Availability Cloud Application
FastAPI service demonstrating HA patterns with failover and load balancing.
"""

import os
import time
import socket
import logging
import boto3
import json
from contextlib import asynccontextmanager
from datetime import datetime

from fastapi import FastAPI, HTTPException, Request
from fastapi.responses import JSONResponse
from sqlalchemy import create_engine, text
from sqlalchemy.pool import QueuePool
from prometheus_client import Counter, Histogram, Gauge, generate_latest, CONTENT_TYPE_LATEST
from starlette.responses import Response

# ── Logging ──────────────────────────────────────────────────────────────────
logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(name)s: %(message)s",
)
logger = logging.getLogger("ha-app")

# ── Prometheus Metrics ───────────────────────────────────────────────────────
REQUEST_COUNT = Counter(
    "http_requests_total", "Total HTTP requests", ["method", "endpoint", "status"]
)
REQUEST_LATENCY = Histogram(
    "http_request_duration_seconds", "HTTP request latency", ["endpoint"]
)
DB_QUERY_LATENCY = Histogram(
    "db_query_duration_seconds", "Database query latency", ["query_type"]
)
ACTIVE_CONNECTIONS = Gauge("active_connections", "Number of active DB connections")
INSTANCE_UP = Gauge("instance_up", "Whether this instance is healthy (1=up, 0=down)")

# ── Instance Metadata ────────────────────────────────────────────────────────
def get_instance_metadata() -> dict:
    """Fetch EC2 instance metadata (works on EC2; falls back to defaults locally)."""
    try:
        import urllib.request
        # IMDSv2 token
        token_req = urllib.request.Request(
            "http://169.254.169.254/latest/api/token",
            headers={"X-aws-ec2-metadata-token-ttl-seconds": "21600"},
            method="PUT",
        )
        with urllib.request.urlopen(token_req, timeout=2) as resp:
            token = resp.read().decode()

        def imds(path):
            req = urllib.request.Request(
                f"http://169.254.169.254/latest/meta-data/{path}",
                headers={"X-aws-ec2-metadata-token": token},
            )
            with urllib.request.urlopen(req, timeout=2) as r:
                return r.read().decode()

        return {
            "instance_id": imds("instance-id"),
            "availability_zone": imds("placement/availability-zone"),
            "instance_type": imds("instance-type"),
            "local_ipv4": imds("local-ipv4"),
            "hostname": socket.gethostname(),
        }
    except Exception:
        return {
            "instance_id": os.getenv("INSTANCE_ID", "local-dev"),
            "availability_zone": os.getenv("AVAILABILITY_ZONE", "local"),
            "instance_type": "local",
            "local_ipv4": socket.gethostbyname(socket.gethostname()),
            "hostname": socket.gethostname(),
        }


# ── Database ──────────────────────────────────────────────────────────────────
def get_db_credentials() -> dict:
    """Retrieve DB credentials from AWS Secrets Manager or environment variables."""
    secret_name = os.getenv("DB_SECRET_NAME")
    if secret_name:
        try:
            client = boto3.client("secretsmanager", region_name=os.getenv("AWS_REGION", "ap-south-1"))
            secret = client.get_secret_value(SecretId=secret_name)
            return json.loads(secret["SecretString"])
        except Exception as e:
            logger.warning(f"Could not fetch secret {secret_name}: {e}. Falling back to env vars.")

    return {
        "username": os.getenv("DB_USER", "admin"),
        "password": os.getenv("DB_PASSWORD", "changeme"),
        "host":     os.getenv("DB_HOST", "localhost"),
        "port":     os.getenv("DB_PORT", "3306"),
        "dbname":   os.getenv("DB_NAME", "haapp"),
    }


def create_db_engine():
    creds = get_db_credentials()
    url = (
        f"mysql+pymysql://{creds['username']}:{creds['password']}"
        f"@{creds['host']}:{creds['port']}/{creds['dbname']}"
    )
    return create_engine(
        url,
        poolclass=QueuePool,
        pool_size=5,
        max_overflow=10,
        pool_pre_ping=True,       # Detect stale connections (critical for RDS failover)
        pool_recycle=300,         # Recycle connections every 5 min
        connect_args={"connect_timeout": 10},
    )


# ── App Lifespan ──────────────────────────────────────────────────────────────
engine = None
metadata = {}

@asynccontextmanager
async def lifespan(app: FastAPI):
    global engine, metadata
    metadata = get_instance_metadata()
    logger.info(f"Starting on instance {metadata['instance_id']} in {metadata['availability_zone']}")
    INSTANCE_UP.set(1)
    try:
        engine = create_db_engine()
        logger.info("Database engine created.")
    except Exception as e:
        logger.error(f"DB engine creation failed: {e}")
    yield
    INSTANCE_UP.set(0)
    if engine:
        engine.dispose()
    logger.info("Application shutdown complete.")


app = FastAPI(
    title="HA Cloud Application",
    description="High-Availability demo with Failover and Load Balancing",
    version="1.0.0",
    lifespan=lifespan,
)


# ── Middleware: metrics ───────────────────────────────────────────────────────
@app.middleware("http")
async def metrics_middleware(request: Request, call_next):
    start = time.time()
    response = await call_next(request)
    duration = time.time() - start
    endpoint = request.url.path
    REQUEST_COUNT.labels(
        method=request.method, endpoint=endpoint, status=response.status_code
    ).inc()
    REQUEST_LATENCY.labels(endpoint=endpoint).observe(duration)
    return response


# ── Routes ────────────────────────────────────────────────────────────────────
@app.get("/", summary="Root — shows which instance served the request")
async def root():
    """Useful for verifying load balancing: refresh and watch instance_id change."""
    return {
        "message": "High-Availability Cloud Application",
        "served_by": metadata,
        "timestamp": datetime.utcnow().isoformat(),
    }


@app.get("/health", summary="ALB health check endpoint")
async def health():
    """
    ALB polls this endpoint every 10 seconds.
    Returns 200 if healthy, 503 if DB is unreachable.
    """
    db_ok = False
    if engine:
        try:
            with engine.connect() as conn:
                conn.execute(text("SELECT 1"))
            db_ok = True
        except Exception as e:
            logger.warning(f"Health check DB ping failed: {e}")

    if not db_ok:
        INSTANCE_UP.set(0)
        raise HTTPException(status_code=503, detail={"status": "unhealthy", "db": "unreachable"})

    INSTANCE_UP.set(1)
    return {
        "status": "healthy",
        "instance_id": metadata.get("instance_id"),
        "availability_zone": metadata.get("availability_zone"),
        "db": "connected",
        "timestamp": datetime.utcnow().isoformat(),
    }


@app.get("/metrics", summary="Prometheus metrics scrape endpoint")
async def metrics():
    return Response(generate_latest(), media_type=CONTENT_TYPE_LATEST)


@app.get("/info", summary="Detailed instance and system information")
async def info():
    return {
        "instance": metadata,
        "environment": {
            "db_host": os.getenv("DB_HOST", "not-set"),
            "aws_region": os.getenv("AWS_REGION", "not-set"),
            "app_env": os.getenv("APP_ENV", "development"),
        },
        "timestamp": datetime.utcnow().isoformat(),
    }


@app.get("/db/ping", summary="Test database connectivity")
async def db_ping():
    if not engine:
        raise HTTPException(status_code=503, detail="Database engine not initialised")
    try:
        start = time.time()
        with engine.connect() as conn:
            conn.execute(text("SELECT 1"))
        latency_ms = round((time.time() - start) * 1000, 2)
        DB_QUERY_LATENCY.labels(query_type="ping").observe(latency_ms / 1000)
        ACTIVE_CONNECTIONS.set(engine.pool.checkedin())
        return {
            "status": "ok",
            "latency_ms": latency_ms,
            "pool_size": engine.pool.size(),
            "checked_in": engine.pool.checkedin(),
        }
    except Exception as e:
        logger.error(f"DB ping failed: {e}")
        raise HTTPException(status_code=503, detail=str(e))


@app.post("/db/log-event", summary="Write a server event to the database")
async def log_event(event_type: str = "heartbeat", details: str = ""):
    if not engine:
        raise HTTPException(status_code=503, detail="Database engine not initialised")
    try:
        with engine.connect() as conn:
            conn.execute(
                text(
                    "INSERT INTO server_logs (server_id, availability_zone, event_type, event_time, details) "
                    "VALUES (:server_id, :az, :event_type, NOW(), :details)"
                ),
                {
                    "server_id": metadata.get("instance_id", "unknown"),
                    "az": metadata.get("availability_zone", "unknown"),
                    "event_type": event_type,
                    "details": details,
                },
            )
            conn.commit()
        return {"status": "logged", "event_type": event_type}
    except Exception as e:
        logger.error(f"DB write failed: {e}")
        raise HTTPException(status_code=500, detail=str(e))
