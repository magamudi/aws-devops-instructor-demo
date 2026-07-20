#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"
require_stable_stack

APP="$(stack_resource_id ServerlessDeploymentApplication)"
GROUP="$(stack_resource_id DemoAppFunctionDeploymentGroup)"
ACTIVE="$(active_deployment_id "$APP" "$GROUP")"

if [[ -n "$ACTIVE" && "$ACTIVE" != "None" ]]; then
  echo "ERROR: deployment $ACTIVE is still active. Wait for CodeDeploy to finish before promoting." >&2
  exit 1
fi

LIVE_VERSION="$(get_live_version)"
WEIGHT_COUNT="$(alias_weight_count)"

if ! is_published_version "$LIVE_VERSION"; then
  echo "ERROR: live alias does not reference a published version: $LIVE_VERSION" >&2
  exit 1
fi

if [[ "$WEIGHT_COUNT" != "0" ]]; then
  echo "ERROR: live alias is still splitting traffic across versions." >&2
  exit 1
fi

CURRENT_KNOWN_GOOD="$(get_known_good_version 2>/dev/null || true)"

echo "Live version       : $LIVE_VERSION"
echo "Current known-good : ${CURRENT_KNOWN_GOOD:-not initialized}"

if [[ "$CURRENT_KNOWN_GOOD" == "$LIVE_VERSION" ]]; then
  echo "The live version is already approved. No Parameter Store write was performed."
  exit 0
fi

write_known_good_version \
  "$LIVE_VERSION" \
  "Known-good Lambda version explicitly promoted by 09-release-current-version.sh"

UPDATED="$(require_known_good_version)"
if [[ "$UPDATED" != "$LIVE_VERSION" ]]; then
  echo "ERROR: release promotion verification failed." >&2
  exit 1
fi

echo "Release promoted successfully. Known-good version is now $UPDATED."
