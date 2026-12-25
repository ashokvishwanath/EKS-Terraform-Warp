# EKS Cluster Terraform Infrastructure

This repository contains Terraform configurations to deploy a production-ready Amazon EKS (Elastic Kubernetes Service) cluster following AWS best practices.

## Features

- **VPC with Public/Private Subnets**: Multi-AZ VPC setup with NAT Gateways for secure node placement
- **EKS Cluster**: Managed Kubernetes cluster with configurable versions
- **Managed Node Groups**: Auto Scaling Groups with support for both On-Demand and Spot instances
- **Security**: Proper IAM roles, security groups, and network policies
- **Addons**: EBS CSI Driver, CoreDNS, kube-proxy automatically configured
- **Logging**: CloudWatch integration for cluster logs
- **Encryption**: KMS encryption for cluster secrets
- **OIDC Provider**: For service account authentication
- **Modular Design**: Reusable modules for different components

## Architecture

```
┌─── VPC (10.0.0.0/16) ───┐
│                         │
│  ┌─── Public Subnets ───┤
│  │  - Internet Gateway  │
│  │  - NAT Gateways     │
│  └─────────────────────│
│                         │
│  ┌─── Private Subnets ──┤
│  │  - EKS Cluster      │
│  │  - Worker Nodes     │
│  │  - VPC Endpoints    │
│  └─────────────────────│
└─────────────────────────┘
```

## Prerequisites

