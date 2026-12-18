#!/usr/bin/env bash
# Build the Chanak FastAPI images and push them to AWS ECR.
#   toy-api   (app:app,  port 8000) -> chanak-backend
#   voice-api (main:app, port 8081) -> chanak-voice
# Usage: ./deploy-ecr.sh [all|toy|voice] [tag]
# Env overrides: AWS_REGION, AWS_PROFILE
set -euo pipefail
cd "$(dirname "$0")"

ONLY="${1:-all}"
REGION="${AWS_REGION:-ap-southeast-2}"
TAG="${2:-$(git rev-parse --short HEAD 2>/dev/null || date +%Y%m%d-%H%M%S)}"

# name|repository|module|port
APIS=(
  "toy|chanak-backend|app:app|8000"
  "voice|chanak-voice|main:app|8081"
)

ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"
REGISTRY="${ACCOUNT_ID}.dkr.ecr.${REGION}.amazonaws.com"

echo "==> Logging in to ${REGISTRY}..."
aws ecr get-login-password --region "$REGION" | docker login --username AWS --password-stdin "$REGISTRY"

for spec in "${APIS[@]}"; do
  IFS='|' read -r name repo module port <<< "$spec"
  [[ "$ONLY" == "all" || "$ONLY" == "$name" ]] || continue

  aws ecr describe-repositories --repository-names "$repo" --region "$REGION" >/dev/null 2>&1 \
    || { echo "ECR repository '$repo' not found in $REGION (or no access)." >&2; exit 1; }

  uri="${REGISTRY}/${repo}"
  echo "==> Building ${name}-api -> ${uri}:${TAG}..."
  docker build --platform linux/amd64 \
    --build-arg "APP_MODULE=${module}" \
    --build-arg "APP_PORT=${port}" \
    -t "${uri}:${TAG}" -t "${uri}:latest" .
  echo "==> Pushing ${name}-api..."
  docker push "${uri}:${TAG}"
  docker push "${uri}:latest"
  echo "  ${name}-api (port ${port}): ${uri}:latest"
done
