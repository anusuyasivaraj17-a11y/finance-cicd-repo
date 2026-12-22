# Runbook
## First-time setup
1. `cd infra/bootstrap && terraform init && terraform apply -var github_repo=OWNER/REPO`
2. Build and push a first image to the `ecr_repo` output (log in with `aws ecr get-login-password`; use `--platform linux/amd64`).
3. `cd ../ && terraform init && terraform workspace new staging && terraform apply -var image=IMAGE -var alert_email=EMAIL`. Repeat with workspace `prod`. Confirm the SNS emails.
4. GitHub: add repository variables `AWS_ROLE_ARN`, `ECR_REPO`; create environments `staging` and `production`; add a required reviewer to `production`.

Terraform state holds the database password: keep it out of Git and use an encrypted S3 backend for shared use.
If role assumption fails, compare the repository's OIDC `sub` format with the trust policy (newer repositories may include numeric IDs).

## Release
Merge to `main`, check staging, approve production.

## Rollback strategy
ECS rolling update keeps 100% of healthy tasks while new ones start. The circuit breaker reverts if new tasks fail to become healthy; the 5xx alarm reverts on errors during rollout. The pipeline then fails.
Manual: `aws ecs update-service --cluster budget-prod --service web --task-definition budget-prod:PREVIOUS`
Database changes must stay backward compatible, because rollback does not undo them.

## Alerts
Check the CloudWatch alarm, then ECS service events, then `/ecs/budget-prod` logs.

## Teardown
`terraform destroy` in each workspace, then bootstrap. Production leaves a final snapshot.
