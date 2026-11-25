# 将 MAP 2.0 打标配置到网关

本网关调用 Bedrock 时用的是部署创建的 IAM role，不会自动打 MAP tag。本文说明如何把**你已打好 MAP tag 的 IAM role 和 mantle project** 配置给网关，使经网关的调用计入 MAP。

打标方法本身（MPE ID、tag 值、Billing 前置条件）以 AWS 的 MAP 2.0 Tagging Instruction 为准，这里只讲与网关对接的部分。

> 下文以 MPE ID `OAMY3WBNEZ` 为例，tag 为 `map-migrated=migOAMY3WBNEZ`。实测环境：LiteLLM v1.104.1。

## 一、两个端点用不同的方法

| 模型条目 | 端点 | 打标方法 | 网关里怎么配 |
|---|---|---|---|
| `model: bedrock/...` | bedrock-runtime | IAM principal（role 打标） | 让网关 assume 你的打标 role |
| `model: bedrock_mantle/...` | bedrock-mantle | Project 打标 | 每个条目带上 `aws_bedrock_project_id` |

`GET /model/info` 中各条目的 `model_info.endpoint` 字段也标明了端点。

## 二、runtime：让网关 assume 一个打标的 role

> ⚠️ **不要直接给网关的 task role 打 tag。** 该 role 由 Terraform 管理，手工加的 tag 会在下一次 `./deploy.sh` 时被当作漂移移除（实测：plan 显示 `- "map-migrated" = "migOAMY3WBNEZ" -> null`）。

**1. 新建一个打标的 role，信任网关的 task role**

网关的 task role 为 `<STACK_NAME>-ecs-task-role`，默认 `STACK_NAME` 为 `litellm-stack`。EKS 部署时 Pod 以 `<STACK_NAME>-eks-nodegroup-role` 调用 Bedrock，信任策略的 Principal 改为它即可（EKS 未实测）。

```bash
ACCOUNT=<账号ID>
cat > trust.json <<EOF
{"Version":"2012-10-17","Statement":[{"Effect":"Allow",
  "Principal":{"AWS":"arn:aws:iam::${ACCOUNT}:role/litellm-stack-ecs-task-role"},
  "Action":["sts:AssumeRole","sts:TagSession"]}]}
EOF
aws iam create-role --role-name litellm-gateway-map \
  --assume-role-policy-document file://trust.json \
  --tags "Key=map-migrated,Value=migOAMY3WBNEZ"

aws iam put-role-policy --role-name litellm-gateway-map --policy-name bedrock --policy-document '{
  "Version":"2012-10-17","Statement":[{"Effect":"Allow","Resource":"*","Action":[
    "bedrock:*","bedrock-mantle:*",
    "aws-marketplace:ViewSubscriptions","aws-marketplace:Subscribe"]}]}'
```

> ⚠️ 信任策略按 ARN 引用 task role。task role 被删除重建（如 undeploy 后重新 deploy）后，信任关系会失效，需重新保存一次信任策略。蓝绿迁移时 green 的 `STACK_NAME` 不同、role 名也不同，可在 Principal 中同时列出两个 role。

权限与 task role 中 Bedrock 相关的部分一致。`aws-marketplace` 用于第三方模型首次调用时的订阅。同账号内信任策略直接写明了 task role 的 ARN，因此**无需改 task role 的权限**（实测）。

**2. 配置网关使用这个 role**

推荐全局配置。在 `config/default-config-base.yaml` 的 `environment_variables` 下加：

```yaml
environment_variables:
  AWS_ROLE_NAME: arn:aws:iam::<账号ID>:role/litellm-gateway-map
  AWS_SESSION_NAME: litellm-gateway
```

然后执行 `./update-litellm-config.sh`。该文件受版本管理，升级本项目后请确认这两行仍在。对未单独指定 role 的模型，LiteLLM 会从这两个变量读取凭证来源，因此 `bedrock/` 与 `bedrock_mantle/` 两类调用都改为以该 role 发起。通过 Admin UI 或 `/model/new` 添加、且未单独配置 role 的模型同样生效（实测）。

也可以只对个别模型生效，在其 `litellm_params` 中设置：

```yaml
- model_name: claude-sonnet-5-5
  litellm_params:
    model: bedrock/global.anthropic.claude-sonnet-5-5
    aws_role_name: arn:aws:iam::<账号ID>:role/litellm-gateway-map
    aws_session_name: litellm-gateway
```

实测这种写法对 `/bedrock/*` passthrough（Claude Code pass-through 模式）同样生效。

不受影响的部分：S3 请求日志仍由 task role 写入（实测：该 role 无 S3 权限时日志照常写入）；middleware 读取 Bedrock Prompt Management 也仍用 task role，这不是推理调用。

## 三、mantle：每个条目带上所在区域的 project id

**1. 在每个用到的区域各建一个打标 project**

project 是**区域资源**，只能在创建它的区域使用。按 mantle 条目 `api_base` 中的区域分别创建。默认 `models.yaml` 用到了两个区域：

