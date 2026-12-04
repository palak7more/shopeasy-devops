#!/bin/bash
# Deletes everything this project created (Lab 9 style automation).
# Run from AWS CloudShell inside the repo folder.

REGION=ap-southeast-2

echo "1. Terminating EC2 servers..."
INSTANCE_IDS=$(aws ec2 describe-instances \
  --filters "Name=tag:Name,Values=shopeasy-k3s,shopeasy-monitoring" "Name=instance-state-name,Values=pending,running,stopping,stopped" \
  --query "Reservations[].Instances[].InstanceId" --output text --region $REGION)
if [ -n "$INSTANCE_IDS" ]; then
  aws ec2 terminate-instances --instance-ids $INSTANCE_IDS --region $REGION > /dev/null
  aws ec2 wait instance-terminated --instance-ids $INSTANCE_IDS --region $REGION
fi

echo "2. Deleting security groups and key pair..."
aws ec2 delete-security-group --group-name shopeasy-k3s-sg --region $REGION
aws ec2 delete-security-group --group-name shopeasy-monitoring-sg --region $REGION
aws ec2 delete-key-pair --key-name shopeasy-key --region $REGION
rm -f ~/shopeasy-key.pem

echo "3. Deleting the ECR repository and its images..."
aws ecr delete-repository --repository-name shopeasy --force --region $REGION > /dev/null

echo "4. Deleting the pipeline and build project..."
aws codepipeline delete-pipeline --name shopeasy-pipeline --region $REGION
aws codebuild delete-project --name shopeasy-build --region $REGION > /dev/null

echo "5. Deleting the Lambda function and log groups..."
aws lambda delete-function --function-name shopeasy-health-check --region $REGION
aws logs delete-log-group --log-group-name /shopeasy/deployments --region $REGION
aws logs delete-log-group --log-group-name /shopeasy/codebuild --region $REGION
aws logs delete-log-group --log-group-name /aws/lambda/shopeasy-health-check --region $REGION

echo "Done. In the S3 console, empty and delete the codepipeline-ap-southeast-2-* bucket."
echo "Optional: delete the IAM roles and the shopeasy-github connection in the console."
