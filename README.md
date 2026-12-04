# ShopEasy DevOps: CI/CD Pipeline to Kubernetes on AWS (Free Tier)

A small Node.js shop app taken all the way from code to a live, monitored website on AWS.
It is built and deployed on every `git push`, runs on Kubernetes, and is watched with logs, dashboards and a serverless health check.
Every service used stays inside the **AWS Free Tier**.

```mermaid
flowchart LR
    Dev[Developer<br/>CloudShell] -->|git push| GH[GitHub<br/>shopeasy-devops]
    GH -->|trigger| CP[AWS CodePipeline]
    CP --> CB[AWS CodeBuild<br/>docker build]
    CB -->|push image| ECR[Amazon ECR<br/>Sydney]
    CB -->|SSM: kubectl set image| K3S[EC2 t3.micro<br/>k3s Kubernetes<br/>2 ShopEasy pods]
    ECR -->|pull image| K3S
    CB -->|deploy log| CW[CloudWatch Logs]
    User[Users] -->|http :80| K3S
    PROM[EC2 t3.micro<br/>Prometheus + Grafana] -->|scrape /metrics| K3S
    LAMBDA[AWS Lambda<br/>Python health check] -->|GET /health| K3S
```

## Tech Stack

| Area | Tools |
| --- | --- |
| App | Node.js, Express, prom-client |
| Version control | Git, GitHub (feature branches, Pull Requests, pre-commit hook) |
| Containers | Docker, Amazon ECR (private) |
| Orchestration | Kubernetes (k3s) on Amazon EC2, built-in ServiceLB load balancer |
| CI/CD | AWS CodePipeline, AWS CodeBuild, AWS Systems Manager (SSM) Run Command |
| Logging | Amazon CloudWatch Logs |
| Monitoring | Prometheus, Node Exporter, Grafana |
| Serverless | AWS Lambda (Python 3.13) |
| Automation | AWS CLI and Bash scripts |

## Features

- **Pages:** `/` home (shows the deployed version), `/products`, `/billing`
- **`/health`:** used by Kubernetes readiness/liveness probes and by the Lambda health check
- **`/metrics`:** request counts per page for Prometheus
- **Automatic deploys:** every push to `main` builds a new image tagged with the commit ID and rolls it out with zero downtime
- **Deployment history:** each deploy writes a line to the `/shopeasy/deployments` CloudWatch log group
- **Dashboards:** Grafana shows requests per page and server CPU/memory
- **One-command setup and cleanup:** EC2 servers are launched and everything is deleted by scripts

## Repository Structure

```
shopeasy-devops/
├── app.js                       # Express app (pages, /health, /metrics)
├── package.json
├── Dockerfile                   # Container image (Node 20 Alpine)
├── .dockerignore
├── .gitignore
├── buildspec.yml                # CodeBuild: build → push → deploy → log
├── k8s/
│   ├── deployment.yaml          # 2 replicas, probes, resource limits
│   └── service.yaml             # LoadBalancer on port 80
├── scripts/
│   ├── pre-commit               # Git hook: blocks non-executable .sh files
│   ├── launch-ec2.sh            # Launch a Free Tier EC2 server with the AWS CLI
│   ├── setup-k3s.sh             # Install k3s Kubernetes on the app server
│   ├── deploy-k3s.sh            # Called by CodeBuild: rolling update via SSM
│   ├── log-deploy.sh            # Called by CodeBuild: CloudWatch deploy log
│   ├── setup-monitoring.sh      # Install Prometheus, Node Exporter, Grafana
│   └── cleanup.sh               # Delete every AWS resource
├── monitoring/
│   └── prometheus.yml           # Scrape config (app, node, prometheus)
└── lambda/
    └── health_check.py          # Lambda: is the site UP or DOWN?
```

## Run Locally

```bash
npm install
npm start                        # http://localhost:3000

# or with Docker
docker build -t shopeasy .
docker run -p 8080:3000 shopeasy # http://localhost:8080
```

## Deploy on AWS

All commands run in **AWS CloudShell**, region **ap-southeast-2 (Sydney)**. To use another region, change `REGION=` in `scripts/*.sh` and `buildspec.yml`.

### 1. Clone and install the Git hook

```bash
git clone https://github.com/<your-username>/shopeasy-devops.git && cd shopeasy-devops
cp scripts/pre-commit .git/hooks/pre-commit && chmod +x .git/hooks/pre-commit
```

### 2. Push the image to Amazon ECR

```bash
export REPO_URI=$(aws ecr create-repository --repository-name shopeasy \
  --image-scanning-configuration scanOnPush=true \
  --query "repository.repositoryUri" --output text)

# keep only the last 3 images, so storage stays inside the free 500 MB
aws ecr put-lifecycle-policy --repository-name shopeasy --lifecycle-policy-text \
  '{"rules":[{"rulePriority":1,"description":"keep last 3","selection":{"tagStatus":"any","countType":"imageCountMoreThan","countNumber":3},"action":{"type":"expire"}}]}'

aws ecr get-login-password | docker login --username AWS --password-stdin ${REPO_URI%%/*}
docker build -t $REPO_URI:v1 . && docker push $REPO_URI:v1

# point the Kubernetes file at your image and save it
sed -i "s|YOUR_ECR_REPO_URI|$REPO_URI|" k8s/deployment.yaml
git commit -am "Use my ECR image" && git push origin main
```

