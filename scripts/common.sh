#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

export AWS_REGION="${AWS_REGION:-us-east-1}"
export AWS_DEFAULT_REGION="$AWS_REGION"
export STACK_NAME="${STACK_NAME:-aws-devops-instructor-demo}"
export DEMO_NAME="${DEMO_NAME:-aws-devops-instructor-demo}"
export LIVE_ALIAS="${LIVE_ALIAS:-live}"
export KNOWN_GOOD_PARAMETER_NAME="${KNOWN_GOOD_PARAMETER_NAME:-/instructor-demo/${DEMO_NAME}/known-good-version}"

PROFILE_NAME="${AWS_PROFILE:-}"
if [[ -n "$PROFILE_NAME" ]]; then
  export AWS_PROFILE="$PROFILE_NAME"
else
  unset AWS_PROFILE
fi

aws_cli() {
  if [[ -n "$PROFILE_NAME" ]]; then
    aws --region "$AWS_REGION" --profile "$PROFILE_NAME" "$@"
  else
    aws --region "$AWS_REGION" "$@"
  fi
}

sam_cli() {
  local command="$1"
  shift
  if [[ -n "$PROFILE_NAME" ]]; then
    sam "$command" --profile "$PROFILE_NAME" "$@"
  else
    sam "$command" "$@"
  fi
}

stack_exists() {
  aws_cli cloudformation describe-stacks --stack-name "$STACK_NAME" >/dev/null 2>&1
}

stack_status() {
  aws_cli cloudformation describe-stacks \
    --stack-name "$STACK_NAME" \
    --query 'Stacks[0].StackStatus' \
    --output text
}

stack_output() {
  aws_cli cloudformation describe-stacks \
    --stack-name "$STACK_NAME" \
    --query "Stacks[0].Outputs[?OutputKey=='$1'].OutputValue | [0]" \
    --output text
}

stack_resource_id() {
  aws_cli cloudformation describe-stack-resource \
    --stack-name "$STACK_NAME" \
    --logical-resource-id "$1" \
    --query 'StackResourceDetail.PhysicalResourceId' \
    --output text
}

parameter_path() {
  printf '%s\n' "$KNOWN_GOOD_PARAMETER_NAME"
}

require_stack() {
  stack_exists || {
    echo "ERROR: stack '$STACK_NAME' does not exist. Run ./scripts/01-deploy-v1.sh first." >&2
    exit 1
  }
}

require_stable_stack() {
  require_stack
  local status
  status="$(stack_status)"
  case "$status" in
    CREATE_COMPLETE|UPDATE_COMPLETE|UPDATE_ROLLBACK_COMPLETE)
      ;;
    *)
      echo "ERROR: stack is not stable: $status" >&2
      exit 1
      ;;
  esac
}

print_context() {
  echo "Region              : $AWS_REGION"
  echo "Profile             : ${PROFILE_NAME:-default credential chain}"
  echo "Stack               : $STACK_NAME"
  echo "Demo prefix         : $DEMO_NAME"
  echo "Live alias          : $LIVE_ALIAS"
  echo "Known-good parameter: $KNOWN_GOOD_PARAMETER_NAME"
}

generate_build_info() {
  local label="$1"
  python3 - "$PROJECT_DIR/src/app/build_info.py" "$label" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
label = sys.argv[2]
path.write_text(
    '"""Generated build metadata."""\nAPP_BUILD_LABEL = ' + repr(label) + '\n',
    encoding='utf-8',
)
print(f"Generated {path} with APP_BUILD_LABEL={label}")
PY
}

get_function_name() {
  stack_output DemoAppFunctionName
}

get_parameter_name() {
  local value
  value="$(stack_output KnownGoodVersionParameterName 2>/dev/null || true)"
  if [[ -n "$value" && "$value" != "None" ]]; then
    printf '%s\n' "$value"
  else
    parameter_path
  fi
}

get_alias_json() {
  aws_cli lambda get-alias \
    --function-name "$(get_function_name)" \
    --name "$LIVE_ALIAS"
}

get_live_version() {
  aws_cli lambda get-alias \
    --function-name "$(get_function_name)" \
    --name "$LIVE_ALIAS" \
    --query 'FunctionVersion' \
    --output text
}

alias_weight_count() {
  get_alias_json | python3 -c '
import json
import sys
alias = json.load(sys.stdin)
weights = alias.get("RoutingConfig", {}).get("AdditionalVersionWeights", {})
print(len(weights))
'
}

is_published_version() {
  [[ "${1:-}" =~ ^[1-9][0-9]*$ ]]
}

get_known_good_version() {
  aws_cli ssm get-parameter \
    --name "$(get_parameter_name)" \
    --query 'Parameter.Value' \
    --output text 2>/dev/null
}

require_known_good_version() {
  local value
  value="$(get_known_good_version 2>/dev/null || true)"
  if ! is_published_version "$value"; then
    echo "ERROR: known-good parameter is missing or invalid: ${value:-not found}" >&2
    echo "Run ./scripts/01-deploy-v1.sh for a fresh environment or explicitly promote a release." >&2
    exit 1
  fi
  printf '%s\n' "$value"
}

write_known_good_version() {
  local version="$1"
  local description="${2:-Known-good Lambda version used by automated remediation}"

  if ! is_published_version "$version"; then
    echo "ERROR: refusing to write invalid Lambda version '$version' to Parameter Store." >&2
    exit 1
  fi

  aws_cli ssm put-parameter \
    --name "$(get_parameter_name)" \
    --description "$description" \
    --type String \
    --value "$version" \
    --overwrite \
    >/dev/null
}

initialize_known_good_from_live() {
  local live_version
  live_version="$(get_live_version)"
  if ! is_published_version "$live_version"; then
    echo "ERROR: live alias does not reference a published Lambda version: $live_version" >&2
    exit 1
  fi

  write_known_good_version \
    "$live_version" \
    "Known-good Lambda version initialized from the live alias on first deployment"

  echo "Initialized known-good version from live alias: $live_version"
}

active_deployment_id() {
  local app="$1"
  local group="$2"
  aws_cli deploy list-deployments \
    --application-name "$app" \
    --deployment-group-name "$group" \
    --include-only-statuses Created Queued InProgress Baking Ready \
    --query 'deployments[0]' \
    --output text 2>/dev/null || true
}
