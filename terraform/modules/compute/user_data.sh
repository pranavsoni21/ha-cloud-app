#!/bin/bash
set -euo pipefail
exec > >(tee /var/log/user-data.log | logger -t user-data) 2>&1

echo "=== HA Cloud App Bootstrap ==="
echo "Timestamp: $(date)"

# ── System updates ────────────────────────────────────────────────────────────
yum update -y
yum install -y docker aws-cli jq

# ── Start Docker ──────────────────────────────────────────────────────────────
systemctl enable docker
systemctl start docker

# ── Environment variables ─────────────────────────────────────────────────────
AWS_REGION="${aws_region}"
DB_SECRET_NAME="${db_secret_name}"
DB_HOST="${db_host}"
PROJECT="${project}"

# Get the ECR registry URL from SSM (or use env variable)
# For local dev, pull from Docker Hub; in production, use ECR
IMAGE="pranavs-projects/ha-cloud-app:latest"

# ── Pull and run the application container ────────────────────────────────────
docker pull "$IMAGE" || {
  echo "Pull failed, using local build fallback"
}

docker run -d \
  --name ha-app \
  --restart unless-stopped \
  -p 8000:8000 \
  -e AWS_REGION="$AWS_REGION" \
  -e DB_SECRET_NAME="$DB_SECRET_NAME" \
  -e DB_HOST="$DB_HOST" \
  -e APP_ENV="production" \
  "$IMAGE"

echo "=== Bootstrap complete ==="
