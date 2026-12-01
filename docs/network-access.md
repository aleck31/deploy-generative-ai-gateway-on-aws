# Network Access

Choose how clients reach the gateway with three switches:

| Scenario | `USE_CLOUDFRONT` | `USE_ROUTE53` | `PUBLIC_LOAD_BALANCER` | URL |
|----------|:---:|:---:|:---:|-----|
| 1. CloudFront (default) | `true` | `false` | `true` | `https://d1234abcdef.cloudfront.net` |
| 2. CloudFront with custom domain | `true` | `true` | `true` | `https://genai.example.com` |
| 3. ALB with custom domain | `false` | `true` | `true` | `https://genai.example.com` |
| 4. Private VPC only | `false` | `true` | `false` | `https://genai.example.internal` |

CloudFront (scenarios 1 and 2) is only created on ECS. On EKS, `USE_CLOUDFRONT` has no effect and the ALB is reached directly, as in scenario 3.

Scenarios 2–4 also need `HOSTED_ZONE_NAME`, `RECORD_NAME` and `CERTIFICATE_ARN`. For scenario 2 the certificate must be in `us-east-1`.

**Who can reach the ALB**

| Scenario | ALB security group allows |
|----------|---------------------------|
| CloudFront (1, 2), ECS only | The AWS-managed CloudFront origin-facing prefix list; requests must also carry the CloudFront secret header |
| Public ALB (3) | `ALB_ALLOWED_PREFIX_LIST_ID`. If empty, ECS creates an empty prefix list `<STACK_NAME>-alb-allowed-ips` for you to fill in, so nobody can connect until you add entries. EKS falls back to `0.0.0.0/0` |
| Private (4) | Private subnet CIDRs; reach it over VPN, Direct Connect, peering or Transit Gateway |

Without CloudFront, HTTP:80 returns a 301 redirect to HTTPS. Clients should call `https://` directly, because a POST that follows a redirect can lose its body.

**CloudFront secret header**: CloudFront adds `X-CloudFront-Secret` to every origin request and the ALB rejects requests without it, except the health check paths. This blocks direct ALB access even if the ALB DNS name is known. The secret is stable across deploys and stored as a sensitive Terraform output.
