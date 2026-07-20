# AWS Serverless Canary Deployment and Automated Self-Healing Demo

## Overview

This project demonstrates a production-style AWS serverless delivery and operations workflow using AWS SAM, AWS CloudFormation, AWS Lambda, AWS CodeDeploy, Amazon CloudWatch, Amazon EventBridge, and AWS Systems Manager Parameter Store.

The demonstration covers:

1. Infrastructure as Code with AWS SAM and CloudFormation
2. Environment and prerequisite validation
3. Immutable Lambda versions and a `live` alias
4. Progressive canary deployments with CodeDeploy
5. Automatic deployment rollback after real Lambda application errors
6. CloudFormation drift creation, detection, and recovery
7. Separation of deployment from release approval
8. Known-good version management with Parameter Store
9. Event-driven operational self-healing

---

## Architecture

### Canary deployment

```text
Developer
    │
    ▼
AWS SAM Deploy
    │
    ▼
AWS CloudFormation
    │
    ▼
Publish Immutable Lambda Version
    │
    ▼
AWS CodeDeploy
    │
    ▼
10% Traffic → 100% Traffic
    │
    ▼
Lambda Alias: live
```

### Deployment-time rollback

```text
Intentional Lambda Application Errors
                 │
                 ▼
AWS/Lambda Errors Metric for live Alias
                 │
                 ▼
CloudWatch Application Error Alarm
                 │
                 ▼
AWS CodeDeploy
                 │
                 ▼
Stop Deployment and Restore Previous Version
```

### Operational self-healing

```text
Operational Health Alarm
          │
          ▼
Amazon EventBridge
          │
          ▼
Remediation Lambda
          │
          ▼
Read Approved Version from SSM
          │
          ▼
Update live Alias
          │
          ▼
Application Restored
```

---

## AWS Services Used

- AWS Serverless Application Model
- AWS CloudFormation
- AWS Lambda
- AWS CodeDeploy
- Amazon CloudWatch
- Amazon EventBridge
- AWS Systems Manager Parameter Store
- AWS Identity and Access Management
- Amazon VPC and security groups for the drift demonstration

---

## Project Structure

```text
aws-devops-instructor-demo/
│
├── events/
│
├── scripts/
│   ├── 00-check-prerequisites.sh
│   ├── 01-deploy-v1.sh
│   ├── 02-verify-resources.sh
│   ├── 03-invoke-live.sh
│   ├── 04-create-drift.sh
│   ├── 05-detect-drift.sh
│   ├── 06-reset-drift.sh
│   ├── 07-deploy-v2-canary.sh
│   ├── 08-trigger-codedeploy-rollback.sh
│   ├── 09-release-current-version.sh
│   ├── 10-trigger-self-heal.sh
│   ├── 11-reset-demo.sh
│   └── common.sh
│
├── src/
│   ├── app/
│   │   ├── app.py
│   │   └── build_info.py
│   └── remediation/
│       └── remediate.py
│
├── README.md
├── RUNBOOK.md
└── template.yaml
```

---

## Known-Good Version Ownership

The known-good Lambda version is operational release state, not infrastructure configuration.

The SAM template therefore references the SSM parameter by name but does not create or update its value.

```text
Fresh deployment
    │
    ▼
01-deploy-v1.sh reads the live alias
    │
    ▼
The actual published Lambda version is written to SSM

Later canary deployments
    │
    ▼
No SSM write occurs

Explicit release approval
    │
    ▼
09-release-current-version.sh promotes the live version
```

### Writer rules

| Component | May write the known-good parameter? |
|---|---:|
| `01-deploy-v1.sh` | Yes, once for a fresh environment |
| `07-deploy-v2-canary.sh` | No |
| `08-trigger-codedeploy-rollback.sh` | No |
| `09-release-current-version.sh` | Yes, only after explicit promotion |
| `10-trigger-self-heal.sh` | No |
| Remediation Lambda | No; read only |
| CloudFormation | No |

A fresh deployment intentionally overwrites a stale parameter left by an older deleted demo environment. After that initialization, only the release-promotion script changes the value.

---

## Prerequisites

Install and configure:

- AWS CLI
- AWS SAM CLI
- Python 3
- Bash
- An AWS account
- AWS credentials with permissions to deploy and manage the demo resources

Default configuration:

