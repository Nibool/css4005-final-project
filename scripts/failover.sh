#!/bin/bash
# Run on your laptop: stop the primary, promote the replica, repoint the app.
set -euo pipefail
cd "$(dirname "$0")"
START=$(date +%s)
./ssm.sh db-primary "systemctl stop mysql"
./ssm.sh db-replica "mysql -e 'STOP REPLICA; RESET REPLICA ALL; SET PERSIST super_read_only=OFF; SET PERSIST read_only=OFF'"
IP=$(aws ec2 describe-instances --region us-east-1 --filters "Name=tag:Name,Values=*-db-replica" \
  "Name=instance-state-name,Values=running" --query 'Reservations[0].Instances[0].PrivateIpAddress' --output text)
./ssm.sh k3s-server "sed -i s/^DB_HOST=.*/DB_HOST=$IP/ /etc/project.env && . /etc/project.env && kubectl patch cm campus --type merge -p '{\"data\":{\"DB_URL\":\"mysql+pymysql://app_rw:\${DB_PASSWORD}@'$IP':3306/campus\"}}' && kubectl rollout restart deploy/campus && kubectl rollout status deploy/campus"
echo "failover took $(($(date +%s) - START)) s"
