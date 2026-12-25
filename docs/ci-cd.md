# CI/CD with GitHub Actions

Terraform deploy, modify, and destroy all run through GitHub Actions. Nobody
needs AWS credentials on a laptop, and AWS access is federated through GitHub
OIDC, so there are no long-lived access keys in repo secrets.

## Pipeline shape

| Workflow | File | Trigger | What it does |
|---|---|---|---|
| `terraform-plan` | `.github/workflows/terraform-plan.yml` | PRs to `main` (tf/env/module/workflow changes), manual | `fmt -check`, `validate`, then a plan for every environment, summary on the run page |
| `terraform-apply` | `.github/workflows/terraform-apply.yml` | Push to `main` (applies `dev`), or manual dispatch with `environment` input | Applies the chosen environment behind an approval gate |
| `terraform-destroy` | `.github/workflows/terraform-destroy.yml` | Manual dispatch only | Destroys one environment after a typed confirmation |

Flow for a change:

1. Open a PR. The `terraform-plan` workflow validates and comments plans for
   dev/staging/prod in the run summary.
2. Merge to `main`. The `terraform-apply` workflow applies the `dev`
   environment automatically.
3. For staging/prod, run the `terraform-apply` workflow from the Actions tab
   and pick the environment. Those runs sit in GitHub environments
   (`terraform-staging`, `terraform-prod`) — add required reviewers there so a
   human approves before they execute.
4. Teardown: run `terraform-destroy`, choose the environment, and type
   `destroy-<environment>` in the confirmation field.

## One-time bootstrap

Run from a machine with AWS admin credentials (this is the only manual AWS step):

```bash
cd bootstrap
terraform init -backend=false
terraform apply \
  -var='github_org=ashokvishwanath' \
  -var='github_repo=EKS-Terraform-Warp' \
  -var='state_bucket_name=<globally-unique-bucket-name>'
```

This creates:

- S3 state bucket (versioned, AES-256, public access blocked, TLS-only bucket policy)
- DynamoDB lock table `terraform-eks-state-lock`
- GitHub OIDC provider `token.actions.githubusercontent.com`
- IAM role `GitHubActionsTerraformDeploy`, assumable only by this repository's
  workflow subjects (`pull_request`, `ref:refs/heads/main`, and the
  `environment:terraform-dev|staging|prod` gates), audience pinned to
  `sts.amazonaws.com`

Then set repository variables (Settings → Secrets and variables → Actions →
Variables), using the bootstrap outputs:

| Variable | Value |
|---|---|
| `TF_STATE_BUCKET` | `state_bucket_name` output |
| `TF_STATE_TABLE` | `lock_table_name` output |
| `TF_DEPLOY_ROLE_ARN` | `deploy_role_arn` output |
| `AWS_REGION` | e.g. `us-west-2` |

Also create the GitHub environments `terraform-dev`, `terraform-staging`,
`terraform-prod`, and add required reviewers to the staging/prod ones.

State layout: one state file per environment at
`s3://<bucket>/eks-cluster/<env>/terraform.tfstate`, so environments never share
state or lock contention. Applies and destroys share concurrency groups per
environment, so two runs for the same environment cannot race.

## Local runs (optional)

```bash
cp backend.hcl.example backend.hcl   # fill in bucket + environment key
terraform init -reconfigure -backend-config=backend.hcl
terraform plan -var-file=environments/dev/terraform.tfvars
```

## Security notes and hardening TODOs

- The deploy role's permissions policy is a hand-authored baseline covering
  VPC/EC2/EKS/autoscaling/logs/KMS/IAM actions this stack needs. It was **not**
  validated with IAM Access Analyzer `validate-policy` and was **not** generated
  from a Terraform plan JSON. Treat it as review-required until tightened:

  ```bash
  # Exact least-privilege policy from your real plan
  umask 077
  terraform plan -out=plan.tfplan -var-file=environments/dev/terraform.tfvars
  terraform show -json plan.tfplan > plan.json
  uvx iam-policy-autopilot@latest generate-policies "$PWD/plan.json" \
    --region us-west-2 --account <ACCOUNT_ID> --pretty
  rm -f plan.tfplan plan.json

  # Validate whichever policy you end up attaching
  aws accessanalyzer validate-policy \
    --policy-file policy.json --policy-type IDENTITY
  ```

  The plan/JSON files can embed secret values — keep them off disk and out of
  git (both are gitignored here).
- Broad statements to revisit: `eks:*` and the enumerated EC2/autoscaling/IAM
  actions use `Resource: "*"` because target ARNs do not exist before apply.
  `iam:PassRole` is scoped to the stack's cluster/node/EBS-CSI roles with
  `iam:PassedToService` limited to EKS and EC2; verify those role-name patterns
  still match after any rename in `modules/iam` or `modules/eks`.
- Enable CloudTrail on the account and alert on the deploy role's IAM mutations
  (`CreatePolicyVersion`, `AttachRolePolicy`, `PutRolePolicy`, role deletions).
- Any variable that becomes secret-sensitive should move to AWS Secrets Manager
  or SSM Parameter Store, read at apply time — never committed tfvars.
- The cluster's public API endpoint CIDRs in `environments/*/terraform.tfvars`
  still include `0.0.0.0/0` for dev/staging; narrow them before real use.

## Cleanup detail

`modules/eks/terraform.tfstate` and `.terraform.tfstate.lock.info` sit locally in
this repo copy (gitignored, never committed). They are leftovers from an earlier
manual apply — delete them locally once CI state is confirmed working, and check
whether any resources recorded there still exist in AWS so you decommission them
deliberately rather than orphaning them.