```text
Region              : us-east-1
Stack               : aws-devops-instructor-demo
Demo prefix         : aws-devops-instructor-demo
Live alias          : live
Known-good parameter: /instructor-demo/aws-devops-instructor-demo/known-good-version
```

Override values through environment variables:

```bash
export AWS_REGION=us-east-1
export STACK_NAME=aws-devops-instructor-demo
export DEMO_NAME=aws-devops-instructor-demo
export LIVE_ALIAS=live
export KNOWN_GOOD_PARAMETER_NAME=/instructor-demo/aws-devops-instructor-demo/known-good-version
```

An optional named AWS profile is supported:

```bash
export AWS_PROFILE=my-profile
```

---

## Script Reference

| Script | Purpose |
|---|---|
| `00-check-prerequisites.sh` | Validates tools, credentials, deployment context, and the SAM template. |
| `01-deploy-v1.sh` | Creates a fresh stack and initializes the known-good parameter from the actual `live` alias version. |
| `02-verify-resources.sh` | Verifies CloudFormation resources, CodeDeploy settings, the Lambda alias, and the known-good parameter. |
| `03-invoke-live.sh` | Sends normal requests through the `live` alias and displays the application and Lambda versions. |
| `04-create-drift.sh` | Adds a manual security-group rule to create CloudFormation drift. |
| `05-detect-drift.sh` | Runs stack drift detection and reports drifted resources. |
| `06-reset-drift.sh` | Removes the manual security-group rule. |
| `07-deploy-v2-canary.sh` | Publishes a new Lambda version and performs a five-minute CodeDeploy canary without changing known-good. |
| `08-trigger-codedeploy-rollback.sh` | Invokes the application with a deliberate failure payload during an active canary, creating real Lambda errors and triggering rollback. |
| `09-release-current-version.sh` | Explicitly promotes the stable `live` version to known-good. |
| `10-trigger-self-heal.sh` | Triggers the operational health alarm so EventBridge and the remediation Lambda restore known-good. |
| `11-reset-demo.sh` | Resets alarm states and drift without modifying known-good. |
| `common.sh` | Shared configuration, AWS wrappers, validation, alias, and Parameter Store helpers. |

---

## End-to-End Demonstration

### 1. Validate the environment

```bash
chmod +x scripts/*.sh
./scripts/00-check-prerequisites.sh
```

### 2. Deploy Version 1 from a clean environment

```bash
./scripts/01-deploy-v1.sh
```

Expected state:

```text
live alias = Lambda version 1
known-good = Lambda version 1
```

The actual version number is assigned by Lambda. The script reads that version from the alias and initializes Parameter Store with it.

### 3. Verify resources

```bash
./scripts/02-verify-resources.sh
```

### 4. Invoke the live application

```bash
./scripts/03-invoke-live.sh 20 0.5
```

Example output:

```text
request=1 app_version=v1 lambda_version=1
```

---

## CloudFormation Drift Demonstration

```bash
./scripts/04-create-drift.sh
./scripts/05-detect-drift.sh
./scripts/06-reset-drift.sh
```

The drift is a manually added SSH rule on the demo security group.

---

## Successful Canary Deployment

Terminal 1:

```bash
./scripts/07-deploy-v2-canary.sh
```

Terminal 2, while the canary is running:

```bash
./scripts/03-invoke-live.sh 60 0.5
```

Expected state after success:

```text
live alias = new Lambda version
known-good = previous approved version
```

The canary script verifies that the known-good parameter did not change.

---

## CodeDeploy Rollback Demonstration

The application supports a controlled test payload:

```json
{"force_error": true}
```

That payload raises a real Lambda exception. The rollback script invokes the `live` alias several times with that payload, waits for the `AWS/Lambda Errors` metric to move the application error alarm into `ALARM`, and then verifies that CodeDeploy restores the previous alias version.

### Terminal 1

Use `EXPECT_ROLLBACK=1` so the canary wrapper treats the deliberate rollback as an expected test result:

```bash
EXPECT_ROLLBACK=1 ./scripts/07-deploy-v2-canary.sh v2
```

### Terminal 2

Run while CodeDeploy is actively shifting traffic:

```bash
./scripts/08-trigger-codedeploy-rollback.sh
```

Optional error count:

```bash
./scripts/08-trigger-codedeploy-rollback.sh 8
```

Expected flow:

