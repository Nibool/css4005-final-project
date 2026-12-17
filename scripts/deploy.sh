#!/bin/bash
# Run on k3s-server: deploy.sh <image tag>. Rolls back if the rollout fails.
set -euo pipefail
export PATH=$PATH:/snap/bin:/usr/local/bin AWS_DEFAULT_REGION=us-east-1
. /etc/project.env
export TAG=$1 IMAGE=$ECR:$1 BUCKET DB_HOST APP_NAME APP_OWNER PREFIX
get() { local v; v=$(aws ssm get-parameter --name "/$PREFIX/$1" --with-decryption --query Parameter.Value --output text); printf "%s" "$v"; }

install -d -m 700 /run/campus
get db_app_rw > /run/campus/DB_PASSWORD
get secret_key > /run/campus/SECRET_KEY
chmod 400 /run/campus/*
kubectl create secret generic campus --from-file=/run/campus --dry-run=client -o yaml | kubectl apply -f -
kubectl create secret docker-registry ecr --docker-server="${ECR%%/*}" --docker-username=AWS \
  --docker-password="$(aws ecr get-login-password)" --dry-run=client -o yaml | kubectl apply -f -

for f in /opt/app/k8s/*.yaml; do
  envsubst '$IMAGE $TAG $BUCKET $DB_HOST $APP_NAME $APP_OWNER $PREFIX' < "$f" | kubectl apply -f -
done
kubectl -n kube-system scale deploy coredns --replicas=2
if ! kubectl rollout status deploy/campus --timeout=180s; then
  kubectl rollout undo deploy/campus
  exit 1
fi
kubectl get pods -o wide
