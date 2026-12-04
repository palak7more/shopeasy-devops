#!/bin/bash
# Writes one deployment message to CloudWatch Logs (Lab 8).
# Usage: bash scripts/log-deploy.sh <image-tag>

TAG=$1
REGION=ap-southeast-2

aws logs put-log-events \
  --log-group-name /shopeasy/deployments \
  --log-stream-name pipeline \
  --log-events "[{\"timestamp\": $(date +%s000), \"message\": \"Pipeline deployed image $TAG to k3s\"}]" \
  --region $REGION
