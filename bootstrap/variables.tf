variable "aws_region" {
  description = "Region hosting the state bucket/lock table and the EKS stack"
  type        = string
  default     = "us-west-2"
}

variable "github_org" {
  description = "GitHub organization/user that owns the repository"
  type        = string
}

variable "github_repo" {
  description = "GitHub repository name (without the org prefix)"
  type        = string
}

variable "state_bucket_name" {
  description = "Globally unique S3 bucket name for Terraform state"
  type        = string
}

variable "lock_table_name" {
  description = "DynamoDB table name for state locking"
  type        = string
  default     = "terraform-eks-state-lock"
}

variable "deploy_role_name" {
  description = "Name of the IAM role GitHub Actions assumes via OIDC"
  type        = string
  default     = "GitHubActionsTerraformDeploy"
}
