# Security

Security is a [shared responsibility](https://aws.amazon.com/compliance/shared-responsibility-model/) between you and AWS. What the deployment sets up:

- **Network**: tasks, pods, RDS and Redis run in private subnets across multiple Availability Zones; outbound traffic goes through NAT gateways. ALB ingress is restricted as described in [Network Access](network-access.md).
- **Encryption in transit**: clients connect to CloudFront or the ALB over TLS 1.2+. With CloudFront, CloudFront reaches the ALB over HTTP (`origin_protocol_policy = "http-only"`), authenticated by the secret header. Traffic from the ALB to the containers is HTTP inside the VPC.
- **WAF**: `ENABLE_WAF=true` (default) attaches the AWS Managed Rules common and known-bad-inputs rule groups in count mode: matches are logged, nothing is blocked, because LLM request bodies often trip these rules. Switch a group to block in `modules/base/waf.tf` if you need enforcement.
- **Encryption at rest**: RDS storage is encrypted with AWS KMS; S3 uses default server-side encryption.
- **Secrets**: the master key, salt key, database credentials and provider keys are stored in AWS Secrets Manager.
- **IAM**: dedicated roles for tasks, node groups and the load balancer controller. On EKS, access entries grant cluster admin to the deploying principal.

Your responsibilities include patching clusters and images, rotating credentials, reviewing IAM and RBAC permissions, and setting up logging and auditing for your compliance needs.
