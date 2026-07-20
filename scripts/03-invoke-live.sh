#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"
require_stack

COUNT="${1:-20}"
DELAY="${2:-0.5}"
FUNCTION="$(get_function_name)"
OUT="${TMPDIR:-/tmp}/demo-response.json"
META="${TMPDIR:-/tmp}/demo-invoke-meta.json"

[[ "$COUNT" =~ ^[1-9][0-9]*$ ]] || {
  echo "ERROR: count must be a positive integer." >&2
  exit 1
}

for i in $(seq 1 "$COUNT"); do
  aws_cli lambda invoke \
    --function-name "${FUNCTION}:${LIVE_ALIAS}" \
    --payload '{}' \
    --cli-binary-format raw-in-base64-out \
    "$OUT" >"$META"

  python3 - "$i" "$OUT" "$META" <<'PY'
import json
import sys

request_number, response_path, metadata_path = sys.argv[1:]
with open(metadata_path, encoding="utf-8") as stream:
    metadata = json.load(stream)
with open(response_path, encoding="utf-8") as stream:
    outer = json.load(stream)

if metadata.get("FunctionError"):
    print(f"request={request_number} function_error={metadata['FunctionError']} payload={outer}")
else:
    body = outer.get("body", "{}")
    body = json.loads(body) if isinstance(body, str) else body
    print(
        f"request={request_number} "
        f"app_version={body.get('app_version')} "
        f"lambda_version={body.get('lambda_version')}"
    )
PY

  sleep "$DELAY"
done
