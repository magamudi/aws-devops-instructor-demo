#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"
require_stable_stack

ID="$(aws_cli cloudformation detect-stack-drift \
  --stack-name "$STACK_NAME" \
  --query StackDriftDetectionId \
  --output text)"

STATUS="DETECTION_IN_PROGRESS"
for _ in $(seq 1 60); do
  STATUS="$(aws_cli cloudformation describe-stack-drift-detection-status \
    --stack-drift-detection-id "$ID" \
    --query DetectionStatus \
    --output text)"

  case "$STATUS" in
    DETECTION_COMPLETE)
      break
      ;;
    DETECTION_FAILED)
      echo "ERROR: drift detection failed." >&2
      exit 1
      ;;
  esac
  sleep 2
done

if [[ "$STATUS" != "DETECTION_COMPLETE" ]]; then
  echo "ERROR: drift detection timed out with status $STATUS." >&2
  exit 1
fi

aws_cli cloudformation describe-stack-drift-detection-status \
  --stack-drift-detection-id "$ID" \
  --query '[StackDriftStatus,DriftedStackResourceCount]' \
  --output table

aws_cli cloudformation describe-stack-resource-drifts \
  --stack-name "$STACK_NAME" \
  --stack-resource-drift-status-filters MODIFIED DELETED \
  --query 'StackResourceDrifts[*].[LogicalResourceId,ResourceType,StackResourceDriftStatus]' \
  --output table
