#!/bin/bash
# Snapshot the MySQL data disk, delete snapshots older than 7 days.
set -euo pipefail
export PATH=$PATH:/snap/bin AWS_DEFAULT_REGION=us-east-1
DEV=$(findmnt -no SOURCE /var/lib/mysql)
VOL=$(lsblk -dno SERIAL "$DEV" | sed 's/^vol/vol-/')
aws ec2 create-snapshot --volume-id "$VOL" --description "$PREFIX db data" \
  --tag-specifications "ResourceType=snapshot,Tags=[{Key=Project,Value=$PREFIX},{Key=Name,Value=$PREFIX-db}]"
OLD=$(date -u -d '7 days ago' +%Y-%m-%d)
for s in $(aws ec2 describe-snapshots --owner-ids self --filters "Name=tag:Project,Values=$PREFIX" \
  --query "Snapshots[?StartTime<'$OLD'].SnapshotId" --output text); do
  aws ec2 delete-snapshot --snapshot-id "$s"
done
