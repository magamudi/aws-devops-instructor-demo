#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

for command in aws sam python3; do
  command -v "$command" >/dev/null 2>&1 || {
    echo "ERROR: missing required command: $command" >&2
    exit 1
  }
done

printf '\nTool versions\n-------------\n'
aws --version
sam --version
python3 --version

printf '\nDeployment context\n------------------\n'
print_context

printf '\nAWS identity\n------------\n'
aws_cli sts get-caller-identity

printf '\nTemplate validation\n-------------------\n'
cd "$PROJECT_DIR"
sam validate --template-file template.yaml

printf '\nOwnership check\n---------------\n'
echo "The SAM template references the known-good parameter by name but does not manage its value."
echo "01-deploy-v1.sh initializes it once; 09-release-current-version.sh is the only later writer."

echo
echo "Prerequisites look good."
