#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"
require_stable_stack

FUNCTION="$(get_function_name)"
PARAMETER="$(get_parameter_name)"
ALARM="$(stack_output DemoHealthAlarmName)"
GOOD="$(require_known_good_version)"
BEFORE="$(get_live_version)"
WEIGHT_COUNT="$(alias_weight_count)"

if [[ "$WEIGHT_COUNT" != "0" ]]; then
  echo "ERROR: live alias is still splitting traffic. Wait for CodeDeploy to finish." >&2
  exit 1
fi

if [[ "$BEFORE" == "$GOOD" ]]; then
  echo "ERROR: alias already points to known-good version $GOOD." >&2
  echo "Deploy an unpromoted canary first, then run this script." >&2
  exit 1
fi

echo "Before     : $BEFORE"
echo "Known-good: $GOOD"
echo "Parameter : $PARAMETER"

aws_cli cloudwatch set-alarm-state \
  --alarm-name "$ALARM" \
  --state-value OK \
  --state-reason 'Prepare self-healing demonstration' \
  >/dev/null
sleep 3

aws_cli cloudwatch set-alarm-state \
  --alarm-name "$ALARM" \
  --state-value ALARM \
  --state-reason 'Simulated operational health failure' \
  >/dev/null

for i in $(seq 1 30); do
  CURRENT="$(get_live_version)"
  echo "attempt $i: live -> $CURRENT"
  if [[ "$CURRENT" == "$GOOD" ]]; then
    AFTER_GOOD="$(require_known_good_version)"
    if [[ "$AFTER_GOOD" != "$GOOD" ]]; then
      echo "ERROR: self-healing unexpectedly changed the known-good parameter." >&2
      exit 1
    fi
    aws_cli logs tail "/aws/lambda/${DEMO_NAME}-remediation" --since 10m || true
    echo "Self-heal succeeded. The parameter remained unchanged at version $GOOD."
    exit 0
  fi
  sleep 2
done

echo "ERROR: self-heal did not complete in 60 seconds." >&2
exit 1
