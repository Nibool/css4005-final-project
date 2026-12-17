#!/bin/bash
# Logical backup to S3 (RPO 4 h: runs every 3 h). Retention: bucket lifecycle, 7 days.
set -euo pipefail
export PATH=$PATH:/snap/bin AWS_DEFAULT_REGION=us-east-1
F=campus-$(date -u +%Y%m%dT%H%M%SZ).sql.gz
mysqldump --single-transaction --set-gtid-purged=OFF campus | gzip > "/tmp/$F"
aws s3 cp "/tmp/$F" "s3://$BUCKET/backups/$F"
rm "/tmp/$F"
