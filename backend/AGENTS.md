# Backend deployment

- Follow the [backend exit criteria](../coding-agent-setup/backend/agent.md#backend-exit-criteria) for every backend feature.

## Before deployment

- Before every CloudFormation deployment, pull the latest `origin/main` into your dedicated worktree. Reconcile the release with any backend changes and rebuild affected artifacts.

- Use `agentbaby-deploy` for routine dev releases. Verify the assumed role with `aws sts get-caller-identity --profile agentbaby-deploy`.
- In Cloud SSH, use the home-directory AWS config and credentials if the shell points at a managed outbound identity path. Set `AWS_CONFIG_FILE="$HOME/.aws/config"` and `AWS_SHARED_CREDENTIALS_FILE="$HOME/.aws/credentials"`.
- Keep access keys, session tokens, and sign-in codes out of logs and Git.
- Check the live stack name, region, outputs, and parameters before packaging. Use `agentbaby-dev` for the Oregon replacement and `agentbaby-prod` for production. Confirm the active endpoint before changing client configuration. [Infrastructure naming and cutover](../doc/engineering/specs-infrastructure-naming.md)
- Package to the existing SAM artifact bucket under the `agentbaby-dev/` prefix. Preserve content parameters on routine releases. During bucket recreation, verify the digest and record the new version ID.
- Compare the release with the deployed template early. Flag IAM policy changes, DynamoDB indexes, and other infrastructure changes before the release.

## Change sets and access

- Use `backend/template.yaml` as the infrastructure source of truth. Review the CloudFormation change set before executing it.
- If SAM deploy needs an unavailable read permission such as `cloudformation:GetTemplateSummary`, use `sam package` and CloudFormation change sets under the same role.
- If the change set modifies IAM, identify the exact runtime role and actions. Arrange an authorized administrator session before rollout when the deploy role lacks those permissions.
- Apply reviewed IAM changes through CloudFormation. Keep IAM policy writes out of the routine deploy role.
- Check for resource replacement, especially for Cognito, DynamoDB, and S3. Resolve unexpected replacements before execution.

## Verification

- Wait for CloudFormation to finish. Wait separately for any new DynamoDB index to reach `ACTIVE`.
- For index changes, test reads of existing and newly written records. Use synthetic data and verified Cognito access tokens for protected routes.
- Recheck public endpoints and cross-account access denial. Record the deployed commit, stack status, and smoke-test results.
