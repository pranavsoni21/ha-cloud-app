# 🏗️ High-Availability Cloud Application with Failover and Load Balancing

[![CI/CD Pipeline](https://github.com/pranavs-projects/ha-cloud-app/actions/workflows/ci-cd.yml/badge.svg)](https://github.com/pranavs-projects/ha-cloud-app/actions)
![AWS](https://img.shields.io/badge/AWS-FF9900?logo=amazonaws&logoColor=white)
![Terraform](https://img.shields.io/badge/Terraform-7B42BC?logo=terraform&logoColor=white)
![Python](https://img.shields.io/badge/Python-3.11-3776AB?logo=python&logoColor=white)
![Docker](https://img.shields.io/badge/Docker-2496ED?logo=docker&logoColor=white)

> **MCA Final Project** — Chandigarh University, 2024–2026  
> **Student:** Pranav Soni | **Enrollment:** O23BCA110185  
> **Mentor:** Vikas Kumar Atray

---

## 📋 Project Overview

This project designs and implements a **production-grade High-Availability (HA) cloud application** on AWS that ensures uninterrupted service through:

- ✅ **Multi-AZ deployment** — eliminates single points of failure at every tier
- ✅ **Elastic Load Balancing** — distributes traffic across healthy instances
- ✅ **Automated failover** — detects failures within 30 seconds, reroutes instantly
- ✅ **Auto Scaling** — dynamically adjusts capacity based on real-time demand
- ✅ **RDS Multi-AZ** — synchronous database replication with automatic promotion
- ✅ **Infrastructure as Code** — 100% Terraform, version-controlled and reproducible
- ✅ **Observability** — CloudWatch + Prometheus + Grafana dashboards

**Achieved RTO: 23 seconds** for EC2 failure | **87 seconds** for RDS failover

---

## 🏛️ Architecture

```
                          Internet
                             │
                    ┌────────▼────────┐
                    │   Route 53 DNS  │
                    └────────┬────────┘
                             │
              ┌──────────────▼──────────────┐
              │   Application Load Balancer  │
              │  (internet-facing, Multi-AZ) │
              └──────┬───────────────┬───────┘
                     │               │  Round-Robin
           ┌─────────▼──┐      ┌─────▼──────────┐
           │ EC2 Instance│      │  EC2 Instance  │
           │  (AZ: 1a)  │      │   (AZ: 1b)     │
           │ FastAPI App │      │  FastAPI App   │
           └─────────┬──┘      └─────┬──────────┘
                     │               │
              ┌──────▼───────────────▼──────┐
              │     RDS MySQL Multi-AZ       │
              │  Primary (1a) + Standby (1b) │
              └─────────────────────────────┘
```

### Network Topology

| Subnet | CIDR | AZ | Purpose |
|--------|------|----|---------|
| Public 1 | 10.0.1.0/24 | ap-south-1a | ALB nodes, NAT Gateway |
| Public 2 | 10.0.2.0/24 | ap-south-1b | ALB nodes, NAT Gateway |
| Private 1 | 10.0.3.0/24 | ap-south-1a | EC2 instances, RDS Primary |
| Private 2 | 10.0.4.0/24 | ap-south-1b | EC2 instances, RDS Standby |

---

## 📁 Repository Structure

```
ha-cloud-app/
├── app/
│   ├── main.py              # FastAPI application
│   ├── requirements.txt     # Python dependencies
│   ├── Dockerfile           # Multi-stage Docker build
│   └── schema.sql           # Database schema
│
├── terraform/
│   ├── main.tf              # Root module — wires all sub-modules
│   ├── variables.tf         # Input variables
│   ├── outputs.tf           # Output values (ALB DNS, etc.)
│   └── modules/
│       ├── vpc/             # VPC, subnets, IGW, NAT Gateways, route tables
│       ├── security/        # Security groups (ALB, EC2, RDS)
│       ├── iam/             # EC2 instance roles and profiles
│       ├── alb/             # Application Load Balancer and target group
│       ├── compute/         # Launch template, ASG, scaling policies
│       ├── database/        # RDS Multi-AZ, Secrets Manager
│       └── monitoring/      # CloudWatch alarms, dashboards, SNS
│
├── scripts/
│   ├── failover-test.sh     # Automated EC2 failover test + RTO measurement
│   └── locustfile.py        # Locust load test scenarios
│
├── .github/
│   └── workflows/
│       └── ci-cd.yml        # GitHub Actions CI/CD pipeline
│
└── README.md
```

---

## 🚀 Getting Started

### Prerequisites

| Tool | Version | Install |
|------|---------|---------|
| AWS CLI | >= 2.x | [docs.aws.amazon.com](https://docs.aws.amazon.com/cli/latest/userguide/install-cliv2.html) |
| Terraform | >= 1.5 | [developer.hashicorp.com](https://developer.hashicorp.com/terraform/install) |
| Docker | >= 24 | [docs.docker.com](https://docs.docker.com/get-docker/) |
| Python | 3.11 | [python.org](https://www.python.org/downloads/) |

### 1. Clone the Repository

```bash
git clone https://github.com/pranavs-projects/ha-cloud-app.git
cd ha-cloud-app
```

### 2. Configure AWS Credentials

```bash
aws configure
# Enter your AWS Access Key ID, Secret Access Key, and region (ap-south-1)
```

### 3. Create Terraform Remote State Backend

```bash
# Create the S3 bucket for state storage
aws s3api create-bucket \
  --bucket ha-project-terraform-state \
  --region ap-south-1 \
  --create-bucket-configuration LocationConstraint=ap-south-1

# Enable versioning (protects state history)
aws s3api put-bucket-versioning \
  --bucket ha-project-terraform-state \
  --versioning-configuration Status=Enabled

# Create DynamoDB table for state locking
aws dynamodb create-table \
  --table-name terraform-state-lock \
  --attribute-definitions AttributeName=LockID,AttributeType=S \
  --key-schema AttributeName=LockID,KeyType=HASH \
  --billing-mode PAY_PER_REQUEST \
  --region ap-south-1
```

### 4. Deploy Infrastructure

```bash
cd terraform

# Initialise Terraform (downloads providers, configures backend)
terraform init

# Preview the deployment plan
terraform plan -var="alarm_email=your-email@example.com"

# Apply — this provisions all AWS resources (~12 minutes)
terraform apply -var="alarm_email=your-email@example.com"
```

> ⚠️ **Cost Note:** This creates billable AWS resources including EC2 instances, NAT Gateways, ALB, and RDS. Run `terraform destroy` when done to avoid charges.

### 5. Get the ALB URL

```bash
terraform output alb_dns_name
# e.g. ha-cloud-app-dev-alb-1234567890.ap-south-1.elb.amazonaws.com
```

Open the URL in your browser — you should see the application response including the `instance_id` that served the request. Refresh several times to observe load balancing distributing across instances.

---

## 🔬 Testing

### Failover Test (EC2 Instance)

```bash
chmod +x scripts/failover-test.sh
./scripts/failover-test.sh \
  <ALB_DNS_NAME> \
  ha-cloud-app-dev-asg \
  ap-south-1
```

**Expected output:**
```
→ Target instance for termination: i-0abc123def456
→ Service is healthy (HTTP 200) ✓
→ Terminating instance at 14:32:01.452...
   T+  1.0s  ✓ 200
   T+  2.0s  ✓ 200
   ...
   T+ 10.0s  ✗ 000
   T+ 11.0s  ✗ 000
   T+ 23.0s  ✓ 200   ← Service restored
   RTO = 23.0s
   ✓ PASS — Within 30-second target
```

### RDS Failover Test

```bash
# Force Multi-AZ failover via AWS CLI
aws rds reboot-db-instance \
  --db-instance-identifier ha-cloud-app-dev-mysql \
  --force-failover

# Monitor DB endpoint availability
watch -n 5 "curl -s http://<ALB_DNS>/db/ping | python3 -m json.tool"
```

### Load Test

```bash
pip install locust
locust -f scripts/locustfile.py --host http://<ALB_DNS_NAME>
# Open http://localhost:8089 → set 500 users, 50 spawn rate → Start
```

---

## 📊 Key Results

| Metric | Target | Achieved |
|--------|--------|----------|
| EC2 Failover RTO | ≤ 30 seconds | **23 seconds** ✅ |
| RDS Failover RTO | ≤ 120 seconds | **87 seconds** ✅ |
| Load Distribution | ~50/50 across AZs | **51/49** ✅ |
| P95 Latency (100 users) | ≤ 200ms | **143ms** ✅ |
| Auto-scale Trigger | At 70% CPU | **Correctly triggered** ✅ |
| IaC Provisioning Time | — | **~11 minutes** |

---

## 🧱 Tech Stack

| Layer | Technology |
|-------|-----------|
| Cloud Platform | Amazon Web Services (AWS) |
| Infrastructure as Code | Terraform 1.6 |
| Compute | EC2 (t3.small) + Auto Scaling Group |
| Load Balancing | AWS Application Load Balancer |
| Database | Amazon RDS MySQL 8.0 (Multi-AZ) |
| Secrets | AWS Secrets Manager |
| Application | Python 3.11, FastAPI |
| Container | Docker (multi-stage build) |
| CI/CD | GitHub Actions |
| Monitoring | CloudWatch + Prometheus + Grafana |
| Load Testing | Locust |

---

## 🧹 Cleanup

To destroy all AWS resources and stop incurring charges:

```bash
cd terraform
terraform destroy
```

---

## 📄 License

This project was developed for academic purposes as part of the MCA programme at Chandigarh University.
