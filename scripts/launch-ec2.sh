#!/bin/bash
# Launches a Free Tier EC2 server with the AWS CLI (Lab 9 style automation).
#
# Usage:   ./scripts/launch-ec2.sh <server-name> <port> [<port> ...]
# Example: ./scripts/launch-ec2.sh shopeasy-k3s 22 80
#          ./scripts/launch-ec2.sh shopeasy-monitoring 22 9090 3000
#
# Optional: INSTANCE_TYPE=t3.small ./scripts/launch-ec2.sh ...
#           (only if your account's Free Tier lists t3.small as eligible)

set -e

NAME=$1
shift
PORTS="$@"
REGION=ap-southeast-2
KEY_NAME=shopeasy-key
ROLE_NAME=shopeasy-ec2-role
INSTANCE_TYPE=${INSTANCE_TYPE:-t3.micro}

if [ -z "$NAME" ] || [ -z "$PORTS" ]; then
  echo "Usage: $0 <server-name> <port> [<port> ...]"
  exit 1
fi

# 1. SSH key pair (created once, saved in your home folder, never in the repo)
if [ ! -f ~/$KEY_NAME.pem ]; then
  aws ec2 create-key-pair --key-name $KEY_NAME --query KeyMaterial --output text --region $REGION > ~/$KEY_NAME.pem
  chmod 400 ~/$KEY_NAME.pem
  echo "Created key pair ~/$KEY_NAME.pem"
fi

# 2. Security group with the requested ports
VPC_ID=$(aws ec2 describe-vpcs --filters Name=isDefault,Values=true \
  --query "Vpcs[0].VpcId" --output text --region $REGION)
SG_ID=$(aws ec2 create-security-group --group-name $NAME-sg \
  --description "Security group for $NAME" --vpc-id $VPC_ID \
  --query GroupId --output text --region $REGION)
for PORT in $PORTS; do
  aws ec2 authorize-security-group-ingress --group-id $SG_ID \
    --protocol tcp --port $PORT --cidr 0.0.0.0/0 --region $REGION > /dev/null
  echo "Opened port $PORT"
done

# 3. Latest Amazon Linux 2023 image
AMI_ID=$(aws ssm get-parameters \
  --names /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64 \
  --query "Parameters[0].Value" --output text --region $REGION)

# 4. Launch the server (the IAM role lets CodeBuild send commands through SSM)
INSTANCE_ID=$(aws ec2 run-instances \
  --image-id $AMI_ID \
  --instance-type $INSTANCE_TYPE \
  --key-name $KEY_NAME \
  --security-group-ids $SG_ID \
  --iam-instance-profile Name=$ROLE_NAME \
  --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=$NAME}]" \
  --query "Instances[0].InstanceId" --output text --region $REGION)

echo "Waiting for $INSTANCE_ID to start..."
aws ec2 wait instance-running --instance-ids $INSTANCE_ID --region $REGION

PUBLIC_IP=$(aws ec2 describe-instances --instance-ids $INSTANCE_ID \
  --query "Reservations[0].Instances[0].PublicIpAddress" --output text --region $REGION)
PRIVATE_IP=$(aws ec2 describe-instances --instance-ids $INSTANCE_ID \
  --query "Reservations[0].Instances[0].PrivateIpAddress" --output text --region $REGION)

echo "----------------------------------------"
echo "Server:     $NAME ($INSTANCE_TYPE)"
echo "Instance:   $INSTANCE_ID"
echo "Public IP:  $PUBLIC_IP"
echo "Private IP: $PRIVATE_IP"
echo "SSH:        ssh -i ~/$KEY_NAME.pem ec2-user@$PUBLIC_IP"
echo "----------------------------------------"
