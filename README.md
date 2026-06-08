# Amazon RDS for PostgreSQL PII Redaction Pipeline

> **Automated PII redaction for Amazon RDS PostgreSQL audit logs using AWS Step Functions, Amazon Comprehend, and CloudFormation.**

## Overview

This project deploys a fully automated pipeline that:

1. **Captures** SQL audit logs from Amazon RDS for PostgreSQL using [pgAudit](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/Appendix.PostgreSQL.CommonDBATasks.pgaudit.html) with `pgaudit.log_parameter = on`
2. **Exports** logs from CloudWatch to S3 on a configurable schedule
3. **Redacts** PII using Amazon Comprehend's NLP + regex patterns (SSN, credit card, email, phone, name, address)
4. **Validates** redacted output — zero-tolerance PII leak check
5. **Makes redacted logs queryable** via Amazon Athena with pre-created AWS Glue tables

Single CloudFormation template. ~45 resources. Under 20 minutes to deploy.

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

> ⚠️ **CloudWatch Exposure**: Unredacted PII may appear in CloudWatch Logs from RDS and Lambda execution. Consider enabling [CloudWatch Logs Data Protection](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/mask-sensitive-log-data.html) to mask PII in log groups accessed by other teams.

## Estimated Monthly Cost (Demo)

| Resource | Estimated Cost |
|----------|---------------|
| RDS db.t3.medium | ~$33/mo |
| NAT Gateway | ~$32/mo |
| Secrets Manager | ~$1/mo |
| S3 Storage | ~$1/mo |
| Lambda / Step Functions | ~$2/mo |
| Amazon Comprehend | ~$5-25/mo (usage-based) |
| AWS Glue / Athena | ~$1-3/mo |
| **Total** | **~$77-97/mo** |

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
