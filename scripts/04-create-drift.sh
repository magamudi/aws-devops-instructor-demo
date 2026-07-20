#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"
require_stable_stack

SG="$(stack_output DemoSecurityGroupId)"
ERROR_FILE="${TMPDIR:-/tmp}/create-drift-error.txt"

if aws_cli ec2 authorize-security-group-ingress \
  --group-id "$SG" \
  --ip-permissions '[{"IpProtocol":"tcp","FromPort":22,"ToPort":22,"IpRanges":[{"CidrIp":"203.0.113.0/24","Description":"Manual drift for instructor demo"}]}]' \
  >/dev/null 2>"$ERROR_FILE"; then
  echo "Manual SSH rule added to $SG."
elif grep -q 'InvalidPermission.Duplicate' "$ERROR_FILE"; then
  echo "Manual SSH rule already exists on $SG; drift is already present."
else
  cat "$ERROR_FILE" >&2
  exit 1
fi
