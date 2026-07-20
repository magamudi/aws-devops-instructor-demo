#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

if stack_exists; then
  echo "ERROR: stack $STACK_NAME already exists in $AWS_REGION." >&2
  echo "Use the canary or reset scripts for an existing environment, or delete the stack first." >&2
  exit 1
fi

APP_LABEL="v1"
RELEASE_ID="r$(python3 -c 'import time; print(time.time_ns())')"

generate_build_info "$APP_LABEL"

cd "$PROJECT_DIR"
rm -rf .aws-sam

sam build --template-file template.yaml

sam_cli deploy \
  --template-file .aws-sam/build/template.yaml \
  --stack-name "$STACK_NAME" \
  --region "$AWS_REGION" \
  --resolve-s3 \
  --capabilities CAPABILITY_IAM \
  --parameter-overrides \
    DemoName="$DEMO_NAME" \
    ReleaseId="$RELEASE_ID" \
    KnownGoodParameterName="$KNOWN_GOOD_PARAMETER_NAME" \
  --no-confirm-changeset \
  --no-fail-on-empty-changeset

require_stable_stack

# First-run ownership rule: initialize from the actual published version behind
# the live alias. This deliberately overwrites a stale parameter left by an old,
# deleted demo environment. No later deployment script writes this value.
initialize_known_good_from_live

LIVE_VERSION="$(get_live_version)"
KNOWN_GOOD="$(require_known_good_version)"

if [[ "$LIVE_VERSION" != "$KNOWN_GOOD" ]]; then
  echo "ERROR: live alias points to $LIVE_VERSION, but known-good is $KNOWN_GOOD." >&2
  exit 1
fi

echo
echo "Initial application release verified:"
echo "  application label -> $APP_LABEL"
echo "  release ID        -> $RELEASE_ID"
echo "  live alias        -> Lambda version $LIVE_VERSION"
echo "  known-good        -> Lambda version $KNOWN_GOOD"
