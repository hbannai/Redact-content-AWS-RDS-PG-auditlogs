# Amazon RDS for PostgreSQL PII Redaction Pipeline

> **Serverless pipeline that creates an irreversibly redacted, queryable archive of Amazon RDS for PostgreSQL audit logs — permanently removing 30+ PII types. Deploys from a single CloudFormation template.**

## Overview

This project deploys a fully automated pipeline that:

1. **Captures** SQL audit logs from Amazon RDS for PostgreSQL using [pgAudit](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/Appendix.PostgreSQL.CommonDBATasks.pgaudit.html) with `pgaudit.log_parameter = on`
2. **Exports** logs from CloudWatch to S3 on a configurable schedule
3. **Redacts** PII irreversibly using Amazon Comprehend NLP + regex patterns (SSN, credit card, email, phone, name, address)
4. **Validates** redacted output — pattern-based leak check for regex-detectable types; Comprehend re-scan for NLP-detected types
5. **Makes redacted logs queryable** via Amazon Athena with pre-created AWS Glue tables

Single CloudFormation template. ~45 resources. Under 20 minutes to deploy.

### When to use this vs CloudWatch Logs Data Protection

[CloudWatch Logs Data Protection](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/mask-sensitive-log-data.html) is the native, zero-cost feature for masking PII in log groups — enable it as your first line of defense. However, its masking is **reversible**: any IAM principal with `logs:Unmask` permission can view the original data. This pipeline creates an **irreversibly redacted** copy in S3 — no permission or API call can recover the original values. Use both together: CloudWatch Logs Data Protection for the live stream, this pipeline for the permanent audit artifact.

## Architecture

```
Application → Amazon RDS for PostgreSQL (pgAudit) → CloudWatch Logs
    ↓
Step Functions Orchestration:
    ├── Step 1: ExportToS3Function     → Raw Audit Logs Bucket
    ├── Step 2: PIIRedactionFunction   → Redacted Logs Bucket  
    └── Step 3: PIIValidationFunction  → Validation Reports
    ↓
AWS Glue Catalog + Athena → SQL queries on redacted logs
```

## Quick Start

### Prerequisites

- AWS CLI v2 configured with appropriate permissions
- An AWS account with capacity for: 1 VPC, 1 NAT Gateway, 1 RDS instance, 3 Lambda functions

### Deploy

```bash
# Option 1: Quick deploy with defaults (auto-generates S3 bucket names, creates new VPC)
chmod +x deploy.sh
./deploy.sh rds-pii-redaction us-east-1

# Option 2: Deploy with custom S3 bucket names
RAW_BUCKET_NAME=my-audit-raw-logs REDACTED_BUCKET_NAME=my-audit-redacted-logs \
  ./deploy.sh rds-pii-redaction us-east-1

# Option 3: AWS CLI directly with custom parameters
aws cloudformation deploy \
  --template-file template.yaml \
  --stack-name rds-pii-redaction \
  --capabilities CAPABILITY_NAMED_IAM \
  --parameter-overrides \
    ProjectName=rds-pii-redaction \
    EnvironmentType=single-az \
    RawLogsBucketName=my-custom-raw-bucket \
    RedactedLogsBucketName=my-custom-redacted-bucket

# Option 4: Use an existing VPC
aws cloudformation deploy \
  --template-file template.yaml \
  --stack-name rds-pii-redaction \
  --capabilities CAPABILITY_NAMED_IAM \
  --parameter-overrides \
    ProjectName=rds-pii-redaction \
    EnvironmentType=single-az \
    ExistingVPCId=vpc-xxxxxxxx \
    ExistingSubnet1=subnet-xxxxxxxx \
    ExistingSubnet2=subnet-xxxxxxxx \
    ExistingRDSSecurityGroupId=sg-xxxxxxxx \
    ExistingLambdaSecurityGroupId=sg-yyyyyyyy
```

> 💡 All parameters are optional. S3 bucket names auto-generate as `{ProjectName}-raw-logs-{AccountId}` and `{ProjectName}-redacted-logs-{AccountId}` if not specified.

### Deploy via AWS Console

You can also deploy directly from the CloudFormation console:

1. Go to **CloudFormation → Create Stack → Upload a template file**
2. Upload `template.yaml`
3. The console will present all parameters with defaults — customize as needed:
   - **S3 Bucket Names**: Leave empty for auto-generated names, or provide your own
   - **VPC**: Leave empty to create a new VPC, or provide existing VPC/subnet IDs
   - **Instance size, storage, environment type**: Adjust for your use case

> 💡 **Tip**: All parameters have sensible defaults. You can deploy without changing anything — the stack will auto-generate unique S3 bucket names using your AWS Account ID.

### Verify Deployment

```bash
aws cloudformation describe-stacks \
  --stack-name rds-pii-redaction \
  --query 'Stacks[0].StackStatus'
```

## Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `ProjectName` | `rds-pii-redaction` | Prefix for all resource names |
| `DBInstanceClass` | `db.t4g.micro` | RDS instance type (Graviton2) |
| `DBAllocatedStorage` | `20` | Storage in GB (gp3) |
| `EnvironmentType` | `single-az` | `single-az` or `multi-az` |
| `RawLogsBucketName` | *(auto-generated)* | Optional — custom raw logs S3 bucket name |
| `RedactedLogsBucketName` | *(auto-generated)* | Optional — custom redacted logs S3 bucket name |
| `ExistingVPCId` | *(empty)* | Optional — use existing VPC |
| `ExistingSubnet1` | *(empty)* | Optional — private subnet in AZ1 |
| `ExistingSubnet2` | *(empty)* | Optional — private subnet in AZ2 |
| `ExistingRDSSecurityGroupId` | *(empty)* | Optional — security group for RDS |
| `ExistingLambdaSecurityGroupId` | *(empty)* | Optional — security group for Lambda |

