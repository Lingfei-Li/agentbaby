# AgentBaby AWS infrastructure names

## Names

| Component | Name |
| --- | --- |
| Application stack | `agentbaby-dev` or `agentbaby-prod` |
| HTTP API | `<stack>-api` |
| Public liveness probe | `GET /health`, `ProbeFunction`, `ProbeUrl` |
| Dev deployment stack | `agentbaby-dev-app-deployment` |
| Dev erasure state stack | `agentbaby-dev-retention` |
| Dev deployment role | `agentbaby-dev-app-cloudformation` |
| Runtime permissions boundary | `<stack>-app-runtime-boundary` |

- Use the application stack name for resource prefixes. Use a purpose suffix for each separately named resource.
- Pass `DeploymentEnvironment=prod` for production. Provision its same-account runtime boundary under `/agentbaby/prod/` before deployment.
- Keep the synthetic lifecycle, Fireworks, and APNs switches confined to the Oregon dev stack.

## Parallel dev recreation

- Create the dev deployment and retention stacks. Keep the existing deployment role and old erasure ledger available to the legacy stack.
- Review a CREATE change set for the application stack. Reuse the verified Lambda package pointers and create a fresh Cognito pool, tables, API, buckets, workers and queues.
- Read `ApiUrl` and `ApiId` after CREATE. Set the dedicated executor's API and pool parameters. Use that executor for later application changes.
- Copy the approved content bundle by source version. Verify its digest. Set the replacement stack to the copied object's new version ID.
- Give the replacement its own expiring synthetic actor list, guest rate pepper and cursor key. Configure a fresh device proof against `ApiUrl`.
- Check the new liveness probe, manifest digest, JWT protections, household isolation, key wraps and generated results. Compare route authorization and deployment flags with the active stack.
- Point active development clients to the verified replacement endpoint after cutover is approved.

## State and cutover

- The legacy application's Cognito issuer and subject derive application user IDs. A new pool issues different subjects and requires a verified identity mapping and account recovery plan.
- DynamoDB contains household membership, trust, key wraps, receipts and feed sequences. The protected bucket holds ciphertext with immutable S3 version IDs. Copying bytes creates new object version IDs. Reconcile all stored references and client cursors before changing the active origin.
- Keep the existing erasure ledger authoritative for restores until approved marker migration and a restore drill pass. Verify archived erasures still block restoration.
- Preserve the AWS Secrets Manager entries and device private keys. Bind new device proofs to the intended origin.
- Before cutover, verify existing-account sign-in and recovery, authorized history, pending replay, cross-account access denial, content hashes and rollback. Preserve the original endpoint during an agreed rollback window.
- Decide legacy retirement after approved cutover. Back up the current state, validate what must be retained, and confirm the exact resources approved for deletion. CloudFormation stack deletion can affect Cognito credentials, queued jobs and stored history.

## Oregon dev verification

- Created `agentbaby-dev`, `agentbaby-dev-app-deployment`, and `agentbaby-dev-retention` from `2b76255` on December 11, 2026. At recreation, the application had 89 resources. [Active dev API](https://lb3evmmyz9.execute-api.us-west-2.amazonaws.com/health)
- Matched the authentication mode on all 44 active legacy routes. Verified liveness and the approved content bundle on both APIs before retirement. The replacement bundle had the same digest and its own S3 version ID.
- Passed 47 live smoke requests. Verified household isolation, key wraps, encrypted generation, replay, suppression, revoked access and the existing Fireworks dependency.
- Removed both temporary Cognito accounts and their scoped test records. Cleared the synthetic actor allowlist. Verified the active membership index, enabled point-in-time recovery on the erasure ledger, running stream pipe and enabled worker mapping.

## Legacy dev retirement

- The December 11, 2026 [retirement record in PR #10](https://github.com/Lingfei-Li/agentbaby/pull/10) reports removal of the legacy Oregon application, deployment executor and erasure-state stacks. All 66 legacy Cognito records were disabled smoke-test fixtures.
- The record reports removal of the legacy Cognito pool, databases, both versioned buckets, runtime roles, queues and logs. AWS retained one automatic system backup of the old erasure ledger, scheduled to expire on January 15, 2027; manual deletion was rejected.
- The shared deployment role, managed SAM artifact bucket and Fireworks secret were preserved. Five old-resource grants were removed, and replacement deployment and artifact access were verified with `agentbaby-deploy`.
- Retirement checks verified 44 replacement routes and the running delivery worker. The post-retirement smoke passed temporary-password sign-in, refresh, authenticated profile access, health, content integrity and a synthetic Fireworks request.
- These are historical results preserved from PR #10.
