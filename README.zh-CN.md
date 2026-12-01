# Generative AI Gateway on AWS

[English](README.md) | 中文 · [更新日志](CHANGELOG.md)

> Fork 自 [aws-solutions-library-samples/guidance-for-multi-provider-generative-ai-gateway-on-aws](https://github.com/aws-solutions-library-samples/guidance-for-multi-provider-generative-ai-gateway-on-aws)，针对生产环境做了修复和增强。

用 Terraform 把 [LiteLLM](https://github.com/BerriAI/litellm) 部署到 Amazon ECS（Fargate）或 Amazon EKS。LiteLLM 为所有 LLM 提供商提供统一的 OpenAI 兼容 API，其 Admin UI 可管理用户、团队、虚拟 key、预算、限流和 fallback 路由。middleware 容器提供 Amazon Bedrock 原生接口、Bedrock Managed Prompts、聊天历史和 Okta JWT 认证。

本 fork 新增：

- Bedrock 模型列表集中在 `config/models.yaml`，同时提供 runtime 与 mantle 端点，支持跨区域推理
- 两个 base URL：`https://<host>` 为 LiteLLM，`https://<host>/plus` 为 middleware 增值功能
- Slack 与 Lark（飞书）告警
- 通过 `STACK_NAME` 在同一账号和区域部署多套环境
- ALB 入站限制为 prefix list，HTTP 重定向到 HTTPS
- RDS 存储自动扩容与 spend log 保留期
- 每次部署前自检

![架构](./media/Gateway-Architecture-with-CloudFront.png)

## 快速开始

**前置条件**：目标账号的 AWS 凭证；`aws` CLI v2、`terraform`、`python3`、`yq`、`jq`，以及带 `buildx` 的 Docker；在 `BEDROCK_INFERENCE_REGION` 开通模型访问。`deploy.sh` 会先检查工具、凭证和 IAM 权限。

```bash
# 1. 配置
cp .env.template .env
vi .env                          # 至少填写 TERRAFORM_S3_BUCKET_NAME（全局唯一，不存在会自动创建）

# 2. 选择模型
vi config/models.yaml

# 3. 部署（全新账号约 20–30 分钟）
./deploy.sh                      # --skip-build 复用 ECR 中已有的镜像

# 4. 修改 models.yaml 之后
./update-litellm-config.sh       # 其他 .env 修改需运行 ./deploy.sh

# 5. 删除环境
./undeploy.sh                    # ECR 仓库保留（各环境共享）
```

部署结束时输出 master key、Admin UI 地址（`<url>/ui/`）和 API base URL。

## 配置

所有配置都在 `.env` 中，`.env.template` 有每个变量的说明。`config/config.yaml` 每次部署时重新生成，不要手动修改。

| 分组 | 主要变量 |
|------|----------|
| LiteLLM | `LITELLM_VERSION`、`BEDROCK_INFERENCE_REGION`（留空 = 部署区域）、`LITELLM_TIMEZONE` |
| 环境 | `STACK_NAME`（资源名前缀，默认 `litellm-stack`）、`TERRAFORM_S3_BUCKET_NAME` |
| 平台与计算 | `DEPLOYMENT_PLATFORM`（`ECS`/`EKS`）、`ECS_VCPUS`、`ECS_MEMORY_GB`、`MIN_CAPACITY`、`MAX_CAPACITY`、`EKS_*_INSTANCE_TYPE` |
| 网络 | `EXISTING_VPC_ID`、`PUBLIC_LOAD_BALANCER`、`ALB_ALLOWED_PREFIX_LIST_ID`、`ENABLE_WAF` |
| 域名 | `USE_CLOUDFRONT`、`USE_ROUTE53`、`HOSTED_ZONE_NAME`、`RECORD_NAME`（子域名，如 `genai`）、`CERTIFICATE_ARN` |
| 数据库 | `RDS_INSTANCE_CLASS`、`RDS_ALLOCATED_STORAGE_GB`、`RDS_MAX_ALLOCATED_STORAGE_GB`、`SPEND_LOGS_RETENTION_PERIOD` |
| 告警 | `SLACK_WEBHOOK_URL`、`LARK_WEBHOOK_URL`、`LARK_WEBHOOK_SECRET`、`ALERT_TYPES` |
| 提供商 key | `OPENAI_API_KEY`、`ANTHROPIC_API_KEY` 等（`placeholder` = 未配置） |

## 网络访问

| 场景 | `USE_CLOUDFRONT` | `USE_ROUTE53` | `PUBLIC_LOAD_BALANCER` | 访问地址 |
|------|:---:|:---:|:---:|------|
| CloudFront（默认） | `true` | `false` | `true` | `https://d1234abcdef.cloudfront.net` |
| CloudFront + 自定义域名 | `true` | `true` | `true` | `https://genai.example.com` |
| ALB + 自定义域名 | `false` | `true` | `true` | `https://genai.example.com` |
| 仅 VPC 内网 | `false` | `true` | `false` | `https://genai.example.internal` |

CloudFront 只在 ECS 上创建；EKS 上直接访问 ALB。公网 ALB 且不用 CloudFront 时，只有 `ALB_ALLOWED_PREFIX_LIST_ID` 中的 IP 能连接。ECS 上留空会创建一个空的 prefix list，部署后自行添加条目；EKS 上留空即放行 `0.0.0.0/0`。请始终使用 `https://`，HTTP 会被重定向。详见 [docs/network-access.md](docs/network-access.md)。

## API 端点

| Base URL | 后端 | 用途 |
|----------|------|------|
| `https://<host>` | LiteLLM | 标准 OpenAI 兼容 API（大多数客户端） |
| `https://<host>/plus` | Middleware | 聊天历史（`session_id`）、Bedrock Managed Prompts、Bedrock 原生接口（`/plus/bedrock/model/*`） |

两者都可带或不带 `/v1`。只有 LiteLLM 的流式响应以 `data: [DONE]` 结尾。

## 模型与 LiteLLM 版本

编辑 `config/models.yaml` 后运行 `./update-litellm-config.sh`，也可以在 Admin UI 中添加模型。

默认 LiteLLM 版本为 `v1.110.4`。LiteLLM [只支持最近 4 个 MINOR 版本线](https://docs.litellm.ai/blog/version-support)（当前 `1.108.x`–`1.111.x`），每条线约一个月，需要定期升级 `LITELLM_VERSION`。修改后需完整运行 `./deploy.sh`。用 `docker manifest inspect ghcr.io/berriai/litellm:<tag>` 确认 tag 存在。

## 运维

- **告警**：设置 `SLACK_WEBHOOK_URL` 和/或 `LARK_WEBHOOK_URL`，用 `ALERT_TYPES` 过滤。详见 [docs/alerting.md](docs/alerting.md)。
- **数据库增长**：LiteLLM 默认永久保留每个请求的记录。RDS 存储最多自动扩容到分配值的 4 倍；spend log 保留期可在 `.env` 或 Admin UI 设置。详见 [docs/database.md](docs/database.md)。
- **多套环境**：不同的 `STACK_NAME` 即在同一账号和区域中得到一套独立环境。蓝绿升级时沿用旧环境的 `EXISTING_LITELLM_MASTER_KEY` 和 `EXISTING_LITELLM_SALT_KEY`。
- **AWS MAP 2.0**：网关本身不给用量打标，见 [docs/map-tagging.md](docs/map-tagging.md)。

**已知问题（EKS）**：`undeploy.sh` 会卡在删除 ingress，因为 VPC endpoint 先被销毁，AWS Load Balancer Controller 失去 EC2 API 访问。处理方法：删除 `k8s-default-litellmi-*` ALB 及其 target group，清空 ingress 和 `targetgroupbinding` 对象的 finalizers，删除 `k8s-*` 安全组，然后重新运行 `undeploy.sh`。

## 更多

- [安全](docs/security.md)：加密、WAF 行为、密钥与 IAM
- [成本](docs/cost.md)：成本因素与月度估算示例
- 区域：任何 [Amazon Bedrock 可用的区域](https://docs.aws.amazon.com/bedrock/latest/userguide/bedrock-regions.html)，不支持 AWS 中国区域。请检查 ECS/EKS、VPC、ALB、RDS 和 ElastiCache 的[服务配额](https://docs.aws.amazon.com/general/latest/gr/aws_service_limits.html)。
- 开源组件：[ATTRIBUTION](ATTRIBUTION.md)

## 声明

以下法律声明以英文原文为准。

Customers are responsible for making their own independent assessment of the information in this Guidance. This Guidance: (a) is for informational purposes only, (b) represents AWS current product offerings and practices, which are subject to change without notice, and (c) does not create any commitments or assurances from AWS and its affiliates, suppliers or licensors. AWS products or services are provided "as is" without warranties, representations, or conditions of any kind, whether express or implied. AWS responsibilities and liabilities to its customers are controlled by AWS agreements, and this Guidance is not part of, nor does it modify, any agreement between AWS and its customers.
