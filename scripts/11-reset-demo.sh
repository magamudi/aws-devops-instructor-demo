#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"
require_stack

for output_key in AppErrorAlarmName DemoHealthAlarmName; do
  ALARM_NAME="$(stack_output "$output_key")"
  aws_cli cloudwatch set-alarm-state \
    --alarm-name "$ALARM_NAME" \
    --state-value OK \
    --state-reason 'Reset instructor demonstration' \
    >/dev/null 2>&1 || true
done

"$SCRIPT_DIR/06-reset-drift.sh" || true
rm -f "${TMPDIR:-/tmp}/demo-response.json" \
      "${TMPDIR:-/tmp}/demo-invoke-meta.json" \
      "${TMPDIR:-/tmp}/rollback-error-response.json" \
      "${TMPDIR:-/tmp}/rollback-error-meta.json"

KNOWN_GOOD="$(get_known_good_version 2>/dev/null || true)"
echo "Alarm states and drift were reset."
echo "Known-good was intentionally not changed: ${KNOWN_GOOD:-not initialized}."
echo "Deploy another canary with a unique release ID for the next rehearsal."
