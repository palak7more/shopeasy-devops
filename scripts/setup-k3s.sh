#!/bin/bash
# Run this ON the shopeasy-k3s server (after SSH).
# 1. Adds 1 GB of swap memory (t3.micro has only 1 GB RAM)
# 2. Installs k3s, a lightweight, free Kubernetes that runs on a single server
# 3. Installs the "shopeasy-deploy" helper used by you and by the CI/CD pipeline

set -e

# 1. Swap file so Kubernetes has enough memory
if [ ! -f /swapfile ]; then
  sudo dd if=/dev/zero of=/swapfile bs=1M count=1024
  sudo chmod 600 /swapfile
  sudo mkswap /swapfile
  sudo swapon /swapfile
  echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab
  echo "Swap added"
fi

# 2. Install k3s (Traefik is disabled to save memory; the built-in ServiceLB stays on)
curl -sfL https://get.k3s.io | \
  INSTALL_K3S_SKIP_SELINUX_RPM=true \
  INSTALL_K3S_SELINUX_WARN=true \
  INSTALL_K3S_EXEC="--write-kubeconfig-mode 644 --disable traefik" \
  sh -

# 3. Helper: refresh the ECR login secret, then roll out a new image
#    Usage: sudo shopeasy-deploy <ecr-image-uri:tag>
sudo tee /usr/local/bin/shopeasy-deploy > /dev/null <<'EOF'
#!/bin/bash
set -e
IMAGE=$1
if [ -z "$IMAGE" ]; then
  echo "Usage: shopeasy-deploy <ecr-image-uri:tag>"
  exit 1
fi
REGISTRY=${IMAGE%%/*}                         # 123456789012.dkr.ecr.ap-southeast-2.amazonaws.com
REGION=$(echo $REGISTRY | cut -d. -f4)        # ap-southeast-2
KUBECTL=/usr/local/bin/kubectl

# ECR passwords last 12 hours, so create a fresh login secret every time
TOKEN=$(aws ecr get-login-password --region $REGION)
$KUBECTL create secret docker-registry ecr-secret \
  --docker-server=$REGISTRY --docker-username=AWS --docker-password="$TOKEN" \
  --dry-run=client -o yaml | $KUBECTL apply -f -

# If the app is already deployed, switch it to the new image (rolling update)
if $KUBECTL get deployment shopeasy > /dev/null 2>&1; then
  $KUBECTL set image deployment/shopeasy shopeasy=$IMAGE
  $KUBECTL rollout status deployment/shopeasy --timeout=180s
fi
EOF
sudo chmod +x /usr/local/bin/shopeasy-deploy

# 4. Wait for the node to be ready
echo "Waiting for Kubernetes to start..."
sleep 30
kubectl get nodes
