#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"
require_stack

SG="$(stack_output DemoSecurityGroupId)"
aws_cli ec2 revoke-security-group-ingress \
  --group-id "$SG" \
  --ip-permissions '[{"IpProtocol":"tcp","FromPort":22,"ToPort":22,"IpRanges":[{"CidrIp":"203.0.113.0/24"}]}]' \
  >/dev/null 2>&1 || true

echo "Manual drift removed from $SG."
