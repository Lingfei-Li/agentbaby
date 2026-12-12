# iOS guest identity and Pip inference

## Scope

- First launch, tracking, history, and regular Pip chat remain available offline. Keep personal care data on-device in this rollout.
- Guest cloud access is an opt-in Oregon dev flow for synthetic or public Pip prompts. Guests and signed-in callers use the same prompt format, input screening, and model options. Signed-in callers continue to use Cognito access tokens.
- A guest identity represents an attested app installation. It carries no account, device enrollment, household, profile, or sync permission.
- Use the active dev stack's `ApiUrl` for bootstrap and buffered turns. Use `PipStreamUrl` for opt-in [streaming turns](specs-overview.md#opt-in-streaming-transport). App Attest must be enabled in the signed app and the entitlement environment must match the stack. Use the development environment for development-signed builds and production for TestFlight or distribution builds. Test on a physical iPhone.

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
- Use the `agentbaby-dev-GuestIdentityRuntime` and `agentbaby-dev-PipGuestAuthorizerRuntime` roles under `/agentbaby/dev/runtime/`. Keep each guest function behind its versioned `live` alias. The streaming authorizer uses the same authorizer role when guest identity is disabled.
- In dev, verify registration and renewal on a physical device, expired and repeated challenges, invalid proofs, Cognito access and ID token behavior, guest denial on account routes, quota behavior, and byte-identical turn replay after renewal.
- [Apple server verification](https://developer.apple.com/documentation/devicecheck/validating-apps-that-connect-to-your-server)

## Oregon dev release

- Deployed backend commit `326f5fe` to `agentbaby-dev` in `us-west-2` on December 12, 2026. The stack reached `UPDATE_COMPLETE`. [Dev API](https://lb3evmmyz9.execute-api.us-west-2.amazonaws.com)
- Created both runtime roles through IAM with the existing runtime permissions boundary. Added `GuestIdentityRollback` to the CloudFormation execution role for cleanup of the new guest functions, table, and log groups.
- Enabled `EnableGuestIdentity=true`, `GuestAppAttestEnvironment=development`, and `GuestAppAttestAppId=5V6E6Z26D5.com.agentbaby.ios`.
- Live checks verified challenge creation, invalid attestation rejection, assertion exchange, challenge reuse rejection, session renewal, ordinary and structured model prompts, replay across renewal, input rejection, and guest denial on account routes.
- Live Cognito checks verified a signed-in model turn and rejection of an ID token. Public health and content manifest checks passed.
- The guest checks used a temporary synthetic enrolled key. Removed that key, its sessions and challenges, and the disposable Cognito account after testing. Apple registration and iOS integration still require a signed physical iPhone.

## Google login with Amplify Swift

- Use Cognito Hosted UI through Amplify Swift and `AWSCognitoAuthPlugin`. The plugin presents `ASWebAuthenticationSession`. Configure the plugin and Amplify once at app startup.
- Google federation is enabled on Oregon dev. The template defaults to `EnableGoogleLogin=false` for an unconfigured release. The user confirmed the native integration works end to end on December 12, 2026.
- [Amplify Swift social sign-in](https://docs.amplify.aws/swift/build-a-backend/auth/add-social-provider/)

### Google and Cognito configuration

| Setting | Value |
| --- | --- |
| User pool | `us-west-2_g1rR32zyo` in `us-west-2` |
| Mobile app client | `7d6l5rgl73l1ifgec9iog4ksd`, public client with no secret |
| Cognito domain prefix | `agentbaby-dev-023840373516` on the existing dev pool. |
| Hosted UI domain | `https://agentbaby-dev-023840373516.auth.us-west-2.amazoncognito.com` |
| Google authorized redirect URI | `https://agentbaby-dev-023840373516.auth.us-west-2.amazoncognito.com/oauth2/idpresponse` |
| iOS callback URL | `com.agentbaby.ios://oauth/callback` |
| iOS sign-out URL | `com.agentbaby.ios://oauth/signout` |
| iOS URL scheme | `com.agentbaby.ios` |
| OAuth grant | Authorization code with PKCE using S256 |
| Cognito scopes | `openid email profile aws.cognito.signin.user.admin` |
| Google Web OAuth client ID | `464368193654-mhl1rd7irojvmsvo9vpmsdooejnkadnn.apps.googleusercontent.com` |
| Google provider scopes | `openid email profile` |
| Attribute mapping | Google `email` and `email_verified` to the same Cognito attributes |
| Provider | `Google`. Retain `COGNITO` for native accounts. |

- Create a Google OAuth client of type **Web application** and configure its consent screen. If the Google app is in testing, add authorized testers in Google Cloud.
- Use the [shared local development bundle ID](../../coding-agent-setup/ios/agent.md#local-development-bundle-id) for local builds. Configure the callback scheme from the table above.
- Register the Google redirect URI above in Google Cloud. Register the two iOS URLs above on the Cognito app client. Keep each URL exact, including the path and trailing-slash choice.
- Store the Google client secret as the `clientSecret` field of a JSON secret named `agentbaby-dev/google-oauth` in AWS Secrets Manager in Oregon. Supply its ARN as `GoogleOAuthSecretArn`. Supply the public Google client ID as `GoogleOAuthClientId`.
- An authorized IAM operator grants the CloudFormation execution role `secretsmanager:GetSecretValue` on the exact secret. Add `kms:Decrypt` on the relevant key if the secret uses a customer-managed KMS key. Apply permissions directly through IAM.
- Run `tools/agentbaby-google-login-preflight GOOGLE_WEB_CLIENT_ID` with the AWS CLI and `jq`. The read profile needs Cognito and API Gateway reads and `secretsmanager:DescribeSecret` on the exact secret. The check confirms the pool and client, API token audience, Cognito prefix and AWSCURRENT version. Confirm the Google redirect and the secret JSON field separately.
- Set `CognitoDomainPrefix=agentbaby-dev-023840373516`, `CreateCognitoDomain=false`, and `EnableGoogleLogin=true` for the reviewed dev release. The prefix was provisioned directly on the dev pool. Set `GoogleOAuthSecretVersionId` to the AWSCURRENT version reported by the preflight. An empty version selects AWSCURRENT at the time CloudFormation resolves the reference.
- Review the dev change set for creation of the Google provider and an in-place update of the existing app client. Preserve other dev parameters, the existing pool and client IDs, and the guest and account API authorizers.
- Read `CognitoHostedLoginDomain` and `GoogleOAuthRedirectUri` from stack outputs after deployment. Populate Amplify's user pool, client, region, web domain, scopes, and redirect URLs from the agreed values.
- Rotate the secret by writing a new `clientSecret` version and deploying with its new `GoogleOAuthSecretVersionId`. Confirm the change set updates the existing Google provider. Keep the previous Google credential valid until the deployment and sign-in checks pass so that CloudFormation can roll back to the previous version.
- [Google provider setup](https://docs.aws.amazon.com/cognito/latest/developerguide/google.html)

### Dev Cognito lifecycle permissions

- Attach the managed `agentbaby-dev-GoogleLoginDeployment` policy from `/agentbaby/dev/deployment/` directly to the `agentbaby-dev-app-cloudformation` role under `/agentbaby/dev/`. The policy grants the operations below and reads the exact Google OAuth secret. Use delete permissions for rollback.
- Keep the role's existing `cognito-idp:DescribeUserPoolClient` and `cognito-idp:UpdateUserPoolClient` permissions.

| Allowed IAM actions | Resource | Condition |
| --- | --- | --- |
| `cognito-idp:CreateIdentityProvider`, `cognito-idp:DescribeIdentityProvider`, `cognito-idp:UpdateIdentityProvider`, `cognito-idp:DeleteIdentityProvider`, `cognito-idp:ListIdentityProviders`, `cognito-idp:CreateUserPoolDomain`, `cognito-idp:UpdateUserPoolDomain`, `cognito-idp:DeleteUserPoolDomain` | `arn:aws:cognito-idp:us-west-2:023840373516:userpool/us-west-2_g1rR32zyo` | |
| `cognito-idp:DescribeUserPoolDomain` | `*` | `StringEquals` on `aws:RequestedRegion` to `us-west-2`. This read does not support resource-level permissions. |

### Google dev release verification

- Activated Google federation from backend commit `efabfe3` on December 12, 2026. The `agentbaby-dev` stack reached `UPDATE_COMPLETE`. [Release PR](https://github.com/Lingfei-Li/agentbaby/pull/35)
- The reviewed change set added `GoogleIdentityProvider` and updated the existing mobile app client in place. Reused the active domain with `CreateCognitoDomain=false`.
- Attached the scoped managed deployment policy directly through IAM because the execution role had reached its inline-policy size limit.
- Converted the stored plaintext Google secret into the required `clientSecret` JSON field without changing the credential. Pinned secret version `e0d67fab-d8db-4137-8745-7b31289b634e`. Removed temporary secret repair permissions after the conversion.
- Verified the existing public client, Google provider and attribute mappings, authorization-code grant, and exact iOS callback URLs.
- A PKCE authorization request returned a redirect to Google with the supplied Web client ID and Cognito `/oauth2/idpresponse` URI.
- Live password sign-in, refresh, account API authorization, model inference, and ID-token rejection passed. Public health, manifest, guest challenge, and missing-auth rejection checks passed.
- Removed the disposable Cognito test account after verification. The user reported successful end-to-end Google integration on December 12, 2026. The report did not specify device, build, or individual refresh and sign-out checks.

### iOS account behavior

- Add the Amplify Swift package products `Amplify` and `AWSCognitoAuthPlugin`. Register the callback scheme in the app target's URL types.
- Add **Continue with Google** in Account. Invoke `Amplify.Auth.signInWithWebUI(for: .google, presentationAnchor:)` with the current scene's window. Handle cancellation as a return to Account.
- Let Amplify manage PKCE, the browser callback, token exchange, and its secure session storage. Keep the Google client secret in Cognito and Secrets Manager.
- Route Google and password sign-in through one `Account` façade. Use `Amplify.Auth.fetchAuthSession()` and `AuthCognitoTokensProvider` to obtain the Cognito access token for API calls. Treat token absence or an incomplete session as signed out.
- Preserve an existing valid direct-Cognito session during the transition until explicit sign-out or reauthentication. On a successful Amplify sign-in, switch session ownership and clear the old client-specific refresh-token entry. Serialize refresh and sign-out with account generation checks.
- Use Amplify's OAuth token refresh for Google sessions. The existing `InitiateAuth(REFRESH_TOKEN_AUTH)` implementation covers direct password sessions. Its JSON decoder expects a different response shape from the OAuth token endpoint.
- Sign out through Amplify for Amplify sessions, clear the Account facade's in-memory state, and inspect partial sign-out failures before reporting completion. Local care history remains usable.
- Send the Cognito access token as `Authorization: Bearer <token>` to the existing API. The gateway and guest-aware Pip authorizer validate the configured Cognito issuer and client.
- Use the current account's stable Cognito subject for its app identity. A first Google login creates a Cognito identity unless a verified linking operation has already associated the provider with an existing user.
- Link an existing password account only after proving control of both that account and the Google identity. Perform the privileged Cognito link on the backend before first federated login. Automatic email matching cannot authorize linking. Keep this initial login integration separate from a future self-service linking endpoint.
- Keep guest local records and thread IDs through login. Enable account sync only after the caregiver's consent and device authorization.
- [Authorization code flow](https://docs.aws.amazon.com/cognito/latest/developerguide/authorization-endpoint.html)
- [OAuth refresh](https://docs.aws.amazon.com/cognito/latest/developerguide/token-endpoint.html)

### Acceptance checks

- Verify first and repeat Google login with an approved tester. Confirm that the resulting access token reaches Pip and an account route under the expected Cognito subject.
- Check cancellation, consent denial, interrupted callback, expired session refresh, relaunch, and sign-out. Report simulator and physical-device results separately.
- Verify that an existing password account still signs in and refreshes, and that the transition from its saved legacy session does not leave both session managers active.
- Verify callback URI matching, secret-free app configuration, and rejection of Google ID tokens and Cognito ID tokens at protected APIs.
- Check guest use before and after sign-in and preservation of local care data. Test account-link conflicts with separate synthetic accounts before implementing linking.

## Sign in with Apple through Cognito

- Use the existing Cognito Hosted UI, domain, mobile client, and Amplify Account facade for Apple login.
- Backend configuration defaults to `EnableAppleLogin=false`. Activation requires an Apple Services ID, Team ID, Key ID, and private-key secret ARN.
- Apple and Google can be enabled independently. The mobile client includes each enabled provider alongside `COGNITO`.
- [Cognito Apple provider setup](https://docs.aws.amazon.com/cognito/latest/developerguide/cognito-user-pools-social-idp-apple.html)

### Apple Developer setup

| Setting | Value |
| --- | --- |
| Primary App ID | The explicit App ID used by the signed AgentBaby build. Shared local builds use `agentbaby.cslilingfei.gmail.com`. Confirm the owning Apple Developer team. |
| Proposed Services ID | `agentbaby.cslilingfei.gmail.com.auth`, subject to availability in the owning team |
| Website domain | `agentbaby-dev-023840373516.auth.us-west-2.amazoncognito.com` |
| Apple Return URL | `https://agentbaby-dev-023840373516.auth.us-west-2.amazoncognito.com/oauth2/idpresponse` |
| iOS callback | `com.agentbaby.ios://oauth/callback` |
| iOS sign-out callback | `com.agentbaby.ios://oauth/signout` |
| Cognito provider name | `SignInWithApple` |
| Provider scopes | `email name` |
| Secrets Manager name | `agentbaby-dev/apple-signin` in `us-west-2` |
| Private-key JSON field | `privateKey` |
| iOS web sign-in call | `Amplify.Auth.signInWithWebUI(for: .apple, presentationAnchor:)` |

1. An Apple Account Holder or Admin selects the App ID and enables Sign in with Apple as a primary App ID.
2. Register a Services ID and enable Sign in with Apple. Associate it with that primary App ID.
3. Enter the website domain and exact Return URL from the table. Save the configuration. Apple supports this domain registration without uploading a verification file to Cognito.
4. Create a Sign in with Apple key associated with the same primary App ID. Record the Key ID and Team ID and download the `.p8` private key.
5. Store the complete private key in Secrets Manager as the value of the `privateKey` JSON field. Keep the private key in the credential store.
6. Supply Backend Identity with the Services ID, Team ID, Key ID, and secret ARN.
7. Before activation, validate that the key is an unencrypted PKCS#8 P-256 private key and matches the registered Apple key. Cognito uses it to generate the Apple client-secret JWT.

- The Sign in with Apple key is specific to Apple authentication. Use the key associated with the selected primary App ID.
- Apple permits the private-key download once. Keep a protected copy in the credential store.
- [Apple web authentication configuration](https://developer.apple.com/help/account/capabilities/configure-sign-in-with-apple-for-the-web/)

### Backend activation

- Supply `AppleServicesId`, `AppleTeamId`, `AppleKeyId`, `ApplePrivateKeySecretArn`, and `EnableAppleLogin=true`. Use `CreateCognitoDomain=false` for the active dev domain.
- Pin the verified secret version with `ApplePrivateKeySecretVersionId`. An empty version resolves AWSCURRENT when CloudFormation deploys.
- Add exact-secret `secretsmanager:GetSecretValue` access to the deployment execution role through IAM. Add scoped metadata read for the preflight operator and KMS decrypt access if a customer-managed key is used.
- Reuse the deployment role's existing provider lifecycle permissions on the current pool.
- Review a change set adding `AppleIdentityProvider` and updating the existing mobile client in place. Preserve the Google provider, existing callbacks, and enabled Google flag.
- Cognito returns the same issuer and mobile client identity used by API authorization. Backend routes receive the Cognito access token.
- Rotate the Apple key by storing a new private-key version and updating the Key ID and version parameter together. Keep the old key valid through rollout and verification, then revoke it through the Apple account after the agreed rollback window.
- Keep the primary App ID, Services ID, and Apple Developer team stable. Coordinate a team transfer or provider identity migration before changing them.

### iOS behavior and verification

- Add an Apple-compliant Sign in with Apple button to the existing Account flow. Use the same active-window presentation and cancellation handling as Google.
- For the Hosted UI flow, invoke Amplify's `.apple` web sign-in. Apple's `ASAuthorizationAppleIDButton` can provide the standard button presentation in a UIKit wrapper whose action starts this flow.
- Use the existing Amplify session and Cognito access-token path for APIs, refresh, relaunch, and sign-out.
- Accept Share My Email and Hide My Email. Treat the stable Cognito subject as the account identifier. The private relay address can differ from the email used for Google or password login.
- Require proof of control of both identities before linking accounts. Retain local guest data and the existing sync-consent boundary.
- Treat the user's name as optional. Apple supplies it on first authorization only. Persist a supplied name during that first flow if the app uses it.
- If sending email to Apple private relay addresses, register the sending domains and addresses with Apple's email relay service before relying on delivery.
- Test first and repeat sign-in, both email choices, cancellation, consent revocation, token expiry and refresh, relaunch, and sign-out.
- Recheck Google login, password login, existing guest access, and rejection of direct Apple ID tokens at the APIs.
- Record simulator and physical-device outcomes separately. Confirm the selected App ID and developer team on the signed build.
