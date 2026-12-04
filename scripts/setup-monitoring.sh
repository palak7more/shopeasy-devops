#!/bin/bash
# Run this ON the shopeasy-monitoring server (after SSH), from the folder that
# contains prometheus.yml (copied from monitoring/ in this repo).
#
# Usage: bash setup-monitoring.sh <k3s-server-private-ip>
# Installs Prometheus, Node Exporter and Grafana (Lab 7).

set -e

APP_IP=$1
if [ -z "$APP_IP" ]; then
  echo "Usage: bash setup-monitoring.sh <k3s-server-private-ip>"
  exit 1
fi

# 1. Prometheus
cd /opt
sudo curl -sLO https://github.com/prometheus/prometheus/releases/download/v2.52.0/prometheus-2.52.0.linux-amd64.tar.gz
sudo tar -xzf prometheus-2.52.0.linux-amd64.tar.gz
sudo rm -rf prometheus && sudo mv prometheus-2.52.0.linux-amd64 prometheus

# 2. Node Exporter (server CPU, memory, disk metrics)
sudo curl -sLO https://github.com/prometheus/node_exporter/releases/download/v1.8.1/node_exporter-1.8.1.linux-amd64.tar.gz
sudo tar -xzf node_exporter-1.8.1.linux-amd64.tar.gz
nohup /opt/node_exporter-1.8.1.linux-amd64/node_exporter > /tmp/node_exporter.log 2>&1 &

# 3. Prometheus config: put the app server's IP into prometheus.yml
cd ~
sed "s/APP_SERVER_IP/$APP_IP/" prometheus.yml | sudo tee /opt/prometheus/prometheus.yml > /dev/null
cd /opt/prometheus
sudo nohup ./prometheus --config.file=prometheus.yml > /tmp/prometheus.log 2>&1 &

# 4. Grafana
sudo dnf install -y https://dl.grafana.com/oss/release/grafana-10.2.3-1.x86_64.rpm
sudo systemctl enable grafana-server
sudo systemctl start grafana-server

PUBLIC_IP=$(curl -s -H "X-aws-ec2-metadata-token: $(curl -s -X PUT http://169.254.169.254/latest/api/token -H 'X-aws-ec2-metadata-token-ttl-seconds: 60')" http://169.254.169.254/latest/meta-data/public-ipv4)
echo "----------------------------------------"
echo "Prometheus: http://$PUBLIC_IP:9090"
echo "Grafana:    http://$PUBLIC_IP:3000  (admin / admin)"
echo "----------------------------------------"
