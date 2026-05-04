#!/bin/bash
# ============================================================
#  RDS PII Redaction Pipeline — Deployment Script
#  Usage: ./deploy.sh [stack-name] [region]
# ============================================================

set -euo pipefail

STACK_NAME="${1:-rds-pii-redaction}"
REGION="${2:-us-east-1}"
TEMPLATE_FILE="template.yaml"

echo "============================================================"
echo "  RDS PII Redaction Pipeline — CloudFormation Deployment"
echo "============================================================"
echo ""
echo "  Stack Name:  ${STACK_NAME}"
echo "  Region:      ${REGION}"
echo "  Template:    ${TEMPLATE_FILE}"
echo ""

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
  --parameter-overrides \
    ProjectName="${STACK_NAME}" \
    EnvironmentType=demo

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
echo "  1. Connect to RDS:  aws ssm start-session --target \$(aws ec2 describe-instances --filters Name=tag:Name,Values=${STACK_NAME}-bastion --query 'Reservations[0].Instances[0].InstanceId' --output text --region ${REGION})"
echo "  2. Create test data: See blog-writeup.md Section 5"
echo "  3. Run pipeline:    See blog-writeup.md Section 6"
