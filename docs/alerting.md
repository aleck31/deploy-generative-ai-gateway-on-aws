# Alerting

LiteLLM alerts (budget and spend, LLM exceptions, slow or hanging requests, daily and weekly reports, DB errors, model outages) can go to Slack, Lark (Feishu), both or neither.

| `.env` variable | Effect |
|-----------------|--------|
| `SLACK_WEBHOOK_URL` | Send alerts to Slack (native LiteLLM alerting) |
| `LARK_WEBHOOK_URL` | Send alerts to a Lark custom-bot webhook |
| `LARK_WEBHOOK_SECRET` | Optional Lark signature-verification secret (recommended) |
| `LARK_DEBUG` | `true` logs raw alert payloads to CloudWatch |
| `ALERT_TYPES` | Comma-separated alert types to send; empty = all |

When both webhooks are set, alerts fan out to both. LiteLLM has no level-based filter; `ALERT_TYPES` is the only filter and applies to every channel. To drop the periodic reports:

```bash
ALERT_TYPES="llm_exceptions,budget_alerts,llm_too_slow,llm_requests_hanging,outage_alerts,db_exceptions"
```

LiteLLM has no Lark channel, so it sends Slack-format alerts to an internal middleware endpoint (`/webhook/slack-to-lark`, `middleware/lark_alerting.py`) that converts them to Lark cards. The endpoint only accepts calls from LiteLLM in the same task or pod and rejects external requests. Don't use IP allowlisting on the Lark bot, because the middleware egresses through the NAT gateway.
