#!/bin/bash
# ============================================================
#  Amazon RDS for PostgreSQL PII Redaction Pipeline — Deployment Script
#  Usage: ./deploy.sh [stack-name] [region]
#
#  Optional environment variables to customize deployment:
#    RAW_BUCKET_NAME        - Custom S3 bucket name for raw logs
#    REDACTED_BUCKET_NAME   - Custom S3 bucket name for redacted logs
#    ENVIRONMENT_TYPE       - single-az (default) or multi-az
#    DB_INSTANCE_CLASS      - RDS instance class (default: db.t4g.micro)
#    EXISTING_VPC_ID        - Use existing VPC (leave unset to create new)
#    EXISTING_SUBNET1       - Existing private subnet in AZ1
#    EXISTING_SUBNET2       - Existing private subnet in AZ2
#    EXISTING_RDS_SG        - Existing security group for RDS
#    EXISTING_LAMBDA_SG     - Existing security group for Lambda
#
#  Examples:
#    ./deploy.sh rds-pii-redaction us-east-1
#    RAW_BUCKET_NAME=my-raw-logs REDACTED_BUCKET_NAME=my-redacted-logs ./deploy.sh rds-pii-redaction us-east-1
#    ENVIRONMENT_TYPE=multi-az DB_INSTANCE_CLASS=db.t4g.medium ./deploy.sh rds-pii-redaction us-east-1
#    EXISTING_VPC_ID=vpc-xxx EXISTING_SUBNET1=subnet-xxx EXISTING_SUBNET2=subnet-yyy ./deploy.sh rds-pii-redaction us-east-1
# ============================================================

set -euo pipefail

STACK_NAME="${1:-rds-pii-redaction}"
REGION="${2:-us-east-1}"
TEMPLATE_FILE="template.yaml"

# Optional parameter overrides (set via env vars or leave unset for defaults)
ENV_TYPE="${ENVIRONMENT_TYPE:-single-az}"
INSTANCE_CLASS="${DB_INSTANCE_CLASS:-db.t4g.micro}"

echo "============================================================"
echo "  Amazon RDS for PostgreSQL PII Redaction Pipeline"
echo "  CloudFormation Deployment"
echo "============================================================"
echo ""
echo "  Stack Name:      ${STACK_NAME}"
echo "  Region:          ${REGION}"
echo "  Template:        ${TEMPLATE_FILE}"
echo "  Environment:     ${ENV_TYPE}"
echo "  Instance Class:  ${INSTANCE_CLASS}"
[ -n "${RAW_BUCKET_NAME:-}" ] && echo "  Raw Bucket:      ${RAW_BUCKET_NAME}"
[ -n "${REDACTED_BUCKET_NAME:-}" ] && echo "  Redacted Bucket: ${REDACTED_BUCKET_NAME}"
[ -n "${EXISTING_VPC_ID:-}" ] && echo "  Existing VPC:    ${EXISTING_VPC_ID}"
echo ""

# Build parameter overrides
PARAMS="ProjectName=${STACK_NAME} EnvironmentType=${ENV_TYPE} DBInstanceClass=${INSTANCE_CLASS}"
[ -n "${RAW_BUCKET_NAME:-}" ] && PARAMS="${PARAMS} RawLogsBucketName=${RAW_BUCKET_NAME}"
[ -n "${REDACTED_BUCKET_NAME:-}" ] && PARAMS="${PARAMS} RedactedLogsBucketName=${REDACTED_BUCKET_NAME}"
[ -n "${EXISTING_VPC_ID:-}" ] && PARAMS="${PARAMS} ExistingVPCId=${EXISTING_VPC_ID}"
[ -n "${EXISTING_SUBNET1:-}" ] && PARAMS="${PARAMS} ExistingSubnet1=${EXISTING_SUBNET1}"
[ -n "${EXISTING_SUBNET2:-}" ] && PARAMS="${PARAMS} ExistingSubnet2=${EXISTING_SUBNET2}"
[ -n "${EXISTING_RDS_SG:-}" ] && PARAMS="${PARAMS} ExistingRDSSecurityGroupId=${EXISTING_RDS_SG}"
[ -n "${EXISTING_LAMBDA_SG:-}" ] && PARAMS="${PARAMS} ExistingLambdaSecurityGroupId=${EXISTING_LAMBDA_SG}"

# Validate template
echo "[1/3] Validating template..."
aws cloudformation validate-template \
  --template-body "file://${TEMPLATE_FILE}" \
  --region "${REGION}" \
  > /dev/null 2>&1 && echo "  ✅ Template valid" || { echo "  ❌ Template validation failed"; exit 1; }

# Deploy stack
echo "[2/3] Deploying stack..."
aws cloudformation deploy \
  --template-file "${TEMPLATE_FILE}" \
  --stack-name "${STACK_NAME}" \
  --capabilities CAPABILITY_NAMED_IAM \
  --region "${REGION}" \
  --parameter-overrides ${PARAMS}

# Show outputs
echo "[3/3] Stack outputs:"
aws cloudformation describe-stacks \
  --stack-name "${STACK_NAME}" \
  --region "${REGION}" \
  --query 'Stacks[0].Outputs[*].[OutputKey,OutputValue]' \
  --output table

echo ""
echo "✅ Deployment complete!"
echo ""
echo "Next steps:"
echo "  1. See RDS-PII-Redaction-Post-Deploy-Guide.md for verification"
echo "  2. See RDS-PII-Redaction-Testing-Guide.md for end-to-end testing"