```text
Deliberate Lambda exceptions
          │
          ▼
CloudWatch application error alarm = ALARM
          │
          ▼
CodeDeploy deployment = Failed or Stopped
          │
          ▼
Alias primary version = previous version
Weighted targets = 0
```

The script does not update Parameter Store.

---

## Release Approval

After a successful canary has been observed and accepted:

```bash
./scripts/09-release-current-version.sh
```

The script refuses to promote while CodeDeploy is active or while the alias is splitting traffic.

Expected state:

```text
live alias = current version
known-good = current version
```

Running the release script again when both values already match performs no Parameter Store write.

---

## Operational Self-Healing Demonstration

To demonstrate self-healing, deploy a successful canary but do not promote it.

Example starting state:

```text
live alias = version 3
known-good = version 2
```

Trigger remediation:

```bash
./scripts/10-trigger-self-heal.sh
```

Expected result:

```text
live alias = version 2
known-good = version 2
```

The remediation Lambda validates that the parameter contains a numeric published Lambda version. It reads the value and updates the alias, but it never writes to Parameter Store.

---

## Deployment Rollback vs. Operational Self-Healing

| Item | Deployment rollback | Operational self-healing |
|---|---|---|
| Trigger | Real Lambda application errors | Controlled operational health alarm |
| Controller | AWS CodeDeploy | EventBridge and remediation Lambda |
| Timing | During an active deployment | After deployment during normal operation |
| Recovery target | Previous deployment version | Explicitly approved known-good version |
| Reads SSM | No | Yes |
| Writes SSM | No | No |

---

## Versioning Strategy

### Application label

Human-readable label embedded in the application response:

```text
v1
v2
v3
```

### Release ID

Unique alphanumeric value generated for each SAM deployment:

```text
r1784574712166422000
```

It is passed to `AutoPublishCodeSha256` so SAM publishes a new immutable Lambda version.

### Known-good version

Numeric Lambda version explicitly approved for operational recovery:

```text
1
2
3
```

---

## Reset the Demonstration

```bash
./scripts/11-reset-demo.sh
```

This resets both alarm states, removes the drift rule, and deletes local temporary response files. It intentionally leaves the known-good parameter unchanged.

---

## Delete and Rebuild Everything

The SSM parameter is intentionally managed outside CloudFormation, so delete it separately after deleting the SAM stack.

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

Then rebuild:

```bash
./scripts/01-deploy-v1.sh
```

Even when an old parameter remains, `01-deploy-v1.sh` treats a missing stack as a fresh environment and overwrites that stale parameter with the new alias version.

---

## Recommended Demonstration Sequence

```bash
./scripts/00-check-prerequisites.sh
./scripts/01-deploy-v1.sh
./scripts/02-verify-resources.sh
./scripts/03-invoke-live.sh 3 0

./scripts/04-create-drift.sh
./scripts/05-detect-drift.sh
./scripts/06-reset-drift.sh

# Successful canary; do not promote yet.
./scripts/07-deploy-v2-canary.sh v2

# Demonstrate operational restoration to the still-approved v1.
./scripts/10-trigger-self-heal.sh

# Deploy v2 again and explicitly approve it.
./scripts/07-deploy-v2-canary.sh v2
./scripts/09-release-current-version.sh

# Start another canary and deliberately roll it back.
# Terminal 1:
EXPECT_ROLLBACK=1 ./scripts/07-deploy-v2-canary.sh v3

# Terminal 2 during the active canary:
./scripts/08-trigger-codedeploy-rollback.sh

./scripts/02-verify-resources.sh
./scripts/11-reset-demo.sh
```

---

## Key Design Principles

- **Infrastructure as Code:** AWS resources are reproducible and version-controlled.
- **Immutable releases:** Every deployment publishes a new Lambda version.
- **Progressive delivery:** CodeDeploy shifts traffic gradually.
- **Real failure testing:** The rollback demonstration generates actual Lambda exceptions.
- **Release-state ownership:** CloudFormation does not overwrite known-good.
- **Explicit promotion:** A deployment becomes a recovery target only after approval.
- **Event-driven remediation:** CloudWatch and EventBridge initiate recovery.
- **Read-only remediation:** The remediation Lambda reads but does not mutate release state.
- **Repeatability:** Scripts automate deployment, verification, testing, recovery, and reset.
