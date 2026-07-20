# AWS DevOps Instructor Demo Runbook

## 1. Set the deployment context

```bash
unset AWS_PROFILE AWS_DEFAULT_PROFILE
export AWS_REGION=us-east-1
export STACK_NAME=aws-devops-instructor-demo
export DEMO_NAME=aws-devops-instructor-demo
export LIVE_ALIAS=live
export KNOWN_GOOD_PARAMETER_NAME=/instructor-demo/aws-devops-instructor-demo/known-good-version
chmod +x scripts/*.sh
```

Use a profile when needed:

```bash
export AWS_PROFILE=my-profile
```

## 2. Validate prerequisites

```bash
./scripts/00-check-prerequisites.sh
```

## 3. Deploy Version 1 from zero

```bash
./scripts/01-deploy-v1.sh
```

Expected result:

```text
live alias -> first published Lambda version
known-good -> same Lambda version
```

The first deployment creates or overwrites the known-good parameter using the actual alias version. CloudFormation does not own the parameter value.

## 4. Verify resources and application response

```bash
./scripts/02-verify-resources.sh
./scripts/03-invoke-live.sh 3 0
```

## 5. Test CloudFormation drift

```bash
./scripts/04-create-drift.sh
./scripts/05-detect-drift.sh
./scripts/06-reset-drift.sh
```

## 6. Test a successful canary

Terminal 1:

```bash
./scripts/07-deploy-v2-canary.sh v2
```

Terminal 2 while the deployment is running:

```bash
./scripts/03-invoke-live.sh 60 0.5
```

Expected result:

```text
live alias -> new version
known-good -> previous approved version
```

The canary deployment must not modify the SSM value.

## 7. Test operational self-healing

Run this after a successful but unpromoted canary:

```bash
./scripts/10-trigger-self-heal.sh
./scripts/03-invoke-live.sh 3 0
```

Expected result:

```text
live alias -> known-good version
known-good -> unchanged
```

## 8. Deploy and promote a release

```bash
./scripts/07-deploy-v2-canary.sh v2
./scripts/09-release-current-version.sh
./scripts/02-verify-resources.sh
```

The promotion script is the only writer after initial deployment.

## 9. Test CodeDeploy rollback with real Lambda errors

Terminal 1:

```bash
EXPECT_ROLLBACK=1 ./scripts/07-deploy-v2-canary.sh v3
```

Terminal 2 while the canary is active:

```bash
./scripts/08-trigger-codedeploy-rollback.sh
```

The trigger script sends `{"force_error":true}` to the `live` alias. The resulting Lambda Errors metric should put the application error alarm into `ALARM`, causing CodeDeploy to stop and roll back the deployment.

Expected result:

```text
CodeDeploy status -> Failed or Stopped
alias primary      -> previous version
weighted targets   -> 0
known-good         -> unchanged
```

## 10. Reset for another rehearsal

```bash
./scripts/11-reset-demo.sh
```

This resets alarm states and drift. It does not change known-good.

## 11. Delete the environment

```bash
sam delete \
  --stack-name "$STACK_NAME" \
  --region "$AWS_REGION" \
  --no-prompts

aws ssm delete-parameter \
  --name "$KNOWN_GOOD_PARAMETER_NAME" \
  --region "$AWS_REGION" \
  2>/dev/null || true

rm -rf .aws-sam
```

# AWS Console Navigation

Use **US East (N. Virginia) / us-east-1** unless you override the region.

## CloudFormation

CloudFormation → Stacks → `aws-devops-instructor-demo` → Resources, Events, Template, Outputs.

For drift:

CloudFormation → Stack actions → Detect drift → View drift results → `DemoSecurityGroup`.

## Lambda

Lambda → Functions → `aws-devops-instructor-demo-app` → Aliases → `live`.

During a canary, inspect the primary version and additional weighted version.

## CodeDeploy

CodeDeploy → Applications → open the application printed by `02-verify-resources.sh` → Deployment group → Deployments.

## CloudWatch

CloudWatch → Alarms → `aws-devops-instructor-demo-alias-errors`.

CloudWatch → Alarms → `aws-devops-instructor-demo-health-alarm`.

CloudWatch → Log groups → `/aws/lambda/aws-devops-instructor-demo-app`.

CloudWatch → Log groups → `/aws/lambda/aws-devops-instructor-demo-remediation`.

## EventBridge

EventBridge → Rules → default event bus → `aws-devops-instructor-demo-alarm-to-remediation`.

## Parameter Store

Systems Manager → Parameter Store → `/instructor-demo/aws-devops-instructor-demo/known-good-version`.

Confirm that canary and rollback scripts do not update the parameter version. Only the initial deployment and an explicit release promotion should create a new parameter version.
