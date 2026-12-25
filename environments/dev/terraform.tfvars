# Development Environment Configuration

# General Configuration
aws_region   = "us-west-2"
project_name = "my-eks-cluster"
environment  = "dev"
owner        = "DevOps Team"

# VPC Configuration
vpc_cidr        = "10.0.0.0/16"
private_subnets = ["10.0.1.0/24", "10.0.2.0/24", "10.0.3.0/24"]
public_subnets  = ["10.0.101.0/24", "10.0.102.0/24", "10.0.103.0/24"]

enable_nat_gateway = true
enable_vpn_gateway = false

# EKS Configuration
cluster_version = "1.28"

cluster_endpoint_private_access      = true
cluster_endpoint_public_access       = true
cluster_endpoint_public_access_cidrs = ["0.0.0.0/0"] # Restrict this in production

# Node Groups Configuration - Smaller for development
node_groups = {
  general = {
    instance_types = ["t3.medium"]
    capacity_type  = "ON_DEMAND"
    min_size       = 1
    max_size       = 3
    desired_size   = 1
    disk_size      = 20
    ami_type       = "AL2_x86_64"
    labels = {
      role        = "general"
      environment = "dev"
    }
    taints = []
  }
}

# Add-ons Configuration
enable_cluster_autoscaler           = true
enable_aws_load_balancer_controller = true
enable_ebs_csi_driver               = true
