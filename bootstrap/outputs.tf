output "state_bucket_name" {
  description = "Set as GitHub repo variable TF_STATE_BUCKET"
  value       = aws_s3_bucket.terraform_state.id
}

output "lock_table_name" {
  description = "Set as GitHub repo variable TF_STATE_TABLE"
  value       = aws_dynamodb_table.terraform_lock.name
}

output "deploy_role_arn" {
  description = "Set as GitHub repo variable TF_DEPLOY_ROLE_ARN"
  value       = aws_iam_role.terraform_deploy.arn
}

output "github_oidc_provider_arn" {
  value = aws_iam_openid_connect_provider.github.arn
}
