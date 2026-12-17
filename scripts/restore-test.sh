#!/bin/bash
# Run on db-primary: restore the newest backup into a fresh database and time it.
set -euo pipefail
export PATH=$PATH:/snap/bin AWS_DEFAULT_REGION=us-east-1
BUCKET=$(grep -o 'BUCKET=[^ ]*' /etc/cron.d/campus | cut -d= -f2)
START=$(date +%s)
KEY=$(aws s3 ls "s3://$BUCKET/backups/" | sort | tail -1 | awk '{print $4}')
mysql -e 'DROP DATABASE IF EXISTS campus_restore; CREATE DATABASE campus_restore'
aws s3 cp "s3://$BUCKET/backups/$KEY" - | gunzip | mysql campus_restore
mysql -e 'SELECT COUNT(*) AS original FROM campus.items; SELECT COUNT(*) AS restored FROM campus_restore.items'
echo "restored $KEY in $(($(date +%s) - START)) s"
