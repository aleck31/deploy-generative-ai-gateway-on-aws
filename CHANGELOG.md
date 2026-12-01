# Changelog

## v1.3.3
- 修复同一区域部署第二套环境（自定义 `STACK_NAME`）且 `ENABLE_WAF=true` 时报 `WAFDuplicateItemException`：WAF Web ACL 名称硬编码为 `LiteLLMWAF`。非默认 stack 改用 `<STACK_NAME>-waf`，默认 stack 名称不变、不会重建
- 统一 `ALB_ALLOWED_PREFIX_LIST_ID` 留空时的行为：ECS 与 EKS 现在共用自动创建的 prefix list `<STACK_NAME>-alb-allowed-ips`，公网 ALB 默认只允许列表中的地址访问，内网 ALB 只允许私有地址段。已有 ECS 部署无资源变更。⚠ 此前留空的 EKS 部署，升级后需把允许访问的 IP 加入该 prefix list
- 加强 Lark 告警转发接口的访问控制：该接口只供网关内部调用，现在拒绝外部请求
- 修复 EKS 上 LiteLLM 日志级别硬编码为 `DEBUG`（上游 #136）：改为与 ECS 一致的 `INFO`，减少日志量并避免输出请求细节
- 修复从未使用过 Service Catalog AppRegistry 的账号无法全新部署（上游 #154）：AppRegistry 已进入维护模式，不再允许新客户创建应用。移除 `aws_servicecatalogappregistry_application` 及 preflight 中对应的权限检查；已有部署升级时该应用会被删除，不影响其它资源
- 文档重新组织：README 精简为快速开始、配置、网络访问、API、运维等用户常用内容，网络访问、告警、数据库、安全、成本的细节移到 `docs/`；修正与当前代码不符的描述（公网 ALB 的放行范围、WAF 为 count 模式、CloudFront 到 ALB 走 HTTP）；新增中文版 `README.zh-CN.md`；更新日志移到 `CHANGELOG.md`
- 新增 RDS 存储自动扩容（[#1](https://github.com/aleck31/deploy-generative-ai-gateway-on-aws/issues/1)）：此前 RDS 固定 `RDS_ALLOCATED_STORAGE_GB`（默认 50GB），spend log 持续写入会把磁盘写满、网关停止服务。新增 `RDS_MAX_ALLOCATED_STORAGE_GB`，留空时上限为分配值的 4 倍，设 `0` 关闭。剩余空间低于 10% 时 RDS 自动扩容，两次扩容至少间隔 6 小时，扩容后不能缩回。已有部署升级时 RDS 原地修改、不停机
- 新增 `SPEND_LOGS_RETENTION_PERIOD` 配置项：设置 spend log 保留期（如 `30d`），LiteLLM 每天删除更早的请求日志，避免 RDS 磁盘被写满。留空（默认）则不限期，可在控制台 Admin Panel → Logging Settings 设置；在 `.env` 设值后控制台该项锁定。只接受天、周、月（如 `30d`、`12w`、`6mo`）：不带单位的值（如 `30`）LiteLLM 会静默忽略，`6m` 会被当成 6 分钟，`deploy.sh` 对这两种情况直接报错

## v1.3.2
- 修复未启用 CloudFront 时 ALB 的 HTTP:80 监听器直接明文转发到 LiteLLM：ECS 改为 301 重定向到 HTTPS（启用 CloudFront 时仍按 secret header 转发）；EKS ingress 增加 `ssl-redirect`。⚠ 仍用 `http://` 访问的客户端会收到 301，POST 请求经重定向可能丢失请求体，请改用 `https://`
- 修复 EKS 忽略 `ALB_ALLOWED_PREFIX_LIST_ID`：ALB Controller 建的安全组对 80/443 放行 0.0.0.0/0，现在填了 prefix list 时只放行该列表（未填时与此前相同）
- 修复 SSO 身份无法部署 EKS：admin access entry 的 principal 由 assumed-role ARN 拼出时丢掉了 role path（SSO 角色位于 `/aws-reserved/sso.amazonaws.com/<region>/`），`CreateAccessEntry` 报 `invalid principal`。改用 `aws_iam_session_context` 的 `issuer_arn`，无 path 的角色与 IAM 用户结果不变
- 修复 EKS 路径不遵循 `USE_ROUTE53` 与 `RECORD_NAME` 约定：`USE_ROUTE53=false` 时仍查询 hosted zone 并建记录（无 `HOSTED_ZONE_NAME` 时报 `multiple Route 53 Hosted Zones matched`），现在与 ECS 一致不创建记录、ingress 不限制 host；ingress host 直接用 `RECORD_NAME`，按 README 填子域名（如 `genai`）时 ALB 规则匹配不到请求，现在拼成完整域名（已填完整域名的部署不变）。⚠ 此前 `USE_ROUTE53=false` 却依赖 EKS 创建 Route53 记录的部署，升级后记录会被删除
- 修复 EKS 部署/卸载耗时较长时报 `Unauthorized`：kubernetes / helm provider 改用 `aws eks get-token` exec 按需取 token，不再用 15 分钟过期的 `aws_eks_cluster_auth` 静态 token。此前 `undeploy.sh` 中途 token 过期会删不掉 ingress，ALB Controller 建的 ALB、target group、安全组残留，导致子网与 VPC 删除失败
- 修复本机 `~/.config/helm` 已有同 URL 仓库（如 `eks`）但无索引缓存时，安装 AWS Load Balancer Controller 报 `no cached repo found`：helm provider 改用项目内独立的 `.helm/` 仓库配置与缓存
- 部署结束的摘要统一取 Terraform 的 `ServiceURL` 输出：此前 `USE_ROUTE53=false` 时读取不存在的 `LoadBalancerDNS` 输出、显示为空，`RECORD_NAME` 填完整域名时 URL 重复拼接 zone
- 修复 v1.3.1 引入的全新部署失败：移除模块级 `depends_on` 后，ECS service 会在 RDS 就绪、数据库连接串写入 Secrets Manager 之前创建，task 启动报 `ResourceNotFoundException: ... staging label: AWSCURRENT` 而无法放置（ECS 路径实测复现）。改为在 base 模块的输出上声明依赖：`DatabaseUrlSecretArn` / `LitellmMasterAndSaltKeySecretArn` 等 secret 写入完成，`private_subnet_ids` 等私有子网路由、NAT 与 VPC endpoint 就绪。已有环境无资源变更；ECS 与 EKS 全新部署实测通过
- 修复 EKS 上 LiteLLM 与 middleware 容器反复重启：LiteLLM 启动约需 1–2 分钟，超过 liveness probe 的宽限期（20s + 3×10s）被 kubelet 杀掉，middleware 的健康检查转发到 LiteLLM 也随之失败。两个容器增加 startup probe（最长 5 分钟），启动完成后才开始 liveness 检查
- 已知问题（EKS）：`undeploy.sh` 会卡在删除 ingress，原因是 VPC endpoint / NAT 与 Kubernetes 资源并行销毁，ALB Controller 失去 EC2 API 访问、无法删除 ALB。临时处理：手动删除 `k8s-default-litellmi-*` ALB 与 target group，清空 ingress 与 targetgroupbinding 的 finalizers，删除 `k8s-*` 安全组后重跑 `undeploy.sh`。`USE_ROUTE53=true` 下的 EKS 全新部署尚未实测

## v1.3.1
- 升级默认 LiteLLM 版本至 v1.110.4：原默认 v1.104.1 所在的 1.104.x 已移出支持窗口（当前支持 1.111.x–1.108.x）
- 更新模型列表（44 → 50）：新增 Claude Fable 5.2（含 `cc-` Invoke 变体）、GPT-6.2 Astra / Sol（runtime）、GPT-6.1 Terra（runtime + mantle）、Kimi K3.1，均以 Bedrock model catalog 核对并在 demo 实测
- GLM 5.3 与 Kimi K3.1 默认走 Flex 档：条目改名为 `glm-5.3-flex` / `kimi-k3.1-flex` 并设 `service_tier: flex`（半价，standard 配额为 0 的账号也能调用；flex 可能排队，客户端读超时建议约 3 分钟），客户端传 `service_tier: "default"` 可切回 Standard。原 `glm-5.3`、`kimi-k3` 条目移除
- 修复 `deploy.sh` 在升级 Terraform CLI 或切换 `STACK_NAME` 后报 `Backend configuration changed` 退出：`terraform init` 改为 `-reconfigure`（`backend.hcl` 每次由 `.env` 重新生成，state 在 S3，无需迁移），与 `undeploy.sh` 一致；`create-ec2-to-access-private-load-balancer.sh` 同步修改
- 修复每次 `deploy.sh` 都会替换 ECS task definition、更新 IAM role/policy、**重建 Route53 alias 记录（短暂 DNS 中断）**：`ecs_cluster` / `eks_cluster` 模块的 `depends_on = [module.base]` 让 base 模块的任何改动都把下游 data source 推迟到 apply 期读取，结果变成 unknown 而连带替换；`update-litellm-config.sh` 用 `aws s3 cp` 覆盖 `config.yaml` 会抹掉对象 tag，下一次 deploy 必然出现这种改动。移除模块级 `depends_on`（依赖已由模块输入隐式表达），现在同样情况只剩 `config.yaml` 对象 tag 的一处 in-place 更新

## v1.3.0
- 升级默认 LiteLLM 版本至 v1.104.1：原默认 v1.96.2 已随支持窗口滚动而 EOL（当前支持 1.104.x–1.101.x）
- **区分 mantle 与 runtime 两个推理端点**：GPT 与 Grok 在 Bedrock 上两端能力不同，现成对列出（6 条 runtime + 6 条 mantle），取舍写入 `model_info.description`（`GET /model/info` 可见），由调用方按场景自选
  - runtime：调用日志、Guardrails、KB/Agents、CRIS 跨区与 Global 低价；无 server-side 托管工具；必须带 `global.` 等 CRIS 前缀
  - mantle：server-side 托管工具（含 web search）、stateful 会话；无调用日志、无 Guardrails、无 CRIS（区域钉在 `api_base`）
  - ⚠️ 向 runtime 传 `web_search` **不报错而是被静默丢弃**，模型用训练数据作答且无提示（同 prompt 实测：mantle 2 次检索 / runtime 0 次）
- 更新模型列表（45 → 44）：新增 Claude Opus / Sonnet / Haiku 5.5、Fable 5.1（各含 `cc-` Invoke 变体）、GPT-6 四档、Grok 4.7 / 4.6、GLM 5.3、Kimi K3，均以 Bedrock model catalog 核对
- 镜像构建改为 **multi-arch manifest**（`linux/amd64` + `linux/arm64`，`docker buildx --push`）：同一 tag 两种架构通用，构建不再与 `CPU_ARCHITECTURE` 耦合，跨架构构建机不会再以 `exec format error` 失败；`PLATFORMS=linux/arm64` 可只构单架构加速
- 修复 middleware 崩溃循环：`requirements.txt` 精确钉版本，避免重建拉到 SQLAlchemy 2.1（`postgresql://` 默认驱动改为 psycopg v3）导致 `ModuleNotFoundError: psycopg`。`app.py` 显式指定 `postgresql+psycopg2://`

## v1.2.3
- 修复 `update-litellm-config.sh` 静默关闭 S3 请求日志：它缺少 `deploy.sh` 里注入日志桶名的步骤，`s3_bucket_name` 退回占位值 `null`，请求仍返回 200 但明细永久丢失。现补上注入，取不到桶名则报错退出
- 升级默认 LiteLLM 版本至 v1.96.2：LiteLLM 仅支持最近 4 个 MINOR 线（当前 1.96.x–1.93.x），原默认 v1.93.1 已在窗口边缘。README 版本策略章节同步更新
- LiteLLM 容器默认启用 `--use_v2_migration_resolver`：跳过 v1 的 diff-and-force 恢复路径（滚动发布时多个新任务并发迁移会导致 schema 抖动），且迁移失败改为明确退出而非静默带病启动
- `generate-config.py` 清理 `litellm_params` 空值：`timeout: ""` 会让 SDK 原生 passthrough 报 `ValueError: could not convert string to float: ''`（v1.95.1–v1.96.2 均未修复）；未解析的 `os.environ/` 占位符保留不动
- Dockerfile 移除 `LITELLM_VERSION` 默认值：版本号只以 `.env` 为准，避免两处定义不一致时静默构建出错误版本

## v1.2.2
- 新增 `STACK_NAME` 配置项：自定义所有资源的名称前缀（默认 `litellm-stack`），可在同一账号/区域内并行部署多套独立环境（dev/staging/prod，或蓝绿升级）
  - 非默认值时 Terraform state key 自动加命名空间，同一 state 桶内互不覆盖
  - 默认值下资源名与 state key 与此前完全一致，现有部署零影响
- 修复 `undeploy.sh` 在 `source .env` 之前读取 `STACK_NAME`：自定义 stack 名时会误指向默认 stack 的 state（可能销毁错误的环境）
- `undeploy.sh` 不再删除 ECR 仓库：仓库名不含 stack 名、为各环境共享，删除会导致其它环境拉不到镜像
- 修复 `undeploy.sh` 的 `terraform init` 缺少 `-reconfigure`，切换 stack 时报 backend configuration changed
- 修复部署摘要输出的 Master Key：改为从本 stack 的 state 精确解析 secret，避免同账号多环境读到别的环境的密钥
- 其余原本硬编码、导致同区第二套环境创建失败的资源名（RDS 参数组、Redis 子网组、ECR pull-through 规则、CloudFormation tracking stack、Service Catalog AppRegistry 应用）改为按 stack 名区分

## v1.2.1
- 升级默认 LiteLLM 版本至 v1.93.1
- 新增 `ALERT_TYPES` 配置项：按告警类型过滤，用于降噪。留空则沿用 LiteLLM 默认（全部开启）
  - LiteLLM 原生**不支持**按告警级别（Low/Medium/High）过滤，`alert_types` 是唯一的原生过滤维度，且对 Slack / Lark 所有通道同时生效
  - 例：排除周期性报表 `ALERT_TYPES="llm_exceptions,budget_alerts,llm_too_slow,llm_requests_hanging,outage_alerts,db_exceptions"`
- 新增 `LARK_DEBUG` 开关：设为 `true` 时将 LiteLLM 发来的原始告警 payload 记录到 CloudWatch，便于排查告警格式问题；默认关闭
- Lark 告警卡片改为结构化渲染：按级别着色标题（Low 蓝 / Medium 橙 / High 红）、Level 与 Time 双列、分割线
- 修复告警时间戳显示 UTC 的问题：容器注入 `TZ` 环境变量（`litellm_settings.timezone` 不影响告警时间戳）
- 更新默认模型列表：新增 Claude 5（Opus 5 / Sonnet 5 / Fable 5，含 Converse 与 Invoke 变体，默认 `max_tokens: 32768`）、GPT-5.6（sol / terra / luna 三档）

## v1.2.0
- 新增 **Lark（飞书）告警**支持：只需在 `.env` 设置 `LARK_WEBHOOK_URL`（可选 `LARK_WEBHOOK_SECRET` 签名校验）即可，`deploy.sh` 自动接线
  - middleware 新增内部端点 `/webhook/slack-to-lark`（独立模块 `middleware/lark_alerting.py`），把 LiteLLM 的 Slack 格式告警翻译成 Lark 卡片转发,覆盖全部告警类型
  - LiteLLM 无原生 Lark 通道,此处借用其 Slack 通道 + middleware 桥接实现（原理同官方 Discord/Teams 集成）
- 新增原生 **Slack 告警**支持：设置 `SLACK_WEBHOOK_URL` 即可
- Slack 与 Lark **可独立启用、互不干扰**；两者都配置时告警同时发往二者（`alert_to_webhook_url` fan-out）
- `deploy.sh` 现在**总是重新生成** `config/config.yaml`，避免遗留的旧配置导致部署未生效

## v1.1.0
- **路由重构**：middleware 增值功能统一迁移到 `/plus/*` 路径前缀，与 LiteLLM 原生端点彻底分离
  - `https://<host>`（无论带不带 `/v1`）→ LiteLLM 原生，标准 OpenAI 兼容行为，流式含 SSE 终止标记 `data: [DONE]`
  - `https://<host>/plus`（无论带不带 `/v1`）→ middleware，承载聊天历史（`session_id`）、Bedrock Managed Prompt、Bedrock 原生接口等增值功能
- 两个 base_url 前缀完全区分，标准 OpenAI 客户端无需纠结是否带 `/v1`
- ECS（ALB 规则合并为单条 `/plus/*`）与 EKS（ingress 合并为单个 `/plus`）路由同步调整
- **破坏性变更**：所有 middleware 功能（`session_id` 聊天历史、Bedrock Prompt、`/bedrock/model/*` 接口、`/chat-history`、`/session-ids` 等）的访问路径需加 `/plus` 前缀

## v1.0.3
- 升级默认 LiteLLM 版本至 v1.91.3
- 扩充默认模型列表（Claude Opus 4.8 / Sonnet 5 / Fable 5、Grok 4.3、MiniMax M2.5、Qwen3-VL、Gemma 4）
- 新增 `scripts/preflight-check.sh` 部署前自检（工具依赖、AWS 凭证、IAM 权限），deploy/undeploy 自动调用

## v1.0.2
- 升级默认 LiteLLM 版本至 v1.88.1
- 添加 `bedrock-mantle:*` IAM 权限，支持 Bedrock Mantle 端点调用
- models.yaml 同时支持简写和完整两种配置格式
- 新增 `BEDROCK_MANTLE_API_KEY` 环境变量，自动注入到模型配置中

## v1.0.1
- 添加 `ENABLE_WAF` 开关（默认 true），可通过 .env 控制是否部署 WAF
- WAF 规则组设为 count 模式（只记录不阻断），避免误拦 LLM 请求
- 添加 `aws-marketplace:Subscribe` 权限，解决第三方模型首次调用报错
- 部署前自动检查版本更新并提示

## v1.0.0
- 修复 middleware `requests` 依赖缺失（容器崩溃循环重启）
- 简化模型配置：`config/models.yaml` 替代 17 个 per-region yaml 文件
- 新增 `BEDROCK_INFERENCE_REGION`，支持跨区域调用 Bedrock
- 新增 `VPC_CIDR_BLOCK`、`ECS_MEMORY_GB`、`ALB_ALLOWED_PREFIX_LIST_ID` 参数化配置
- ALB 安全组支持 Prefix List 白名单（自动创建或用户指定）和 CloudFront origin prefix list
- ALB idle timeout 调至 3000s，支持长任务
- 日志级别从 DEBUG 改为 INFO
- 部署完自动输出 Master Key、URL、Prefix List ID
- 时区自动检测
