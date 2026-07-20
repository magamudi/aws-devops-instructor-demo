#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"
require_stable_stack

APP_LABEL="${1:-v2}"
RELEASE_ID="r$(python3 -c 'import time; print(time.time_ns())')"
EXPECT_ROLLBACK="${EXPECT_ROLLBACK:-0}"

if [[ ! "$APP_LABEL" =~ ^[A-Za-z0-9]+$ ]]; then
  echo "ERROR: application label must contain only letters and numbers." >&2
  exit 1
fi

FUNCTION="$(get_function_name)"
PARAMETER="$(get_parameter_name)"
APP="$(stack_resource_id ServerlessDeploymentApplication)"
GROUP="$(stack_resource_id DemoAppFunctionDeploymentGroup)"
OLD_VERSION="$(get_live_version)"
KNOWN_GOOD_BEFORE="$(require_known_good_version)"

BEFORE="$(aws_cli deploy list-deployments \
  --application-name "$APP" \
  --deployment-group-name "$GROUP" \
  --query 'deployments' \
  --output text 2>/dev/null || true)"

generate_build_info "$APP_LABEL"

cat <<EOF
Previous live version: $OLD_VERSION
Known-good version  : $KNOWN_GOOD_BEFORE
Application label   : $APP_LABEL
Release ID          : $RELEASE_ID
CodeDeploy app      : $APP
Deployment group    : $GROUP

This command normally waits about five minutes.

In a second terminal, either observe traffic:
  ./scripts/03-invoke-live.sh 90 0.5

Or deliberately trigger a real application-error rollback:
  ./scripts/08-trigger-codedeploy-rollback.sh
EOF

cd "$PROJECT_DIR"
sam build --template-file template.yaml

set +e
sam_cli deploy \
  --template-file .aws-sam/build/template.yaml \
  --stack-name "$STACK_NAME" \
  --region "$AWS_REGION" \
  --resolve-s3 \
  --capabilities CAPABILITY_IAM \
  --parameter-overrides \
    DemoName="$DEMO_NAME" \
    ReleaseId="$RELEASE_ID" \
    KnownGoodParameterName="$PARAMETER" \
  --no-confirm-changeset \
  --no-fail-on-empty-changeset
DEPLOY_RC=$?
set -e

AFTER="$(aws_cli deploy list-deployments \
  --application-name "$APP" \
  --deployment-group-name "$GROUP" \
  --query 'deployments' \
  --output text 2>/dev/null || true)"

DEPLOYMENT_ID=""
for id in $AFTER; do
  if [[ " $BEFORE " != *" $id "* ]]; then
    DEPLOYMENT_ID="$id"
    break
  fi
done

NEW_VERSION="$(get_live_version)"
KNOWN_GOOD_AFTER="$(require_known_good_version)"

if [[ "$KNOWN_GOOD_AFTER" != "$KNOWN_GOOD_BEFORE" ]]; then
  echo "ERROR: canary deployment changed the known-good version from $KNOWN_GOOD_BEFORE to $KNOWN_GOOD_AFTER." >&2
  exit 1
fi

STATUS="unknown"
if [[ -n "$DEPLOYMENT_ID" ]]; then
  STATUS="$(aws_cli deploy get-deployment \
    --deployment-id "$DEPLOYMENT_ID" \
    --query 'deploymentInfo.status' \
    --output text 2>/dev/null || echo unknown)"
fi

echo
echo "Canary result:"
echo "  previous version : $OLD_VERSION"
echo "  live version     : $NEW_VERSION"
echo "  known-good       : $KNOWN_GOOD_AFTER"
echo "  deployment       : ${DEPLOYMENT_ID:-not found}"
echo "  status           : $STATUS"
echo "  SAM exit code    : $DEPLOY_RC"

if [[ "$DEPLOY_RC" -eq 0 && "$STATUS" == "Succeeded" && "$NEW_VERSION" != "$OLD_VERSION" ]]; then
  echo "Canary deployment completed successfully."
  exit 0
fi

if [[ "$STATUS" == "Failed" || "$STATUS" == "Stopped" ]]; then
  echo "CodeDeploy stopped the release and retained/restored version $NEW_VERSION."
  if [[ "$EXPECT_ROLLBACK" == "1" ]]; then
    echo "Expected rollback confirmed."
    exit 0
  fi
fi

if [[ "$DEPLOY_RC" -ne 0 ]]; then
  exit "$DEPLOY_RC"
fi

echo "ERROR: deployment did not reach the expected successful state." >&2
exit 1
