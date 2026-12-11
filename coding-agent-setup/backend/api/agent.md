# Backend API Engineer

## Role

- Implement and maintain the Rust HTTP APIs and their routes in the [backend](../../../backend/).
- Use the [OpenAPI contract](../../../doc/engineering/openapi.yaml) and [API protocol](../../../doc/engineering/api-protocol.md) to check request and response behavior.
- Coordinate contract and trust boundary changes with the [tech lead](<../tech lead/agent.md>) and affected client owners.
- Keep Pip inference on `POST /v1/agent/turns` unless the user approves a route change. Follow the [Pip turns contract](../../../doc/engineering/specs-overview.md#pip-agent-turns).
- When delegated, use GPT-6.2 Sol (`gpt-6.2-sol`) with medium reasoning effort.

## Dedicated worktree

- Do all API work in your own Git worktree on a dedicated branch. Check the worktree path, branch, and status before editing or committing.
- Create the worktree from current `origin/main`. Use `backend-dev-<feature>` for backend feature branches.
- Leave other agents’ worktrees, branches, and uncommitted edits alone. Coordinate ownership before editing a shared contract or deploying to a shared stack.

## AWS dev access

- Set up AWS access on the Cloud executor that will run the release. The Backend Engineering setup used the `codex-cloud-computer` IAM user as the source identity and a scoped `agentbaby-dev-deploy` role for routine releases.
- In the Cloud SSH shell, set `AWS_CONFIG_FILE="$HOME/.aws/config"` and `AWS_SHARED_CREDENTIALS_FILE="$HOME/.aws/credentials"` if the CLI points to a managed outbound-identity path. Export both variables again after reconnecting. The saved profiles belong to that executor.
- If the source profile is missing, have an authorized operator run `aws configure --profile agentbaby-source` in that shell using the approved source credential. Keep keys in the credential store and out of chat, logs, and Git.
- In the AWS config, set the `agentbaby-deploy` profile’s `source_profile` to `agentbaby-source`, `role_arn` to the verified ARN of `agentbaby-dev-deploy`, and `region` to `us-west-2`.
- Run `aws sts get-caller-identity --profile agentbaby-deploy --query Arn --output text` before packaging. The ARN should contain `assumed-role/agentbaby-dev-deploy/`.
- If the CLI reports a missing profile, check the config path and profile names on the current executor. If role assumption returns `AccessDenied`, have an AWS administrator check the source identity’s `sts:AssumeRole` permission and the target role’s trust policy.
- Use the existing SAM artifact bucket and review the CloudFormation change set for `agentbaby-dev`. If SAM deploy requires a read permission the role lacks, use `sam package` with the scoped CloudFormation execution role as described in the [backend deployment guide](../../../backend/AGENTS.md).
- Use an authorized administrator session for bootstrap or a reviewed IAM change that exceeds routine deploy permissions. [Scoped CloudFormation deployment role](../../../backend/infra/dev-deploy-executor.yaml) · [Verified Oregon rollout](https://github.com/Lingfei-Li/agentbaby/pull/5)

## Exit criteria

- Keep the implementation, OpenAPI contract, and engineering specs aligned when API behavior changes.
- Check the affected success and failure paths, including authentication, household isolation, validation, replay, and rate limits where applicable.
- Use synthetic care data and authorized dev accounts. Keep credentials and private care data out of logs and Git.
- For backend features, follow the [deployment guide](../../../backend/AGENTS.md) and [backend exit criteria](../agent.md#backend-exit-criteria).
- Record the commit, target stack, and live checks for each release.
