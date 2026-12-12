#!/usr/bin/env bash
# 앱 이미지를 빌드해 Terraform이 만든 ECR에 올린다. 사용법: scripts/push-image.sh v1
set -euo pipefail
TAG="${1:?image tag (예: v1)}"
cd "$(dirname "$0")/.."
REPO=$(terraform -chdir=terraform output -raw ecr_repository_url)
REGION=$(echo "$REPO" | cut -d. -f4)
# WSL+Docker Desktop의 자격증명 도우미(desktop.exe)가 ECR 토큰 저장에 실패해서, 이 스크립트 동안만 임시 설정 폴더를 쓴다
export DOCKER_CONFIG=$(mktemp -d)
trap 'rm -rf "$DOCKER_CONFIG"' EXIT
aws ecr get-login-password --region "$REGION" | docker login --username AWS --password-stdin "${REPO%%/*}" >/dev/null
docker build -t "$REPO:$TAG" app
docker push "$REPO:$TAG" | tail -1 | sed -E 's/[0-9]{12}/************/g'
