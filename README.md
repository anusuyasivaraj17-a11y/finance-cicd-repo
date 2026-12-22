# Finance Budget Tracker: CI/CD and Cloud Deployment

```mermaid
flowchart LR
  Dev-->GitHub-->Actions[GitHub Actions]-->ECR
  Actions-->Staging[ECS staging]-->Approval-->Prod[ECS production]
  User-->ALB-->Prod-->RDS[(RDS PostgreSQL)]
  Secrets[Secrets Manager]-->Prod
  Prod-->CW[CloudWatch]-->SNS[Email alerts]
```

Run locally: `echo DB_PASSWORD=choose-one > .env && docker compose up --build`, then open http://localhost:8000
Deployment steps and incident handling: [runbook](docs/RUNBOOK.md)
Monthly cost estimate: [cost](docs/COST.md)
