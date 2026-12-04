#!/bin/bash
# Called by CodeBuild (buildspec.yml, post_build).
# Runs "shopeasy-deploy <image>" on the k3s server using AWS Systems Manager (SSM),
# so no SSH key or open Kubernetes port is needed.
#
# Usage: bash scripts/deploy-k3s.sh <image-uri:tag>

set -e

IMAGE=$1
REGION=ap-southeast-2

INSTANCE_ID=$(aws ec2 describe-instances \
  --filters "Name=tag:Name,Values=shopeasy-k3s" "Name=instance-state-name,Values=running" \
  --query "Reservations[0].Instances[0].InstanceId" --output text --region $REGION)

if [ "$INSTANCE_ID" == "None" ] || [ -z "$INSTANCE_ID" ]; then
  echo "No running shopeasy-k3s server found. Start it and run the pipeline again."
  exit 1
fi

echo "Deploying $IMAGE to $INSTANCE_ID"

CMD_ID=$(aws ssm send-command \
  --instance-ids $INSTANCE_ID \
  --document-name AWS-RunShellScript \
  --comment "ShopEasy deploy" \
  --parameters "commands=[\"/usr/local/bin/shopeasy-deploy $IMAGE\"]" \
  --query Command.CommandId --output text --region $REGION)

# Wait until the rolling update finishes (fails the build if it fails)
aws ssm wait command-executed --command-id $CMD_ID --instance-id $INSTANCE_ID --region $REGION

aws ssm get-command-invocation --command-id $CMD_ID --instance-id $INSTANCE_ID \
  --query StandardOutputContent --output text --region $REGION
