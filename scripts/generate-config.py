#!/usr/bin/env python3
"""Generate config/config.yaml from models.yaml + base settings"""
import yaml, os, re, subprocess, sys

base_path = "config/default-config-base.yaml"
models_path = "config/models.yaml"
output_path = "config/config.yaml"

with open(base_path) as f:
    config = yaml.safe_load(f) or {}

with open(models_path) as f:
    raw = yaml.safe_load(f)

region = os.environ.get('BEDROCK_INFERENCE_REGION', '').strip() or os.environ.get('AWS_DEFAULT_REGION', 'us-east-1')

model_list = []
for item in raw:
    if 'litellm_params' in item:
        # Full (native LiteLLM) format - passed through as-is, except that
        # aws_region_name is auto-filled for bedrock routes when omitted, so a
        # single BEDROCK_INFERENCE_REGION still drives every Bedrock model.
        params = item['litellm_params']
        model_str = str(params.get('model', ''))
        is_bedrock = model_str.startswith('bedrock/')
        if is_bedrock and 'aws_region_name' not in params and not params.get('api_base'):
            params['aws_region_name'] = region
        model_list.append(item)
    else:
        # Simple format - auto-generate litellm_params
        mid = item['id']
        name = item['name']
        api_route = item.get('api_route', 'bedrock').rstrip('/') + '/'

        entry = {
            'model_name': name,
            'litellm_params': {
                'model': f'{api_route}{mid}',
            }
        }
        if api_route.startswith('bedrock/'):
            entry['litellm_params']['aws_region_name'] = region
        if item.get('api_base'):
            entry['litellm_params']['api_base'] = item['api_base']
        if item.get('api_key'):
            entry['litellm_params']['api_key'] = item['api_key']
        if 'embed' in mid.lower():
            entry['litellm_params']['mode'] = 'embedding'
            entry['model_info'] = {'mode': 'embedding'}

        model_list.append(entry)

config['model_list'] = model_list

# Timezone: LITELLM_TIMEZONE env > local machine timezone > UTC
def detect_local_tz():
    try:
        return subprocess.check_output(['timedatectl', 'show', '-p', 'Timezone', '--value'], text=True).strip()
    except Exception:
        pass
    try:
        import time
        return time.tzname[0]
    except Exception:
        return 'UTC'

tz = os.environ.get('LITELLM_TIMEZONE', '').strip() or detect_local_tz()
config.setdefault('litellm_settings', {})['timezone'] = tz

# Alerting: Slack and/or Lark (Feishu), independent and non-conflicting.
#   - SLACK_WEBHOOK_URL  -> real Slack (native LiteLLM slack alerting)
#   - LARK_WEBHOOK_URL    -> routed through the middleware's internal slack->lark
#     bridge (http://localhost:3000/webhook/slack-to-lark), which translates the
#     Slack-format payload to a Lark message.
# Both use LiteLLM's "slack" alerting channel (Lark isn't Slack-compatible, so the middleware bridges it). 
# If BOTH are configured, alerts fan out to both via alert_to_webhook_url lists. 
# Covers all alert types (budget, exceptions, slow requests, daily/weekly reports, etc.). 
# Empty values disable the respective sink.
_LARK_BRIDGE_URL = 'http://localhost:3000/webhook/slack-to-lark'
# Alert types used when fanning out to multiple sinks, and (if ALERT_TYPES is set)
# the types LiteLLM is allowed to send at all. LiteLLM has no level-based filter,
# so ALERT_TYPES is the way to cut alert noise (e.g. drop the periodic reports).
_ALL_ALERT_TYPES = [
    'llm_exceptions', 'llm_too_slow', 'llm_requests_hanging', 'budget_alerts',
    'spend_reports', 'db_exceptions', 'daily_reports', 'cooldown_deployment',
    'new_model_added', 'outage_alerts',
]
_configured_types = [
    t.strip() for t in os.environ.get('ALERT_TYPES', '').split(',') if t.strip()
]
_ALERT_TYPES = _configured_types or _ALL_ALERT_TYPES
_alert_sinks = []
if os.environ.get('SLACK_WEBHOOK_URL', '').strip():
    _alert_sinks.append(os.environ['SLACK_WEBHOOK_URL'].strip())
if os.environ.get('LARK_WEBHOOK_URL', '').strip():
    _alert_sinks.append(_LARK_BRIDGE_URL)

if _alert_sinks:
    gs = config.setdefault('general_settings', {})
    if 'slack' not in gs.setdefault('alerting', []):
        gs['alerting'].append('slack')
    # Only restrict alert_types when explicitly configured; otherwise leave it
    # unset so LiteLLM uses its own defaults.
    if _configured_types:
        gs['alert_types'] = _configured_types
    if len(_alert_sinks) == 1:
        # Single destination: the simple SLACK_WEBHOOK_URL env is enough.
        config.setdefault('environment_variables', {})['SLACK_WEBHOOK_URL'] = _alert_sinks[0]
    else:
        # Multiple destinations: fan out per alert type to all sinks.
        gs['alert_to_webhook_url'] = {t: list(_alert_sinks) for t in _ALERT_TYPES}

# Spend log retention: only written when set, because any key present in config.yaml
# (even empty) makes LiteLLM reject edits from the Admin UI.
_retention = os.environ.get('SPEND_LOGS_RETENTION_PERIOD', '').strip()
if _retention:
    # LiteLLM silently ignores a value without a unit (e.g. "30") and reads "m" as minutes, so allow only d/w/mo
    if not re.fullmatch(r'[1-9]\d*(d|w|mo)', _retention):
        sys.exit(f"Error: SPEND_LOGS_RETENTION_PERIOD={_retention!r} must be days, weeks or months, e.g. 30d, 12w, 6mo")
    config.setdefault('general_settings', {})['maximum_spend_logs_retention_period'] = _retention

def strip_empty_params(params):
    """Drop keys whose value carries no configuration (None / empty / whitespace-only).

    LiteLLM guards several config paths with `is not None` only, so an empty string
    slips through to float()/int() and raises at request time. Example: a model with
    `timeout: ""` crashes SDK-native passthrough (e.g. Bedrock /converse) with
    `ValueError: could not convert string to float: ''`
    (litellm/passthrough/timeout_utils.py, still present in v1.95.1-v1.96.2).

    Unresolved `os.environ/...` placeholders are deliberately kept: the deploy host
    may not hold the secret, while the container resolves it at runtime.
    """
    dropped = []
    for k, v in list(params.items()):
        if v is None or (isinstance(v, str) and not v.strip()):
            params.pop(k)
            dropped.append(k)
    return dropped


with open(output_path, 'w') as f:
    # Resolve os.environ/ placeholders in model params
    _dropped = []
    for m in model_list:
        params = m.get('litellm_params') or {}
        for k, v in list(params.items()):
            if isinstance(v, str) and v.startswith('os.environ/'):
                env_name = v[len('os.environ/'):]
                env_val = os.environ.get(env_name, '')
                if env_val:
                    params[k] = env_val
        # Sanitize after resolution so a placeholder resolving to blank is caught too
        for k in strip_empty_params(params):
            _dropped.append(f"{m.get('model_name', '?')}.{k}")
    yaml.dump(config, f, default_flow_style=False, allow_unicode=True, sort_keys=False)

if _dropped:
    print(f"Dropped {len(_dropped)} empty litellm_params value(s): {', '.join(_dropped)}")

print(f"Generated {output_path}: {len(model_list)} models, region={region}")
