# Database Storage and Spend Log Retention

LiteLLM writes one row to `LiteLLM_SpendLogs` per request and keeps it forever by default, so the database grows with traffic.

**Storage autoscaling**: RDS grows the volume when free space drops below 10%, up to `RDS_MAX_ALLOCATED_STORAGE_GB`. Empty means 4× `RDS_ALLOCATED_STORAGE_GB` (200 GB with the default 50 GB); `0` turns it off. RDS waits at least 6 hours between increases, and storage can't shrink once grown.

An explicit ceiling must be at least 10% above the current allocated storage, or the RDS update fails. Before setting `0` on an instance that has already grown, raise `RDS_ALLOCATED_STORAGE_GB` to the current size, otherwise Terraform tries to shrink the volume and RDS rejects it.

**Spend log retention**: set it in one of two places.

| Where | Effect |
|-------|--------|
| `.env` `SPEND_LOGS_RETENTION_PERIOD`: days, weeks or months, e.g. `30d`, `12w`, `6mo` | Applied on every deploy; the console field is locked and saving it returns an error |
| Empty in `.env` (default), set in **Admin Panel → Logging Settings → Maximum Spend Logs Retention Period** | Takes effect without a redeploy; empty means no limit. The console doesn't check units: `m` means minutes, so use `mo` for months |

A daily job deletes per-request logs older than the period. Daily spend aggregates (usage dashboards, budgets) are kept.