1. **AWS CLI**: Configured with appropriate credentials
2. **Terraform**: Version >= 1.0
3. **kubectl**: For interacting with the cluster
4. **Proper IAM Permissions**: See [Required Permissions](#required-permissions)

## Quick Start

### 1. Clone and Configure

```bash
git clone <your-repo-url>
cd terraform-eks-cluster

# Copy and customize variables
cp terraform.tfvars.example terraform.tfvars
```

### 2. Customize Variables

Edit `terraform.tfvars` to match your requirements:

```hcl
aws_region   = "us-west-2"
project_name = "my-company-eks"
environment  = "dev"

# Restrict public access in production
cluster_endpoint_public_access_cidrs = ["YOUR_IP/32"]
```

### 3. Deploy Infrastructure

```bash
# Initialize Terraform
terraform init

# Plan the deployment
terraform plan

# Apply the configuration
terraform apply
```

### 4. Configure kubectl

```bash
# Get cluster credentials
aws eks update-kubeconfig --region us-west-2 --name my-company-eks-dev

# Verify connection
kubectl get nodes
```

## Configuration

### VPC Configuration

The VPC module creates:
- 3 public subnets (for load balancers)
- 3 private subnets (for EKS nodes)
- Internet Gateway
- NAT Gateways (one per AZ)
- VPC Endpoints for S3 and EC2

### Node Groups

Configure different node groups for various workload requirements:

```hcl
node_groups = {
  general = {
    instance_types = ["m5.large"]
    capacity_type  = "ON_DEMAND"
    min_size      = 1
    max_size      = 5
    desired_size  = 2
    disk_size     = 50
    ami_type      = "AL2_x86_64"
    labels = { role = "general" }
    taints = []
  }
  
  spot = {
    instance_types = ["m5.large", "m5.xlarge", "m4.large"]
    capacity_type  = "SPOT"
    min_size      = 0
    max_size      = 10
    desired_size  = 2
    disk_size     = 50
    ami_type      = "AL2_x86_64"
    labels = { role = "spot" }
    taints = [{
      key    = "spot-instance"
      value  = "true"
      effect = "NO_SCHEDULE"
    }]
  }
}
```

### Security Considerations

1. **Network Security**: Nodes are deployed in private subnets
2. **API Access**: Configure `cluster_endpoint_public_access_cidrs` to restrict access
3. **Encryption**: Secrets are encrypted with KMS
4. **IAM**: Least privilege principle applied to all roles
5. **Security Groups**: Minimal required access between components

## Module Structure

```
modules/
├── vpc/                 # VPC, subnets, gateways
├── security-groups/     # Security group rules
├── iam/                # IAM roles and policies
└── eks/                # EKS cluster and node groups
```

## CI/CD

Deploy, modify, and destroy are automated with GitHub Actions (plans on PRs,
dev auto-apply on merge, gated staging/prod applies and destroys) using OIDC
federation — no stored AWS keys. See [docs/ci-cd.md](docs/ci-cd.md) for setup,
including the one-time `bootstrap/` step that creates the state bucket, lock
table, and deploy role.

## Environment-Specific Deployments

For different environments (dev, staging, prod):

```bash
# Development
terraform workspace new dev
terraform apply -var-file="environments/dev.tfvars"

# Production  
terraform workspace new prod
terraform apply -var-file="environments/prod.tfvars"
```

## Remote State (Recommended)

Configure S3 backend for team collaboration:

```hcl
terraform {
  backend "s3" {
    bucket         = "your-terraform-state-bucket"
    key            = "eks-cluster/terraform.tfstate"
    region         = "us-west-2"
    dynamodb_table = "terraform-state-lock"
    encrypt        = true
  }
}
```

## Required Permissions

The executing user/role needs the following AWS permissions:
- EC2 (VPC, Subnets, Security Groups, etc.)
- EKS (Cluster, Node Groups)
- IAM (Roles, Policies, OIDC Provider)
- KMS (Key creation and management)
- CloudWatch (Log Groups)

## Post-Deployment

### Install Additional Add-ons

```bash
# AWS Load Balancer Controller
kubectl apply -k "github.com/aws/eks-charts/stable/aws-load-balancer-controller//crds?ref=master"

# Cluster Autoscaler
kubectl apply -f https://raw.githubusercontent.com/kubernetes/autoscaler/master/cluster-autoscaler/cloudprovider/aws/examples/cluster-autoscaler-autodiscover.yaml
```

### Monitoring and Observability

Consider adding:
- Prometheus and Grafana
- AWS CloudWatch Container Insights
- Fluentd or Fluent Bit for log aggregation

## Upgrading

### Kubernetes Version

1. Update `cluster_version` variable
2. Plan and apply changes
3. Update node groups (done automatically)

### Node Group Rolling Updates

Node groups are configured for rolling updates. The cluster autoscaler will handle scaling during updates.

## Troubleshooting

### Common Issues

1. **Node groups not ready**: Check IAM roles and subnet tags
2. **Pods can't pull images**: Verify NAT Gateway and internet connectivity
3. **Access denied**: Ensure proper IAM permissions and security groups

### Useful Commands

```bash
# Check cluster status
kubectl get nodes
kubectl get pods --all-namespaces

# Describe cluster
aws eks describe-cluster --name my-company-eks-dev

# Check node group status
aws eks describe-nodegroup --cluster-name my-company-eks-dev --nodegroup-name general
```

## Cost Optimization

1. **Use Spot Instances**: For non-critical workloads
2. **Right-size Instances**: Monitor and adjust based on actual usage
3. **Cluster Autoscaler**: Automatically scales nodes based on demand
4. **VPC Endpoints**: Reduce NAT Gateway costs for AWS API calls

## Security Best Practices

1. **Network Segmentation**: Use private subnets for nodes
2. **RBAC**: Implement proper Kubernetes RBAC
3. **Pod Security**: Use Pod Security Standards
4. **Image Scanning**: Scan container images for vulnerabilities
5. **Secrets Management**: Use AWS Secrets Manager or External Secrets Operator

## Contributing

1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Test thoroughly
5. Submit a pull request

## License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.

## Support

For issues and questions:
1. Check the troubleshooting section
2. Review AWS EKS documentation
3. Open an issue in this repository

## Changelog

See [CHANGELOG.md](CHANGELOG.md) for version history and updates.
