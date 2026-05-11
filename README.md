# RDS PostgreSQL PII Redaction Pipeline

> **Automated PII redaction for Amazon RDS PostgreSQL audit logs using AWS Step Functions, Amazon Comprehend, and CloudFormation.**

## Overview

This project deploys a fully automated pipeline that:

1. **Captures** SQL audit logs from RDS PostgreSQL using [pgAudit](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/Appendix.PostgreSQL.CommonDBATasks.pgaudit.html) with `pgaudit.log_parameter = on`
2. **Exports** logs from CloudWatch to S3 on a configurable schedule
3. **Redacts** PII using Amazon Comprehend's NLP + regex patterns (SSN, credit card, email, phone, name, address)
4. **Validates** redacted output — zero-tolerance PII leak check
5. **Makes redacted logs queryable** via Amazon Athena with pre-created Glue tables

Single CloudFormation template. ~45 resources. Under 20 minutes to deploy.

## Architecture

```
Application → RDS PostgreSQL (pgAudit) → CloudWatch Logs
    ↓
Step Functions Orchestration:
    ├── Step 1: ExportToS3Function     → Raw Audit Logs Bucket
    ├── Step 2: PIIRedactionFunction   → Redacted Logs Bucket  
    └── Step 3: PIIValidationFunction  → Validation Reports
    ↓
Glue Catalog + Athena → SQL queries on redacted logs
```

## Quick Start

### Prerequisites

- AWS CLI v2 configured with appropriate permissions
- An AWS account with capacity for: 1 VPC, 1 NAT Gateway, 1 RDS instance, 3 Lambda functions

### Deploy

```bash
# Option 1: Using the deploy script
chmod +x deploy.sh
./deploy.sh rds-pii-redaction us-east-1

# Option 2: AWS CLI directly
aws cloudformation deploy \
  --template-file template.yaml \
  --stack-name rds-pii-redaction \
  --capabilities CAPABILITY_NAMED_IAM \
  --parameter-overrides ProjectName=rds-pii-redaction EnvironmentType=single-az

# Option 3: Use an existing VPC
aws cloudformation deploy \
  --template-file template.yaml \
  --stack-name rds-pii-redaction \
  --capabilities CAPABILITY_NAMED_IAM \
  --parameter-overrides \
    ProjectName=rds-pii-redaction \
    EnvironmentType=single-az \
    ExistingVPCId=vpc-xxxxxxxx \
    ExistingPrivateSubnet1Id=subnet-xxxxxxxx \
    ExistingPrivateSubnet2Id=subnet-xxxxxxxx \
    ExistingSecurityGroupId=sg-xxxxxxxx
```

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
| `DBInstanceClass` | `db.t3.medium` | RDS instance type |
| `DBAllocatedStorage` | `20` | Storage in GB |
| `EnvironmentType` | `single-az` | `single-az` or `multi-az` |
| `ExistingVPCId` | *(empty)* | Optional — use existing VPC |
| `ExistingPrivateSubnet1Id` | *(empty)* | Optional — subnet in AZ1 |
| `ExistingPrivateSubnet2Id` | *(empty)* | Optional — subnet in AZ2 |
| `ExistingSecurityGroupId` | *(empty)* | Optional — security group |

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
| Names | Comprehend NLP (PERSON) | `[REDACTED_NAME]` |
| Email Addresses | Comprehend NLP + Regex | `[REDACTED_EMAIL]` |
| Phone Numbers | Comprehend NLP + Regex | `[REDACTED_PHONE]` |
| SSN | Regex (`\d{3}-\d{2}-\d{4}`) | `[REDACTED_SSN]` |
| Credit Cards | Regex (Luhn-valid patterns) | `[REDACTED_CREDIT_CARD]` |
| Addresses | Comprehend NLP (LOCATION) | `[REDACTED_ADDRESS]` |

## Compliance Coverage

- **GDPR** Article 5(1)(f) — pseudonymization of personal data
- **HIPAA** — protection of PHI in database audit trails
- **PCI-DSS** Requirement 3 — credit card number masking in logs

## Estimated Monthly Cost (single-az)

| Resource | Estimated Cost |
|----------|---------------|
| RDS db.t3.medium | ~$33/mo |
| NAT Gateway | ~$32/mo |
| Secrets Manager | ~$1/mo |
| S3 Storage | ~$1/mo |
| Lambda / Step Functions | ~$2/mo |
| Comprehend | ~$5-25/mo (usage-based) |
| Glue / Athena | ~$1-3/mo |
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
- **v2.2** — Fix Glue table schemas (stats nested struct, details array)
- **v2.1** — Add S3 event parsing to Lambda functions
- **v2.0** — Full pipeline with Comprehend, Glue, Athena
- **v1.0** — Initial template with RDS, pgAudit, CloudWatch export