## Project Files

| File | Description |
|------|-------------|
| `template.yaml` | CloudFormation template (v2.3) — all 45 resources |
| `blog-writeup.md` | Full blog post with walkthrough |
| `blog-writeup.docx` | Word document version of the blog |
| `architecture-diagram.svg` | Visual architecture diagram |
| `deploy.sh` | Convenience deployment script |
| `RDS-PII-Redaction-Testing-Guide.md` | Step-by-step testing procedures |
| `RDS-PII-Redaction-Post-Deploy-Guide.md` | Post-deployment verification guide |

## What Gets Redacted

| PII Type | Detection Method | Replacement Tag |
|----------|-----------------|-----------------|
| Names | Amazon Comprehend NLP (PERSON) | `[REDACTED_NAME]` |
| Email Addresses | Amazon Comprehend NLP + Regex | `[REDACTED_EMAIL]` |
| Phone Numbers | Amazon Comprehend NLP + Regex | `[REDACTED_PHONE]` |
| SSN | Regex (`\d{3}-\d{2}-\d{4}`) | `[REDACTED_SSN]` |
| Credit Cards | Regex (Luhn-valid patterns) | `[REDACTED_CREDIT_CARD]` |
| Addresses | Amazon Comprehend NLP (LOCATION) | `[REDACTED_ADDRESS]` |

### Validation — what is verified

The validation step re-scans redacted output for residual PII. **Regex-verified** (deterministic, pattern-based): SSNs, credit cards, emails, phone numbers. **NLP-verified** (Comprehend re-scan): names, addresses, ages, and other entity types without fixed patterns. The validation report (queryable in Athena) shows pass/fail per file and any residual detections.

## Security Considerations

This sample demonstrates PII redaction in audit logs. For production deployments, consider these additional hardening steps:

| Area | Recommendation |
|------|---------------|
| **Transit Encryption** | Enforce TLS for RDS connections (`rds.force_ssl = 1`) and S3 bucket policies (`aws:SecureTransport`) |
| **KMS Encryption** | Use customer-managed KMS keys for Secrets Manager, S3, and RDS instead of AWS-managed defaults |
| **Input Validation** | Add document size and encoding checks before calling Amazon Comprehend (100 KB per-document limit) |
| **Lambda Concurrency** | Set reserved concurrency on the redaction Lambda to stay within Amazon Comprehend rate limits |
| **IAM Policies** | Migrate inline policies to standalone managed policies for easier auditability and reuse |
| **RDS Authentication** | Consider RDS IAM authentication for temporary credentials instead of long-lived secrets |

> ⚠️ **CloudWatch Exposure**: Unredacted PII remains in CloudWatch Logs from RDS and Lambda execution. Enable [CloudWatch Logs Data Protection](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/mask-sensitive-log-data.html) on those log groups. Restrict `logs:Unmask` to a minimal set of principals. Set a retention policy (e.g., 7 days) so raw PII does not persist after the pipeline archives the redacted copy.

## Estimated Monthly Cost

Cost depends on audit log volume (Amazon Comprehend is the primary variable).

| Component | Low (100 events/hr) | Medium (1,000/hr) | High (10,000/hr) |
|-----------|--------------------|--------------------|-------------------|
| Amazon Comprehend | ~$1/mo | ~$7/mo | ~$70/mo |
| NAT Gateway + VPC Endpoints | ~$57/mo | ~$58/mo | ~$62/mo |
| RDS (db.t4g.micro) | ~$12/mo | ~$12/mo | ~$12/mo |
| Lambda + Step Functions | ~$2/mo | ~$3/mo | ~$9/mo |
| S3 + Glue + Athena | ~$1/mo | ~$2/mo | ~$8/mo |
| **Total** | **~$73/mo** | **~$82/mo** | **~$161/mo** |

CloudWatch Logs Data Protection masks PII at no additional charge but does not produce a queryable archive. The pipeline cost is the cost of irreversibility. To optimize: reduce frequency, remove VPC Interface Endpoints in dev, or deploy into an existing VPC.

## Cleanup

```bash
# Empty S3 buckets first
STACK=rds-pii-redaction
RAW=$(aws cloudformation describe-stacks --stack-name $STACK --query 'Stacks[0].Outputs[?OutputKey==`RawBucketName`].OutputValue' --output text)
REDACTED=$(aws cloudformation describe-stacks --stack-name $STACK --query 'Stacks[0].Outputs[?OutputKey==`RedactedBucketName`].OutputValue' --output text)
aws s3 rm s3://$RAW --recursive
aws s3 rm s3://$REDACTED --recursive

# Delete the stack
aws cloudformation delete-stack --stack-name $STACK
aws cloudformation wait stack-delete-complete --stack-name $STACK
```

## Version History

- **v2.3** — Fix JSON output format for Athena compatibility (compact single-line JSON)
- **v2.2** — Fix AWS Glue table schemas (stats nested struct, details array)
- **v2.1** — Add S3 event parsing to Lambda functions
- **v2.0** — Full pipeline with Amazon Comprehend, AWS Glue, Athena
- **v1.0** — Initial template with RDS, pgAudit, CloudWatch export
