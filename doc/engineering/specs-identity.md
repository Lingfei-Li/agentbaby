# iOS guest identity and Pip inference

## Scope

- First launch, tracking, history, and regular Pip chat remain available offline. Keep personal care data on-device in this rollout.
- Guest cloud access is an opt-in Oregon dev flow for synthetic or public Pip prompts. Guests and signed-in callers use the same prompt format, input screening, and model options. Signed-in callers continue to use Cognito access tokens.
- A guest identity represents an attested app installation. It carries no account, device enrollment, household, profile, or sync permission.
- Use the active dev stack's `ApiUrl` for all calls. App Attest must be enabled in the signed app and the entitlement environment must match the stack. Use the development environment for development-signed builds and production for TestFlight or distribution builds. Test on a physical iPhone.

## iOS request sequence

| Step | Client action | Success |
| --- | --- | --- |
| Start | Check `DCAppAttestService.shared.isSupported`. Serialize the registration and renewal flow in one session manager. | Unsupported devices use local Pip. |
| Get challenge | `POST /v1/guest/challenges` with no body or authorization header. | `201` with `challenge` and `expiresInSeconds: 120`. |
| Create proof | On first registration, call `generateKey()` and then `attestKey(_:clientDataHash:)`. For renewal, call `generateAssertion(_:clientDataHash:)` with the stored key ID. | A proof for this challenge. |
| Exchange proof | `POST /v1/guest/sessions` with JSON fields `challenge`, `keyId`, `proofType` (`attestation` or `assertion`), and `proof`. | `201` with `accessToken`, `tokenType: "Bearer"`, and `expiresInSeconds: 600`. |
| Run turn | `POST /v1/agent/turns` with JSON and `Authorization: Bearer <accessToken>`. Use the [Pip turns contract](specs-overview.md#pip-agent-turns). | `200` with output or `202` pending. |
| Renew | Get a new challenge and exchange an assertion before expiry. Pick up to 30 seconds of renewal margin. | New token for the same installation and turn receipt scope. |

- Compute `clientDataHash` as SHA-256 of the ASCII bytes of the challenge string exactly as returned. The challenge is 32 random bytes encoded as unpadded base64url. Do not decode it before hashing.
- Send `keyId` exactly as returned by DeviceCheck. Encode proof bytes as standard padded Base64 without line breaks. Set `Content-Type: application/json` on the session exchange. The request body limit is 16 KiB.
- Store the attested key ID and whether the registration exchange succeeded in device-only Keychain storage scoped to the API origin. Keep the access token in memory. Treat it as opaque and use the server's expiry.
- If the registration response is lost, try an assertion with a fresh challenge and the candidate key ID. If the server returns `key_not_registered`, generate a replacement key and register it with a fresh challenge. Serialize assertions because App Attest counters must increase.
- On a dropped exchange or an invalid or spent challenge, get a fresh challenge and generate a fresh proof. On an expired turn token, renew once and retry the original turn ID and request bytes. Inspect the response body to distinguish a generic gateway denial from `input_rejected`. Keep signed-in and guest retries in their original session type.
- On `429`, honor `Retry-After` when present. On a missing header or a temporary `503`, use bounded backoff. Keep local Pip available on network loss or attestation failure. During disabled rollout, treat missing guest routes as local-only.

## Native dev verification

- Use **Settings → Developer → Dev API** to send the synthetic sample as a guest or with an existing signed-in session.
- On a simulator or unsupported device, explain that guest samples require App Attest. Keep local Pip and tracking available.
- Keep guest requests out of the API activity payload log. Do not record proofs or guest access tokens.
- Build the iOS Debug scheme with `AGENTBABY_APP_ATTEST=YES` and an App Attest development provisioning profile for `5V6E6Z26D5.com.agentbaby.ios`.
- Keep guest requests disabled in the default build so signing teams without the capability can still build and run.
- Run client checks with stubbed proof generation and transport. Verify first registration and replay across renewal on a development-signed iPhone.

## API failures

| HTTP | Code | Client action |
| --- | --- | --- |
| `400` | `invalid_request` | Check the request shape and encoding. |
| `401` | `invalid_proof` | Use a fresh challenge and proof. Stop retrying if proof validation keeps failing. |
| `401` | `authentication_required` on turns | Renew a guest token once. Gateway denials may have a generic body. |
| `403` | Generic gateway denial on turns | Renew a guest token once. A structured `input_rejected` response means the submitted input failed screening. |
| `409` | `challenge_unavailable` | Get a new challenge. |
| `409` | `key_not_registered` | Start registration with a replacement key. |
| `409` | `key_already_registered` | Switch to assertion with a new challenge and the same key. |
| `429` | `rate_limited` | Back off and keep local Pip available. |
| `503` | `guest_session_unavailable` | Back off and use local Pip. |

## Backend verification

- Validate the Apple certificate chain against the pinned App Attest root, the nonce, expected App ID hash, environment, credential ID, and public key binding. For assertions, verify the signature against the enrolled key and require a strictly increasing counter.
- Make challenge consumption, key enrollment or counter advancement, and session insertion one conditional transaction. Enforce logical expiry at reads. DynamoDB TTL is cleanup.
- Store only a hash of the random bearer token. Use a separate guest installation scope for HTTP quotas and model replay. Retain the existing global inference budget across guests and accounts.
- Share the public network budget across health, content manifest, guest bootstrap, and authenticated guest turns. Apply a per-installation request budget and the basic per-minute and daily model caps to each guest. Exact retries consume request quota only.
- Before enabling `EnableGuestIdentity`, an authorized IAM operator provisions the two guest Lambda runtime roles and scoped rollback permissions directly through IAM. The application stack references the existing roles. Keep Pip inference enabled. Set `GuestAppAttestAppId` and `GuestAppAttestEnvironment` for the signed build. Check the change set for DynamoDB and route authorization changes. Verify health, manifest, and Cognito-only routes after rollout.
- Use the `agentbaby-dev-GuestIdentityRuntime` and `agentbaby-dev-PipGuestAuthorizerRuntime` roles under `/agentbaby/dev/runtime/`. The application change set should add no IAM roles or policies.
- In dev, verify registration and renewal on a physical device, expired and repeated challenges, invalid proofs, Cognito access and ID token behavior, guest denial on account routes, quota behavior, and byte-identical turn replay after renewal.
- [Apple server verification](https://developer.apple.com/documentation/devicecheck/validating-apps-that-connect-to-your-server)

## Oregon dev release

- Deployed backend commit `326f5fe` to `agentbaby-dev` in `us-west-2` on December 12, 2026. The stack reached `UPDATE_COMPLETE`. [Dev API](https://lb3evmmyz9.execute-api.us-west-2.amazonaws.com)
- Created both runtime roles through IAM with the existing runtime permissions boundary. Added `GuestIdentityRollback` to the CloudFormation execution role for cleanup of the new guest functions, table, and log groups.
- Enabled `EnableGuestIdentity=true`, `GuestAppAttestEnvironment=development`, and `GuestAppAttestAppId=5V6E6Z26D5.com.agentbaby.ios`.
- Live checks verified challenge creation, invalid attestation rejection, assertion exchange, challenge reuse rejection, session renewal, ordinary and structured model prompts, replay across renewal, input rejection, and guest denial on account routes.
- Live Cognito checks verified a signed-in model turn and rejection of an ID token. Public health and content manifest checks passed.
- The guest checks used a temporary synthetic enrolled key. Removed that key, its sessions and challenges, and the disposable Cognito account after testing. Apple registration and iOS integration still require a signed physical iPhone.
