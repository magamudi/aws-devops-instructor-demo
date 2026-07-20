#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"
require_stack

ERROR_COUNT="${1:-5}"
[[ "$ERROR_COUNT" =~ ^[1-9][0-9]*$ ]] || {
  echo "ERROR: error count must be a positive integer." >&2
  exit 1
}

FUNCTION="$(get_function_name)"
ALARM_NAME="$(stack_output AppErrorAlarmName)"
APP="$(stack_resource_id ServerlessDeploymentApplication)"
GROUP="$(stack_resource_id DemoAppFunctionDeploymentGroup)"

DEPLOYMENT_ID=""
for attempt in $(seq 1 30); do
  DEPLOYMENT_ID="$(active_deployment_id "$APP" "$GROUP")"
  if [[ -n "$DEPLOYMENT_ID" && "$DEPLOYMENT_ID" != "None" ]]; then
    break
  fi
  echo "Waiting for an active CodeDeploy deployment... attempt $attempt/30"
  sleep 2
done

if [[ -z "$DEPLOYMENT_ID" || "$DEPLOYMENT_ID" == "None" ]]; then
  echo "ERROR: no active CodeDeploy deployment was found." >&2
  echo "Start ./scripts/07-deploy-v2-canary.sh in another terminal, then rerun this script." >&2
  exit 1
fi

ALIAS_BEFORE="$(get_alias_json)"
PRIMARY_BEFORE="$(printf '%s' "$ALIAS_BEFORE" | python3 -c 'import json,sys; print(json.load(sys.stdin)["FunctionVersion"])')"
WEIGHTS_BEFORE="$(printf '%s' "$ALIAS_BEFORE" | python3 -c 'import json,sys; print(json.dumps(json.load(sys.stdin).get("RoutingConfig", {}).get("AdditionalVersionWeights", {})))')"

CURRENT_ALARM="$(aws_cli cloudwatch describe-alarms \
  --alarm-names "$ALARM_NAME" \
  --query 'MetricAlarms[0].StateValue' \
  --output text)"

if [[ "$CURRENT_ALARM" == "ALARM" ]]; then
  echo "Resetting a pre-existing ALARM state before generating fresh application errors."
  aws_cli cloudwatch set-alarm-state \
    --alarm-name "$ALARM_NAME" \
    --state-value OK \
    --state-reason "Prepare CodeDeploy rollback demonstration" \
    >/dev/null
  sleep 3
fi

echo "Active deployment : $DEPLOYMENT_ID"
echo "Alarm             : $ALARM_NAME"
echo "Alias primary      : $PRIMARY_BEFORE"
echo "Weighted versions  : $WEIGHTS_BEFORE"
echo
echo "Invoking the live alias with an intentional failure payload $ERROR_COUNT times..."

OUT="${TMPDIR:-/tmp}/rollback-error-response.json"
META="${TMPDIR:-/tmp}/rollback-error-meta.json"

for i in $(seq 1 "$ERROR_COUNT"); do
  aws_cli lambda invoke \
    --function-name "${FUNCTION}:${LIVE_ALIAS}" \
    --payload '{"force_error":true}' \
    --cli-binary-format raw-in-base64-out \
    "$OUT" >"$META"

  FUNCTION_ERROR="$(python3 - "$META" <<'PY'
import json
import sys
with open(sys.argv[1], encoding="utf-8") as stream:
    print(json.load(stream).get("FunctionError", "none"))
PY
)"
  echo "intentional error $i/$ERROR_COUNT -> FunctionError=$FUNCTION_ERROR"
  sleep 1
done

echo
echo "Waiting for the Lambda Errors metric, CloudWatch alarm, and CodeDeploy rollback..."

FINAL_STATUS="unknown"
for attempt in $(seq 1 72); do
  FINAL_STATUS="$(aws_cli deploy get-deployment \
    --deployment-id "$DEPLOYMENT_ID" \
    --query 'deploymentInfo.status' \
    --output text)"
  ALARM_STATE="$(aws_cli cloudwatch describe-alarms \
    --alarm-names "$ALARM_NAME" \
    --query 'MetricAlarms[0].StateValue' \
    --output text)"

  printf 'attempt %02d: alarm=%s deployment=%s\n' "$attempt" "$ALARM_STATE" "$FINAL_STATUS"

  case "$FINAL_STATUS" in
    Failed|Stopped|Succeeded)
      break
      ;;
  esac
  sleep 5
done

PRIMARY_AFTER=""
WEIGHT_COUNT_AFTER=""
for _ in $(seq 1 30); do
  ALIAS_AFTER="$(get_alias_json)"
  PRIMARY_AFTER="$(printf '%s' "$ALIAS_AFTER" | python3 -c 'import json,sys; print(json.load(sys.stdin)["FunctionVersion"])')"
  WEIGHT_COUNT_AFTER="$(printf '%s' "$ALIAS_AFTER" | python3 -c 'import json,sys; print(len(json.load(sys.stdin).get("RoutingConfig", {}).get("AdditionalVersionWeights", {})))')"
  if [[ "$PRIMARY_AFTER" == "$PRIMARY_BEFORE" && "$WEIGHT_COUNT_AFTER" == "0" ]]; then
    break
  fi
  sleep 2
done

echo
echo "Rollback result:"
echo "  deployment status : $FINAL_STATUS"
echo "  alias before      : $PRIMARY_BEFORE"
echo "  alias after       : $PRIMARY_AFTER"
echo "  weighted targets  : $WEIGHT_COUNT_AFTER"

case "$FINAL_STATUS" in
  Failed|Stopped)
    if [[ "$PRIMARY_AFTER" == "$PRIMARY_BEFORE" && "$WEIGHT_COUNT_AFTER" == "0" ]]; then
      echo "CodeDeploy rollback confirmed."
      exit 0
    fi
    echo "CodeDeploy stopped the deployment, but alias restoration is still completing." >&2
    exit 1
    ;;
  Succeeded)
    echo "ERROR: the deployment completed before the alarm caused rollback." >&2
    exit 1
    ;;
  *)
    echo "ERROR: deployment did not reach a terminal state during the wait period." >&2
    exit 1
    ;;
esac
