#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"
require_stable_stack

printf '\nStack status\n------------\n'
stack_status

printf '\nCloudFormation resources\n------------------------\n'
aws_cli cloudformation list-stack-resources \
  --stack-name "$STACK_NAME" \
  --query 'StackResourceSummaries[*].[LogicalResourceId,ResourceType,ResourceStatus]' \
  --output table

APP="$(stack_resource_id ServerlessDeploymentApplication)"
GROUP="$(stack_resource_id DemoAppFunctionDeploymentGroup)"
FUNCTION="$(get_function_name)"
PARAMETER="$(get_parameter_name)"

printf '\nCodeDeploy\n----------\nApplication     : %s\nDeployment group: %s\n' "$APP" "$GROUP"
aws_cli deploy get-deployment-group \
  --application-name "$APP" \
  --deployment-group-name "$GROUP" \
  --query 'deploymentGroupInfo.[deploymentConfigName,autoRollbackConfiguration,alarmConfiguration]' \
  --output json

printf '\nLambda alias\n------------\n'
aws_cli lambda get-alias \
  --function-name "$FUNCTION" \
  --name "$LIVE_ALIAS"

printf '\nKnown-good parameter\n--------------------\n'
KNOWN_GOOD="$(require_known_good_version)"
aws_cli ssm get-parameter --name "$PARAMETER"
echo "Validated known-good version: $KNOWN_GOOD"
echo "Ownership: initialized by 01-deploy-v1.sh; later updates only by 09-release-current-version.sh."
