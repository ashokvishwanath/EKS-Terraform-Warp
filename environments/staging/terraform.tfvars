# Staging Environment Configuration
# General Configuration
aws_region   = "us-west-2"
project_name = "my-eks-cluster"
environment  = "staging"
owner        = "DevOps Team"

# VPC Configuration
vpc_cidr        = "10.2.0.0/16"
private_subnets = ["10.2.1.0/24", "10.2.2.0/24", "10.2.3.0/24"]
public_subnets  = ["10.2.101.0/24", "10.2.102.0/24", "10.2.103.0/24"]

enable_nat_gateway = true
enable_vpn_gateway = false

# EKS Configuration
cluster_version = "1.28"

cluster_endpoint_private_access      = true
cluster_endpoint_public_access       = true
cluster_endpoint_public_access_cidrs = ["0.0.0.0/0"] # Restrict before real use

# Node Groups Configuration - Medium sizing between dev and prod
node_groups = {
  general = {
    instance_types = ["t3.large"]
    capacity_type  = "ON_DEMAND"
    min_size       = 1
    max_size       = 4
    desired_size   = 2
    disk_size      = 50
    ami_type       = "AL2_x86_64"
    labels = {
      role        = "general"
      environment = "staging"
    }
    taints = []
  }
}

# Add-ons Configuration
enable_cluster_autoscaler           = true
enable_aws_load_balancer_controller = true
enable_ebs_csi_driver               = true
