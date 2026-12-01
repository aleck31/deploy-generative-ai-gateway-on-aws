# Generative AI Gateway on AWS

English | [中文](README.zh-CN.md) · [Changelog](CHANGELOG.md)

> Forked from [aws-solutions-library-samples/guidance-for-multi-provider-generative-ai-gateway-on-aws](https://github.com/aws-solutions-library-samples/guidance-for-multi-provider-generative-ai-gateway-on-aws), with production fixes and additions.

Deploys [LiteLLM](https://github.com/BerriAI/litellm) on Amazon ECS (Fargate) or Amazon EKS with Terraform. LiteLLM gives every LLM provider one OpenAI-compatible API, and its Admin UI manages users, teams, virtual keys, budgets, rate limits and fallback routing. A middleware container adds a native Amazon Bedrock interface, Bedrock Managed Prompts, chat history and Okta JWT auth.

What this fork adds:

- Bedrock model list in one file (`config/models.yaml`), with runtime and mantle endpoints and cross-region inference
- Two base URLs: `https://<host>` for LiteLLM, `https://<host>/plus` for middleware features
- Slack and Lark (Feishu) alerting
- Several stacks per account and Region via `STACK_NAME`
- ALB ingress restricted to a prefix list, HTTP redirected to HTTPS
- RDS storage autoscaling and spend log retention
- Preflight check before every deploy

![Architecture](./media/Gateway-Architecture-with-CloudFront.png)

## Quick Start

**Prerequisites**: AWS credentials for the target account; `aws` CLI v2, `terraform`, `python3`, `yq`, `jq`, and Docker with `buildx`; Bedrock model access in `BEDROCK_INFERENCE_REGION`. `deploy.sh` checks the tools, credentials and IAM permissions first.

```bash
# 1. Configure
cp .env.template .env
vi .env                          # at least TERRAFORM_S3_BUCKET_NAME (globally unique, created if missing)

# 2. Pick models
vi config/models.yaml

# 3. Deploy (about 20–30 minutes on a fresh account)
./deploy.sh                      # --skip-build reuses the images already in ECR

# 4. After changing models.yaml
./update-litellm-config.sh       # other .env changes need ./deploy.sh

# 5. Remove the stack
./undeploy.sh                    # ECR repositories are kept (shared across stacks)
```

The deploy summary prints the master key, the Admin UI URL (`<url>/ui/`) and the API base URL.

## Configuration

All settings live in `.env`; `.env.template` documents every variable. `config/config.yaml` is regenerated on every deploy, so don't edit it by hand.

| Group | Main variables |
|-------|----------------|
| LiteLLM | `LITELLM_VERSION`, `BEDROCK_INFERENCE_REGION` (empty = deployment Region), `LITELLM_TIMEZONE` |
| Stack | `STACK_NAME` (resource name prefix, default `litellm-stack`), `TERRAFORM_S3_BUCKET_NAME` |
| Platform and compute | `DEPLOYMENT_PLATFORM` (`ECS`/`EKS`), `ECS_VCPUS`, `ECS_MEMORY_GB`, `MIN_CAPACITY`, `MAX_CAPACITY`, `EKS_*_INSTANCE_TYPE` |
| Network | `EXISTING_VPC_ID`, `PUBLIC_LOAD_BALANCER`, `ALB_ALLOWED_PREFIX_LIST_ID`, `ENABLE_WAF` |
| Domain | `USE_CLOUDFRONT`, `USE_ROUTE53`, `HOSTED_ZONE_NAME`, `RECORD_NAME` (subdomain, e.g. `genai`), `CERTIFICATE_ARN` |
| Database | `RDS_INSTANCE_CLASS`, `RDS_ALLOCATED_STORAGE_GB`, `RDS_MAX_ALLOCATED_STORAGE_GB`, `SPEND_LOGS_RETENTION_PERIOD` |
| Alerting | `SLACK_WEBHOOK_URL`, `LARK_WEBHOOK_URL`, `LARK_WEBHOOK_SECRET`, `ALERT_TYPES` |
| Provider keys | `OPENAI_API_KEY`, `ANTHROPIC_API_KEY`, … (`placeholder` = not configured) |

## Network Access

| Scenario | `USE_CLOUDFRONT` | `USE_ROUTE53` | `PUBLIC_LOAD_BALANCER` | URL |
|----------|:---:|:---:|:---:|-----|
| CloudFront (default) | `true` | `false` | `true` | `https://d1234abcdef.cloudfront.net` |
| CloudFront with custom domain | `true` | `true` | `true` | `https://genai.example.com` |
| ALB with custom domain | `false` | `true` | `true` | `https://genai.example.com` |
| Private VPC only | `false` | `true` | `false` | `https://genai.example.internal` |

CloudFront is only created on ECS; on EKS the ALB is reached directly. With a public ALB and no CloudFront, only IPs in `ALB_ALLOWED_PREFIX_LIST_ID` can connect. On ECS, leaving it empty creates an empty prefix list that you fill in after deploying; on EKS, empty means `0.0.0.0/0`. Always call `https://`; HTTP is redirected. Details: [docs/network-access.md](docs/network-access.md).

## API Endpoints

| Base URL | Backend | Use for |
|----------|---------|---------|
| `https://<host>` | LiteLLM | Standard OpenAI-compatible API (most clients) |
| `https://<host>/plus` | Middleware | Chat history (`session_id`), Bedrock Managed Prompts, native Bedrock interface (`/plus/bedrock/model/*`) |

The `/v1` suffix is optional under both. Only the LiteLLM base URL ends streams with `data: [DONE]`.

## Models and LiteLLM Version

Edit `config/models.yaml` and run `./update-litellm-config.sh`, or add models in the Admin UI.

The default LiteLLM version is `v1.110.4`. LiteLLM [supports only the four most recent MINOR lines](https://docs.litellm.ai/blog/version-support) (currently `1.108.x`–`1.111.x`), each for about a month, so move `LITELLM_VERSION` up regularly. Changing it needs a full `./deploy.sh`. Check a tag exists with `docker manifest inspect ghcr.io/berriai/litellm:<tag>`.

## Operations

- **Alerting**: set `SLACK_WEBHOOK_URL` and/or `LARK_WEBHOOK_URL`; filter with `ALERT_TYPES`. See [docs/alerting.md](docs/alerting.md).
- **Database growth**: LiteLLM keeps a row per request forever by default. RDS storage autoscales up to 4× the allocated size; set a spend log retention period in `.env` or the Admin UI. See [docs/database.md](docs/database.md).
- **Multiple stacks**: a different `STACK_NAME` gives an independent stack in the same account and Region. For blue/green upgrades, carry over `EXISTING_LITELLM_MASTER_KEY` and `EXISTING_LITELLM_SALT_KEY`.
- **AWS MAP 2.0**: the gateway doesn't tag usage itself. See [docs/map-tagging.md](docs/map-tagging.md).

**Known issue (EKS)**: `undeploy.sh` hangs deleting the ingress, because the AWS Load Balancer Controller loses EC2 API access when the VPC endpoints are destroyed first. Delete the `k8s-default-litellmi-*` ALB and its target groups, clear the finalizers on the ingress and `targetgroupbinding` objects, delete the `k8s-*` security groups, then re-run `undeploy.sh`.

## More

- [Security](docs/security.md): encryption, WAF behavior, secrets and IAM
- [Cost](docs/cost.md): cost factors and sample monthly estimates
- Regions: any Region where [Amazon Bedrock is available](https://docs.aws.amazon.com/bedrock/latest/userguide/bedrock-regions.html), except AWS China Regions. Check [service quotas](https://docs.aws.amazon.com/general/latest/gr/aws_service_limits.html) for ECS/EKS, VPC, ALB, RDS and ElastiCache.
- Open source libraries: [ATTRIBUTION](ATTRIBUTION.md)

## Notices

Customers are responsible for making their own independent assessment of the information in this Guidance. This Guidance: (a) is for informational purposes only, (b) represents AWS current product offerings and practices, which are subject to change without notice, and (c) does not create any commitments or assurances from AWS and its affiliates, suppliers or licensors. AWS products or services are provided "as is" without warranties, representations, or conditions of any kind, whether express or implied. AWS responsibilities and liabilities to its customers are controlled by AWS agreements, and this Guidance is not part of, nor does it modify, any agreement between AWS and its customers.
