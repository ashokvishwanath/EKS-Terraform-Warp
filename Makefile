# Makefile for EKS Terraform Infrastructure

.PHONY: help init plan apply destroy validate fmt lint

# Default target
help: ## Show this help message
	@echo "Available targets:"
	@awk 'BEGIN {FS = ":.*?## "} /^[a-zA-Z_-]+:.*?## / {printf "  \033[36m%-15s\033[0m %s\n", $$1, $$2}' $(MAKEFILE_LIST)

init: ## Initialize Terraform
	terraform init

validate: ## Validate Terraform configuration
	terraform validate

fmt: ## Format Terraform files
	terraform fmt -recursive

plan: ## Plan Terraform changes
	terraform plan

plan-dev: ## Plan changes for development environment
	terraform plan -var-file="environments/dev/terraform.tfvars"

plan-prod: ## Plan changes for production environment
	terraform plan -var-file="environments/prod/terraform.tfvars"

apply: ## Apply Terraform changes
	terraform apply

apply-dev: ## Apply changes for development environment
	terraform apply -var-file="environments/dev/terraform.tfvars"

apply-prod: ## Apply changes for production environment
	terraform apply -var-file="environments/prod/terraform.tfvars"

destroy: ## Destroy Terraform infrastructure
	terraform destroy

destroy-dev: ## Destroy development infrastructure
	terraform destroy -var-file="environments/dev/terraform.tfvars"

destroy-prod: ## Destroy production infrastructure
	terraform destroy -var-file="environments/prod/terraform.tfvars"

output: ## Show Terraform outputs
	terraform output

console: ## Open Terraform console
	terraform console

graph: ## Generate dependency graph
	terraform graph | dot -Tsvg > graph.svg

clean: ## Clean Terraform files
	rm -rf .terraform .terraform.lock.hcl terraform.tfstate terraform.tfstate.backup

# Kubernetes helpers
kubeconfig-dev: ## Update kubeconfig for dev cluster
	aws eks update-kubeconfig --region $$(terraform output -raw region) --name $$(terraform output -raw cluster_name) --context dev

kubeconfig-prod: ## Update kubeconfig for prod cluster
	aws eks update-kubeconfig --region $$(terraform output -raw region) --name $$(terraform output -raw cluster_name) --context prod

get-nodes: ## Get cluster nodes
	kubectl get nodes

get-pods: ## Get all pods
	kubectl get pods --all-namespaces

# Linting and validation
tflint: ## Run tflint
	tflint

tfsec: ## Run tfsec security scanner
	tfsec .

checkov: ## Run Checkov security scanner
	checkov -d .

# Documentation
docs: ## Generate documentation
	terraform-docs markdown table --output-file README.md .
