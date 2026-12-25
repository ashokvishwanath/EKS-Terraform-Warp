# Bootstrap configuration: run ONCE from an admin workstation before enabling CI.
#
# Creates the resources Terraform CI needs:
#   1. S3 bucket for Terraform remote state (versioned, encrypted, TLS-only)
#   2. DynamoDB table for state locking
#   3. GitHub Actions OIDC provider
#   4. GitHubActionsTerraformDeploy role assumed by the CI workflows via OIDC
#
# This configuration keeps its OWN state locally (bootstrap state is not in git).
# Store it somewhere safe (e.g. an encrypted volume or your team vault) or import
# these resources into your long-term state layout afterwards.
#
# Usage:
#   cd bootstrap
#   terraform init -backend=false
#   terraform apply \
#     -var='github_org=ashokvishwanath' \
#     -var='github_repo=EKS-Terraform-Warp'
#
# Outputs of this apply are what you set as GitHub repository variables.

terraform {
  required_version = ">= 1.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

data "aws_caller_identity" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id

  github_repo_sub = "repo:${var.github_org}/${var.github_repo}"

  # Restrict which CI jobs can assume the deploy role:
  #  - pull_request          -> terraform plan jobs on PRs (read + refresh state)
  #  - ref:refs/heads/main   -> apply jobs triggered by pushes to main
  #  - environment:terraform-X -> apply/destroy jobs that use the GitHub
  #    environment gate named terraform-dev|staging|prod
  allowed_subs = [
    "${local.github_repo_sub}:pull_request",
    "${local.github_repo_sub}:ref:refs/heads/main",
    "${local.github_repo_sub}:environment:terraform-dev",
    "${local.github_repo_sub}:environment:terraform-staging",
    "${local.github_repo_sub}:environment:terraform-prod",
  ]
}

# ---------------------------------------------------------------------------
# Remote state: S3 bucket + DynamoDB lock table
# ---------------------------------------------------------------------------

resource "aws_s3_bucket" "terraform_state" {
  bucket = var.state_bucket_name

  # State contains secrets; never delete it accidentally with the stack.
  lifecycle {
    prevent_destroy = true
  }

  tags = {
    Name        = var.state_bucket_name
    ManagedBy   = "Terraform"
    Environment = "bootstrap"
  }
}

resource "aws_s3_bucket_public_access_block" "terraform_state" {
  bucket                  = aws_s3_bucket.terraform_state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_versioning" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# Deny plaintext transport and unencrypted object puts on the state bucket.
resource "aws_s3_bucket_policy" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "DenyInsecureTransport"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource = [
          aws_s3_bucket.terraform_state.arn,
          "${aws_s3_bucket.terraform_state.arn}/*",
        ]
        Condition = {
          Bool = {
            "aws:SecureTransport" = "false"
          }
        }
      },
      {
        Sid       = "DenyUnEncryptedObjectUploads"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:PutObject"
        Resource  = "${aws_s3_bucket.terraform_state.arn}/*"
        Condition = {
          StringNotEquals = {
            "s3:x-amz-server-side-encryption" = "AES256"
          }
        }
      },
    ]
  })
}

resource "aws_dynamodb_table" "terraform_lock" {
  name         = var.lock_table_name
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "LockID"

  attribute {
    name = "LockID"
    type = "S"
  }

  tags = {
    Name        = var.lock_table_name
    ManagedBy   = "Terraform"
    Environment = "bootstrap"
  }
}

# ---------------------------------------------------------------------------
# GitHub Actions OIDC federation
# ---------------------------------------------------------------------------

resource "aws_iam_openid_connect_provider" "github" {
  url             = "https://token.actions.githubusercontent.com"
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = [] # AWS validates GitHub's certs via trusted CAs

  tags = {
    Name      = "github-actions-oidc"
    ManagedBy = "Terraform"
  }
}

resource "aws_iam_role" "terraform_deploy" {
  name        = var.deploy_role_name
  description = "Assumed by GitHub Actions workflows of ${var.github_org}/${var.github_repo} to run Terraform against the EKS stack"

  # Confused-deputy protection: only this repository's CI, only the job
  # subjects listed above, and only for the AWS STS audience.
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = aws_iam_openid_connect_provider.github.arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
            "token.actions.githubusercontent.com:sub" = local.allowed_subs
          }
        }
      },
    ]
  })

  tags = {
    Name      = var.deploy_role_name
    ManagedBy = "Terraform"
  }
}

