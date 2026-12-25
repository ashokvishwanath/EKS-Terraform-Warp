# Production Environment Configuration

# General Configuration
aws_region   = "us-west-2"
project_name = "my-eks-cluster"
environment  = "prod"
owner        = "DevOps Team"

# VPC Configuration
vpc_cidr        = "10.1.0.0/16"
private_subnets = ["10.1.1.0/24", "10.1.2.0/24", "10.1.3.0/24"]
public_subnets  = ["10.1.101.0/24", "10.1.102.0/24", "10.1.103.0/24"]

enable_nat_gateway = true
enable_vpn_gateway = false

# EKS Configuration
cluster_version = "1.28"

cluster_endpoint_private_access      = true
cluster_endpoint_public_access       = true
cluster_endpoint_public_access_cidrs = ["203.0.113.0/24"] # Replace with your office IP ranges

# Node Groups Configuration - Production sizing
node_groups = {
  system = {
    instance_types = ["m5.large"]
    capacity_type  = "ON_DEMAND"
    min_size       = 2
    max_size       = 6
    desired_size   = 2
    disk_size      = 100
    ami_type       = "AL2_x86_64"
    labels = {
      role        = "system"
      environment = "prod"
    }
    taints = [
      {
        key    = "CriticalAddonsOnly"
        value  = "true"
        effect = "NO_SCHEDULE"
      }
    ]
  }

  application = {
    instance_types = ["m5.xlarge"]
    capacity_type  = "ON_DEMAND"
    min_size       = 3
    max_size       = 20
    desired_size   = 5
    disk_size      = 100
    ami_type       = "AL2_x86_64"
    labels = {
      role        = "application"
      environment = "prod"
    }
    taints = []
  }

  spot = {
    instance_types = ["m5.large", "m5.xlarge", "m4.large", "m4.xlarge"]
    capacity_type  = "SPOT"
    min_size       = 0
    max_size       = 50
    desired_size   = 5
    disk_size      = 100
    ami_type       = "AL2_x86_64"
    labels = {
      role        = "spot"
      environment = "prod"
    }
    taints = [
      {
        key    = "spot-instance"
        value  = "true"
        effect = "NO_SCHEDULE"
      }
    ]
  }
}

# Add-ons Configuration
enable_cluster_autoscaler           = true
enable_aws_load_balancer_controller = true
enable_ebs_csi_driver               = true
