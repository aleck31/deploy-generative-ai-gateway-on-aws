# Cost

Total cost has two parts: LLM provider charges (per token, from Bedrock, SageMaker AI or third-party providers) and the AWS infrastructure that runs the gateway. Infrastructure cost depends mainly on task or node count and size, autoscaling settings, traffic (payload size, RPM, TPM, concurrency), RDS and Redis sizing, log volume and NAT data transfer.

Sample monthly estimates in `us-east-1` with upstream default parameters. They are indicative only; size your own with the [AWS Pricing Calculator](https://calculator.aws/) and set an [AWS Budget](https://docs.aws.amazon.com/cost-management/latest/userguide/budgets-create.html).

**ECS**

| AWS service | Dimensions | Cost, month [USD] |
|-------------|------------|------------------:|
| Amazon ECS | Linux, ARM, 24 hours, 2 tasks, 4 GB memory, 20 GB ephemeral storage | 115.33 |
| Amazon VPC | 1 VPC, 4 subnets, 1 NAT gateway, 1 public IPv4, 100 GB outbound | 50.00 |
| Amazon ECR | 5 GB image storage | 0.50 |
| Application Load Balancer | 1 ALB, 1 TB | 24.62 |
| Amazon S3 | 100 GB | 7.37 |
| Amazon RDS | 2 db.t3.micro, multi-AZ | 98.26 |
| Amazon ElastiCache (Redis OSS) | 2 cache.t3.micro | 24.82 |
| Amazon Route 53 | 1 hosted zone, 1M queries | 26.60 |
| Amazon CloudWatch | 25 metrics | 12.60 |
| AWS Secrets Manager | 5 secrets, 1M API calls | 7.00 |
| AWS KMS | 1 key, 1M requests | 4.00 |
| AWS WAF | 1 web ACL, 2 rules | 7.00 |
| AWS Certificate Manager | 1 certificate | free |
| **Total** | | **378.10** |

[ECS estimate in AWS Pricing Calculator](https://calculator.aws/#/estimate?id=8bce7fe949694f4ddbb08c9974ddcda9d13b1398)

**EKS**

| AWS service | Dimensions | Cost, month [USD] |
|-------------|------------|------------------:|
| Amazon EKS | 1 control plane | 73.00 |
| Amazon EC2 | 2 × t4g.medium nodes | 49.06 |
| Amazon VPC | 1 VPC, 4 subnets, 1 NAT gateway, 1 public IPv4, 100 GB outbound | 50.00 |
| Amazon ECR | 5 GB image storage | 0.50 |
| Application Load Balancer | 1 ALB, 1 TB | 24.62 |
| Amazon S3 | 100 GB | 7.37 |
| Amazon RDS | 2 db.t3.micro, multi-AZ | 98.26 |
| Amazon ElastiCache (Redis OSS) | 2 cache.t3.micro | 24.82 |
| Amazon Route 53 | 1 hosted zone, 1M queries | 26.60 |
| Amazon CloudWatch | 25 metrics | 12.60 |
| AWS Secrets Manager | 5 secrets, 1M API calls | 7.00 |
| AWS KMS | 1 key, 1M requests | 4.00 |
| AWS WAF | 1 web ACL, 2 rules | 7.00 |
| AWS Certificate Manager | 1 certificate | free |
| **Total** | | **384.83** |

[EKS estimate in AWS Pricing Calculator](https://calculator.aws/#/estimate?id=2e331688341278d6e3e1a8b38c8ba76756e71f08)

The defaults in `.env.template` (`db.t4g.medium`, `cache.t4g.small`, 2 vCPU / 6 GB ECS tasks) are larger than these samples.
