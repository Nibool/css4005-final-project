#!/bin/bash
# Run a command on a VM without SSH: ssm.sh k3s-server "kubectl get nodes"
set -euo pipefail
export AWS_DEFAULT_REGION=us-east-1
ID=$(aws ec2 describe-instances --filters "Name=tag:Name,Values=ci-duman-omirgali-7469-$1" \
  "Name=instance-state-name,Values=running" --query 'Reservations[0].Instances[0].InstanceId' --output text)
PARAMS=$(python3 -c 'import json,sys; print(json.dumps({"commands":["export AWS_DEFAULT_REGION=us-east-1 KUBECONFIG=/etc/rancher/k3s/k3s.yaml PATH=$PATH:/snap/bin:/usr/local/bin", sys.argv[1]]}))' "$2")
CMD=$(aws ssm send-command --instance-ids "$ID" --document-name AWS-RunShellScript \
  --parameters "$PARAMS" --query Command.CommandId --output text)
while :; do
  sleep 3
  S=$(aws ssm get-command-invocation --command-id "$CMD" --instance-id "$ID" --query Status --output text 2>/dev/null || echo Pending)
  case $S in Pending | InProgress | Delayed) ;; *) break ;; esac
done
aws ssm get-command-invocation --command-id "$CMD" --instance-id "$ID" \
  --query '[StandardOutputContent,StandardErrorContent]' --output text
[ "$S" = Success ]
