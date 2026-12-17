#!/bin/bash
# Build, push to ECR (tag = git SHA) and deploy. Commit and push first.
set -euo pipefail
cd "$(dirname "$0")/.."
export AWS_DEFAULT_REGION=us-east-1
TAG=${1:-$(git rev-parse --short HEAD)}
ECR=$(aws ecr describe-repositories --repository-names ci-duman-omirgali-7469-app --query 'repositories[0].repositoryUri' --output text)
aws ecr get-login-password | docker login -u AWS --password-stdin "${ECR%%/*}"
if ! aws ecr describe-images --repository-name ci-duman-omirgali-7469-app --image-ids imageTag="$TAG" >/dev/null 2>&1; then
  docker build -t "$ECR:$TAG" .
  docker push "$ECR:$TAG"
fi
./scripts/ssm.sh k3s-server "cd /opt/app && git pull -q && bash ./scripts/deploy.sh $TAG"
