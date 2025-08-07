# IAM Module Outputs

output "cluster_service_role_arn" {
  description = "Amazon Resource Name (ARN) of the EKS cluster IAM role"
  value       = aws_iam_role.cluster_service_role.arn
}

output "cluster_service_role_name" {
  description = "Name of the EKS cluster IAM role"
  value       = aws_iam_role.cluster_service_role.name
}

output "node_group_role_arn" {
  description = "Amazon Resource Name (ARN) of the EKS node group IAM role"
  value       = aws_iam_role.node_group_role.arn
}

output "node_group_role_name" {
  description = "Name of the EKS node group IAM role"
  value       = aws_iam_role.node_group_role.name
}
