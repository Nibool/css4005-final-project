#!/bin/bash
# Delete every object version and delete marker, then the bucket (used by terraform destroy).
export AWS_DEFAULT_REGION=us-east-1
B=$1
while :; do
  V=$(aws s3api list-object-versions --bucket "$B" --max-items 500 --output json) || exit 0
  echo "$V" | jq -e '((.Versions // []) + (.DeleteMarkers // [])) | length > 0' >/dev/null || break
  echo "$V" | jq '{Objects: (((.Versions // []) + (.DeleteMarkers // [])) | map({Key, VersionId})), Quiet: true}' > /tmp/s3-del.json
  aws s3api delete-objects --bucket "$B" --delete file:///tmp/s3-del.json >/dev/null
done
aws s3api delete-bucket --bucket "$B"