### 3. Create the EC2 role (once, in the console)

IAM → Roles → Create role → AWS service **EC2** → policies `AmazonSSMManagedInstanceCore` and `AmazonEC2ContainerRegistryReadOnly` → name it **`shopeasy-ec2-role`**.

### 4. Launch the Kubernetes server and deploy

```bash
./scripts/launch-ec2.sh shopeasy-k3s 22 80
scp -i ~/shopeasy-key.pem -r k8s scripts/setup-k3s.sh ec2-user@<K3S-PUBLIC-IP>:~
ssh -i ~/shopeasy-key.pem ec2-user@<K3S-PUBLIC-IP>

# on the server
bash setup-k3s.sh
sudo shopeasy-deploy <REPO_URI>:v1     # creates the ECR login secret
kubectl apply -f k8s/
kubectl get pods,svc
```

Open `http://<K3S-PUBLIC-IP>` in the browser.

### 5. CloudWatch log group

```bash
aws logs create-log-group --log-group-name /shopeasy/deployments
aws logs create-log-stream --log-group-name /shopeasy/deployments --log-stream-name pipeline
```

### 6. CI/CD pipeline

1. CodePipeline → Create pipeline → **Build custom pipeline**, name `shopeasy-pipeline`, pipeline type V2
2. Source: **GitHub (via GitHub App)**, repo `shopeasy-devops`, branch `main`
3. Build: **AWS CodeBuild** → create project `shopeasy-build`, Amazon Linux standard image, compute **general1.small** (Free Tier), **Privileged** on, buildspec from source, CloudWatch log group `/shopeasy/codebuild`
4. Skip test and deploy stages
5. Add to the CodeBuild role: `AmazonEC2ContainerRegistryPowerUser`, `CloudWatchLogsFullAccess`, and an inline policy allowing `ec2:DescribeInstances`, `ssm:SendCommand`, `ssm:GetCommandInvocation`, `ssm:ListCommandInvocations`

After that, every `git push origin main` rolls out a new version automatically.

### 7. Monitoring

```bash
./scripts/launch-ec2.sh shopeasy-monitoring 22 9090 3000
scp -i ~/shopeasy-key.pem monitoring/prometheus.yml scripts/setup-monitoring.sh ec2-user@<MON-PUBLIC-IP>:~
ssh -i ~/shopeasy-key.pem ec2-user@<MON-PUBLIC-IP>
bash setup-monitoring.sh <K3S-PRIVATE-IP>
```

In Grafana (`http://<MON-PUBLIC-IP>:3000`): add Prometheus data source `http://localhost:9090`, import dashboard **1860**, and add a panel with:

```
sum by (path) (rate(http_requests_total[1m]))
```

### 8. Lambda health check

Create a Python 3.13 function `shopeasy-health-check`, paste `lambda/health_check.py`, set `APP_URL=http://<K3S-PUBLIC-IP>`, timeout 10 s, and test with `{}`.

### 9. Cleanup

```bash
./scripts/cleanup.sh
```

## Staying Free

| Service | Free Tier used |
| --- | --- |
| EC2 | 2 × t3.micro. **Stop both servers when you are not working** (750 free hours a month are shared by all servers on older accounts) |
| ECR | 500 MB of private image storage (a lifecycle policy keeps only the last 3 images) |
| CodeBuild | 100 build minutes a month on general1.small |
| CodePipeline | V2 pipeline: 100 free action minutes a month |
| Lambda | 1 million requests a month |
| CloudWatch Logs | 5 GB a month |
| Systems Manager Run Command | No charge |

Why not EKS? An EKS cluster and an AWS load balancer are billed by the hour, so this project runs the same Kubernetes manifests on **k3s**, a lightweight Kubernetes on one EC2 server, with its built-in load balancer.

Set up a **Zero spend budget** in AWS Billing → Budgets, so AWS emails you if anything starts costing money.

## What I Learned

- How code moves from a commit to a live site through a CI/CD pipeline
- Containerizing an app and publishing images to a registry
- Kubernetes deployments, services, probes, scaling and rolling updates
- Deploying without SSH keys using AWS Systems Manager
- Observability: logs (CloudWatch), metrics (Prometheus), dashboards (Grafana), health checks (Lambda)
- Automating AWS with the CLI and Bash, and keeping cloud costs at zero

## Author

**Palak More** · B.Voc Software Development, University of Mumbai
[GitHub](https://github.com/palak7more) · [LinkedIn](https://www.linkedin.com/in/palak-more-419072353)
