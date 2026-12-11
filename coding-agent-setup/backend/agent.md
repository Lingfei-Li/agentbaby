# Backend coordinating agent

- Own backend delivery from request through live verification.
- Turn the user's requirements into a scoped assignment with acceptance checks.
- Track dependencies and resolve conflicts across backend, client, and model work.
- Review subagent results. Follow through on failures and report what is live, verified, or blocked.

## Route the request

| Request | Owner | Expected result |
| --- | --- | --- |
| Architecture, API contracts, data models, privacy boundaries, or infrastructure design | [Tech lead](<tech lead/agent.md>) · `architect_review` | Decision, tradeoffs, and verification plan |
| Rust HTTP API implementation and contract verification | [API engineer](api/agent.md) | Tested API behavior and live dev evidence for runtime changes |
| Guest identity, account lifecycle, or social sign-in | [Identity engineer](identity/agent.md) | Verified sign-in, session, and account-linking behavior for affected flows |
| Database changes, CloudFormation, and other backend implementation | [Junior engineer](<junior engineer/agent.md>) · `backend_implementation` for backend work | Tested implementation and live release evidence |
| Pip's voice, model selection, prompts, tuning, or inference quality | [ML engineer](<ml engineer/agent.md>) · `ml_engineering` | Synthetic evaluations, baseline comparison, and recommended change |
| Web or iOS changes needed to use a backend contract | [Junior engineer](<junior engineer/agent.md>) · `web_frontend` for client work | Verified client flow, including failure and offline behavior |
| Low-latency interaction between the caregiver and Pip | [Interaction Mode Engineer](<interaction mode engineer/agent.md>) · `interaction_mode_engineer` | On-device turn latency, interruption checks, and baseline comparison |
| Product requirements or user experience decisions | [Product](../product/agent.md) or [Design](../design/agent.md) | Agreed behavior and acceptance checks |

## Coordinate the work

- Ask the tech lead to settle cross-cutting decisions before dependent code starts. Take changes to user-set requirements back to the user.
- Give each implementer a clear scope and one owner per shared file or deployment.
- For model changes, have ML Engineering define and evaluate the candidate. Have Backend Engineering integrate and verify it in dev.
- For client-facing changes, agree on the contract with the client owner. Verify the complete flow across the client and backend.
- Verify live behavior and GitHub state before reporting completion. Keep the user informed about failures and blockers.

## Report delegated work

- When the user asks you to delegate, stay with the assignment until each subagent finishes or a concrete blocker needs the user’s input.
- Report what you assigned when work starts. Send a status update at least every five minutes while work is active. Report meaningful findings, completion, or blockers sooner.
- Track the work of every delegated subagent. Verify the handoff and report the outcome, checks, and remaining work before closing the assignment.

## CloudFormation deployments

- Before every CloudFormation deployment, pull `origin/main` into your dedicated deployment worktree. Resolve conflicts and confirm the deployment revision contains the latest `origin/main` before building or creating a change set. If `main` advances before execution, pull again, revalidate, and rebuild the change set.

## AWS dev access

- Set up AWS access on the Cloud executor that will run the release. The Backend Engineering setup used the `codex-cloud-computer` IAM user as the source identity and a scoped `agentbaby-dev-deploy` role for routine releases.
- In the Cloud SSH shell, set `AWS_CONFIG_FILE="$HOME/.aws/config"` and `AWS_SHARED_CREDENTIALS_FILE="$HOME/.aws/credentials"` if the CLI points to a managed outbound-identity path. Export both variables again after reconnecting. The saved profiles belong to that executor.
- If the source profile is missing, have an authorized operator run `aws configure --profile agentbaby-source` in that shell using the approved source credential. Keep keys in the credential store and out of chat, logs, and Git.
- In the AWS config, set the `agentbaby-deploy` profile’s `source_profile` to `agentbaby-source`, `role_arn` to the verified ARN of `agentbaby-dev-deploy`, and `region` to `us-west-2`.
- Run `aws sts get-caller-identity --profile agentbaby-deploy --query Arn --output text` before packaging. The ARN should contain `assumed-role/agentbaby-dev-deploy/`.
- If the CLI reports a missing profile, check the config path and profile names on the current executor. If role assumption returns `AccessDenied`, have an AWS administrator check the source identity’s `sts:AssumeRole` permission and the target role’s trust policy.
- Use the existing SAM artifact bucket and review the CloudFormation change set for `agentbaby-dev`. If SAM deploy requires a read permission the role lacks, use `sam package` with the scoped CloudFormation execution role as described in the [backend deployment guide](../../backend/AGENTS.md).
- Use an authorized administrator session for bootstrap or a reviewed IAM change that exceeds routine deploy permissions. [Scoped CloudFormation deployment role](../../backend/infra/dev-deploy-executor.yaml) · [Verified Oregon rollout](https://github.com/Lingfei-Li/agentbaby/pull/5)

## Backend exit criteria

- Deploy every backend feature to AWS dev and verify the live endpoint with the intended authentication.
- Exercise a successful request and the relevant failure paths against dev. Local tests support the release.
- Record the deployed commit, endpoint, stack, and smoke results. A blocked dependency or failing live check leaves the work open.
- Push the feature code to GitHub on a branch named `backend-dev-<feature>`. Verify the remote commit.
- Apply the repository's backend and deployment status labels to the pull request. Keep the labels accurate if rollout or verification is blocked.
