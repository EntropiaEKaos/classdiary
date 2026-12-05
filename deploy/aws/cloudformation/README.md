# Entropia AWS foundation — staging only

This shared foundation lives in the EduSync pilot repository. It does not
deploy any application, change production DNS, alter Vercel, or connect to a
production database. Existing S3 buckets are outside the stack.

## Templates (separate stacks)

- registry.json: three private ECR repositories, immutable tags, scan-on-push,
  encryption, one GitHub OIDC provider and three repository-specific roles.
  Use stack name entropia-staging-registry in sa-east-1. The provider is
  account-wide: set CreateGitHubProvider=false if already configured.
  No tagged images are expired automatically; explicitly review image retention.
- lightsail-host.json: optional separately cost-approved Ubuntu 24.04 instance,
  Docker bootstrap and attached static IP, no public app port, only Lightsail
  console SSH alias and optional /32 for an operator. Use stack name
  entropia-staging-compute in sa-east-1. Start with 8 GB for the pilot or 16 GB
  for shared staging; do not assume capacity for production. Lightsail bundle
  changes are not supported in-place by CloudFormation. Snapshot and create a
  new host for sizing changes. Deleting an instance loses local state.

## Safety and prerequisites

Validate both templates with cfn-lint and compliance checks, then create a
CloudFormation change set for review. Deploy the registry separately (ECR
storage/scanning may accrue usage charges after an image push). Never execute
the compute change set before the cost approval. Provision snapshots/backups
and test restore before storing real data.

GitHub Actions workflows are disabled unless the repository variable
AWS_STAGING_ENABLED=true. Configure AWS_STAGING_REGION, AWS_STAGING_ROLE_ARN
and AWS_STAGING_ECR_URI using that app's own stack outputs. Add only staging
public URL/config values to repository variables; database and service
credentials must remain in private runtime configuration. Use the existing
project release gates and candidate CI first. Manual main-only ECR publish
requires confirmation, uses OIDC instead of long-term keys, and publishes the
immutable digest. It does NOT roll out the container.

Lightsail is cost-optimized but does not provide the EC2 instance-profile
mechanism for ECR access. Choose and validate a secure temporary-credential
pull/deployment mechanism before enabling host automation; no permanent
AWS keys on the host. Do not open port 22 to the Internet or install an
unrestricted public CI runner. No production scheduler or migrations until
the approved cutover. Validate public TLS ingress and alerting separately.

Estimated Lightsail base price for sa-east-1: 8 GB US$44/month or 16 GB
US$84/month; ECR, snapshots, external storage/DB, excess traffic and taxes
are additional. Cost Explorer access still needs enabling to see actual spend.