| 区域 | 默认条目 |
|---|---|
| us-east-1 | `gpt-6.1-sol-mantle`、`gpt-6-sol-mantle`、`gpt-6.1-terra-mantle`、`gpt-6-luna-mantle` |
| us-west-2 | `gpt-6-astra-mantle`、`grok-4.6-mantle`、`grok-4.3`、`gemma-4` |

```bash
eval "$(aws configure export-credentials --format env)"   # 把当前 profile 的凭证导出为环境变量
for REGION in us-east-1 us-west-2; do
  curl -s -X POST "https://bedrock-mantle.${REGION}.api.aws/v1/organization/projects" \
    --aws-sigv4 "aws:amz:${REGION}:bedrock-mantle" \
    --user "$AWS_ACCESS_KEY_ID:$AWS_SECRET_ACCESS_KEY" \
    ${AWS_SESSION_TOKEN:+-H "x-amz-security-token: $AWS_SESSION_TOKEN"} \
    -H "Content-Type: application/json" \
    -d '{"name":"litellm-gateway-prod","tags":{"map-migrated":"migOAMY3WBNEZ"}}'
done
```

需要 `bedrock-mantle` 的 project 管理权限，例如 `AmazonBedrockMantleFullAccess`。也可以按 AWS 指引改用 Bedrock API key。

project id 由 AWS 随机生成，形如 `proj_` 加 20 位字符，无法自定义；name 可以重复。请用 name 标识用途，并自行记录各区域 id 与用途的对应关系。

**2. 在 mantle 条目上设置 project id**

```yaml
- model_name: gpt-6-luna-mantle
  litellm_params:
    model: bedrock_mantle/openai.gpt-6-luna
    api_base: https://bedrock-mantle.us-east-1.api.aws/openai/v1
    aws_bedrock_project_id: proj_xxxxxxxxxxxxxxxxxxxx   # us-east-1 的 project
```

LiteLLM 会据此在每次调用时带上 `OpenAI-Project` 请求头，Chat Completions 与 Responses API 均实测有效。

- **区域必须与 `api_base` 一致。** 填了其他区域的 id，调用会直接失败：`Project 'arn:aws:bedrock-mantle:us-east-1:...:project/proj_...' does not exist`。
- 若同时配置了第二节的全局 role，mantle 调用会同时带 IAM principal tag 与 project tag；按 AWS 规则 resource（project）优先，不影响归属。
- **每个 mantle 条目都要设置**，包括通过 Admin UI 或 `/model/new` 添加的；漏设的条目会落在 default project，不计入 MAP。

改完执行 `./update-litellm-config.sh`。

## 四、Billing 前置条件

网关侧配置完成，不代表已经计入 MAP。还需在 Billing 控制台完成：

1. *Cost allocation tags* 中激活 `map-migrated`
2. 启用 IAM principal cost allocation tags

检查 `map-migrated` 是否已激活：

```bash
aws ce list-cost-allocation-tags --tag-keys map-migrated --region us-east-1 \
  --query 'CostAllocationTags[0].Status' --output text    # 应为 Active
```

## 五、验证

**runtime：** 在 CloudTrail 中查看 Bedrock 调用的调用身份，应为 `assumed-role/litellm-gateway-map/litellm-gateway`。CloudTrail 约有 5–15 分钟延迟；同账号有其他应用调用 Bedrock 时请用 `--start-time`/`--end-time` 限定到测试时段：

```bash
aws cloudtrail lookup-events --region <推理区域> \
  --lookup-attributes AttributeKey=EventSource,AttributeValue=bedrock.amazonaws.com \
  --start-time <开始时间> --end-time <结束时间> --max-results 50 --output json \
| jq -r '.Events[].CloudTrailEvent | fromjson
         | select(.eventName | test("^(Converse|InvokeModel)"))
         | "\(.eventName)\t\(.userIdentity.arn | sub(".*:assumed-role/"; "assumed-role/"))"' \
| sort | uniq -c
```

匹配 `Converse*` 与 `InvokeModel*`，覆盖流式调用和 `cc-` 模型走的 InvokeModel。

**mantle：** 调用成功即说明 project id 有效。id 无效或区域不符时，调用会直接报错。

**MAP 归属：** 以上只证明调用身份和 project 正确。是否真正计入 MAP，需在 Billing 前置条件生效后，到 Cost Explorer 或 CUR 中按 `iamPrincipal/map-migrated` 与 `map-migrated` 确认，通常有一天左右的延迟。

> ⚠️ **自测时绕开网关的 Redis 缓存。** 完全相同的请求会被缓存直接返回，根本不会调用 Bedrock，看起来"成功"，其实什么都没验证到。请每次使用不同的 prompt，或在请求体中加上 `"cache": {"no-cache": true}`。

## 注意事项

- 同一端点只选一种打标方法。若 runtime 侧已用 IAM principal，不要再给 application inference profile 打 MAP tag，因为 resource tag 的优先级更高。
- 本文只解决"计入 MAP"。如需按 App 或环境拆分成本（每个 App 一个 project 或 inference profile），参见 MAP 2.0 Tagging Instruction 的第二部分。
