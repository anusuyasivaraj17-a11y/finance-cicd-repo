# Estimated monthly cost (ap-south-1, on-demand, 730 hours)

Rough planning figures from typical list prices, not a quote. Confirm them in the AWS Pricing Calculator before submitting.

| Item (USD) | Staging | Production |
|---|---|---|
| Fargate, 0.25 vCPU / 0.5 GB (1 and 2 tasks) | 10 | 20 |
| Application Load Balancer, light traffic | 19 | 19 |
| RDS db.t4g.micro + 20 GB, single-AZ | 15 | 15 |
| Public IPv4 (load balancer 2, plus 1 per task) | 11 | 15 |
| Secrets, logs, metrics, alarms | 4 | 4 |
| **Total** | **~59** | **~73** |

Both environments: about **USD 130 a month**, before tax and data transfer. ECR storage is extra but small.
Destroy the environments when the demo is finished. A Multi-AZ database would add resilience and cost.