# ---------------------------------------------------------------------------
# Deploy role permissions.
#
# WARNING - NOT VALIDATED: this policy was authored by hand and was NOT run
# through IAM Access Analyzer `validate-policy`, and it was not generated with
# iam-policy-autopilot from a Terraform plan JSON. It is a broad starting
# baseline for a role that provisions VPC/EC2/EKS/IAM/KMS/CloudWatch resources
# whose ARNs do not exist until apply time. Review it before attaching, and
# tighten it afterwards by generating an exact least-privilege policy from your
# plan JSON (see docs/ci-cd.md, "Tightening the deploy role").
# ---------------------------------------------------------------------------

resource "aws_iam_role_policy" "terraform_deploy" {
  name = "TerraformEKSProvision"
  role = aws_iam_role.terraform_deploy.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      # --- Terraform state (scoped to this bucket/table only) ---
      {
        Sid      = "StateBucketList"
        Effect   = "Allow"
        Action   = ["s3:ListBucket", "s3:GetBucketVersioning"]
        Resource = [aws_s3_bucket.terraform_state.arn]
      },
      {
        Sid    = "StateObjects"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject",
          "s3:GetObjectVersion",
        ]
        Resource = ["${aws_s3_bucket.terraform_state.arn}/*"]
      },
      {
        Sid    = "StateLockTable"
        Effect = "Allow"
        Action = [
          "dynamodb:GetItem",
          "dynamodb:PutItem",
          "dynamodb:DeleteItem",
          "dynamodb:DescribeTable",
        ]
        Resource = [aws_dynamodb_table.terraform_lock.arn]
      },

      # --- Terraform provider identity data sources ---
      {
        Sid      = "IdentityLookups"
        Effect   = "Allow"
        Action   = ["sts:GetCallerIdentity"]
        Resource = "*"
      },

      # --- VPC / EC2 networking, security groups, endpoints, nodegroup EC2 ---
      # ARNs of these resources are not known before apply, so "*" is used;
      # the action list is enumerated (no ec2:*).
      {
        Sid    = "VpcAndEc2Provisioning"
        Effect = "Allow"
        Action = [
          "ec2:AllocateAddress",
          "ec2:AssociateAddress",
          "ec2:AssociateRouteTable",
          "ec2:AttachInternetGateway",
          "ec2:AuthorizeSecurityGroupEgress",
          "ec2:AuthorizeSecurityGroupIngress",
          "ec2:CreateInternetGateway",
          "ec2:CreateLaunchTemplate",
          "ec2:CreateLaunchTemplateVersion",
          "ec2:CreateNatGateway",
          "ec2:CreateNetworkInterface",
          "ec2:CreateRoute",
          "ec2:CreateRouteTable",
          "ec2:CreateSecurityGroup",
          "ec2:CreateSubnet",
          "ec2:CreateTags",
          "ec2:CreateVpc",
          "ec2:CreateVpcEndpoint",
          "ec2:DeleteInternetGateway",
          "ec2:DeleteLaunchTemplate",
          "ec2:DeleteNatGateway",
          "ec2:DeleteNetworkInterface",
          "ec2:DeleteRoute",
          "ec2:DeleteRouteTable",
          "ec2:DeleteSecurityGroup",
          "ec2:DeleteSubnet",
          "ec2:DeleteTags",
          "ec2:DeleteVpc",
          "ec2:DeleteVpcEndpoints",
          "ec2:Describe*",
          "ec2:DetachInternetGateway",
          "ec2:DetachNetworkInterface",
          "ec2:DisassociateAddress",
          "ec2:DisassociateRouteTable",
          "ec2:Get*",
          "ec2:ModifyLaunchTemplate",
          "ec2:ModifyNetworkInterfaceAttribute",
          "ec2:ModifySubnetAttribute",
          "ec2:ModifyVpcAttribute",
          "ec2:ModifyVpcEndpoint",
          "ec2:ReleaseAddress",
          "ec2:ReplaceRoute",
          "ec2:RevokeSecurityGroupEgress",
          "ec2:RevokeSecurityGroupIngress",
          "ec2:RunInstances",
          "ec2:UnassignPrivateIpAddresses",
        ]
        Resource = "*"
      },

      # --- EKS control plane, node groups, add-ons ---
      {
        Sid      = "EksFullLifecycle"
        Effect   = "Allow"
        Action   = ["eks:*"]
        Resource = "*"
      },

      # --- Managed node group scaling ---
      {
        Sid    = "AutoscalingForNodeGroups"
        Effect = "Allow"
        Action = [
          "autoscaling:CreateAutoScalingGroup",
          "autoscaling:CreateOrUpdateTags",
          "autoscaling:DeleteAutoScalingGroup",
          "autoscaling:DeleteTags",
          "autoscaling:Describe*",
          "autoscaling:UpdateAutoScalingGroup",
          "autoscaling:SetDesiredCapacity",
          "autoscaling:SetInstanceProtection",
          "autoscaling:TerminateInstanceInAutoScalingGroup",
          "autoscaling:SuspendProcesses",
          "autoscaling:ResumeProcesses",
        ]
        Resource = "*"
      },

      # --- Cluster control-plane log group ---
      {
        Sid      = "LogsList"
        Effect   = "Allow"
        Action   = ["logs:DescribeLogGroups", "logs:ListTagsForResource"]
        Resource = "*"
      },
      {
        Sid    = "LogGroupLifecycle"
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:DeleteLogGroup",
          "logs:TagResource",
          "logs:UntagResource",
        ]
        # Scoped to the log group names this stack creates (/aws/eks/<project>-<env>/cluster)
        Resource = ["arn:aws:logs:${var.aws_region}:${local.account_id}:log-group:/aws/eks/*"]
      },

      # --- KMS key for EKS secret encryption ---
      {
        Sid      = "KmsList"
        Effect   = "Allow"
        Action   = ["kms:ListAliases", "kms:ListKeys"]
        Resource = "*"
      },
      {
        Sid    = "KmsKeyLifecycle"
        Effect = "Allow"
        Action = [
          "kms:CancelKeyDeletion",
          "kms:CreateAlias",
          "kms:CreateGrant",
          "kms:CreateKey",
          "kms:DeleteAlias",
          "kms:DescribeKey",
          "kms:DisableKey",
          "kms:EnableKey",
          "kms:EnableKeyRotation",
          "kms:GetKeyPolicy",
          "kms:GetKeyRotationStatus",
          "kms:ListGrants",
          "kms:ListResourceTags",
          "kms:PutKeyPolicy",
          "kms:RevokeGrant",
          "kms:ScheduleKeyDeletion",
          "kms:TagResource",
          "kms:UntagResource",
          "kms:UpdateAlias",
        ]
        # Only keys in this account/region; tags on the key further identify the stack.
        Resource = ["arn:aws:kms:${var.aws_region}:${local.account_id}:key/*"]
      },

      # --- IAM roles / policies created by modules/iam ---
      # Enumerated actions (deliberately NOT iam:*). Resource "*" is required for
      # role/policy creation and listing; PassRole is scoped separately below.
      {
        Sid    = "IamRoleAndPolicyLifecycle"
        Effect = "Allow"
        Action = [
          "iam:AttachRolePolicy",
          "iam:CreateOpenIDConnectProvider",
          "iam:CreatePolicy",
          "iam:CreatePolicyVersion",
          "iam:CreateRole",
          "iam:DeleteOpenIDConnectProvider",
          "iam:DeletePolicy",
          "iam:DeletePolicyVersion",
          "iam:DeleteRole",
          "iam:DeleteRolePolicy",
          "iam:DetachRolePolicy",
          "iam:GetOpenIDConnectProvider",
          "iam:GetPolicy",
          "iam:GetPolicyVersion",
          "iam:GetRole",
          "iam:GetRolePolicy",
          "iam:ListAttachedRolePolicies",
          "iam:ListOpenIDConnectProviders",
          "iam:ListPolicies",
          "iam:ListPolicyVersions",
          "iam:ListRolePolicies",
          "iam:ListRoles",
          "iam:ListRoleTags",
          "iam:PutRolePolicy",
          "iam:TagRole",
          "iam:UntagRole",
          "iam:UpdateRole",
          "iam:UpdateRoleDescription",
        ]
        Resource = "*"
      },
      {
        Sid    = "PassClusterRolesOnly"
        Effect = "Allow"
        Action = "iam:PassRole"
        # Only the roles modules/iam and modules/eks create for this stack.
        Resource = ["arn:aws:iam::${local.account_id}:role/*-cluster-service-role", "arn:aws:iam::${local.account_id}:role/*-node-group-role", "arn:aws:iam::${local.account_id}:role/*-ebs-csi-driver"]
        Condition = {
          StringEquals = {
            "iam:PassedToService" = ["eks.amazonaws.com", "ec2.amazonaws.com"]
          }
        }
      },
      {
        Sid      = "ServiceLinkedRolesForEks"
        Effect   = "Allow"
        Action   = ["iam:CreateServiceLinkedRole", "iam:DeleteServiceLinkedRole"]
        Resource = "arn:aws:iam::${local.account_id}:role/aws-service-role/*"
      },
    ]
  })
}
