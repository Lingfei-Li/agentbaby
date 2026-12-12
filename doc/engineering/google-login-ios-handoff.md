# Google login handoff for iOS Integration

## Goal and ownership

- iOS Integration implements Cognito Hosted UI with Amplify Swift in the native Account flow.
- Backend Identity configures the Cognito Google provider, OAuth client, domain, and deployment permissions.
- Follow the [identity contract](specs-identity.md#google-login-with-amplify-swift) and [iOS Integration guide](../../coding-agent-setup/ios/integration/agent.md).
- Use a dedicated iOS worktree and the assigned simulator. Check [message-board threads](https://github.com/Lingfei-Li/agentbaby/issues/17) for iOS Integration and All roles before starting.

## Backend readiness

- PR #32 merged the opt-in Cognito Google configuration and identity contract. [Configuration PR](https://github.com/Lingfei-Li/agentbaby/pull/32)
- The earlier Google iOS OAuth client was deleted. The replacement Web client is `464368193654-mhl1rd7irojvmsvo9vpmsdooejnkadnn.apps.googleusercontent.com`.
- The supplied secret ARN is `arn:aws:secretsmanager:us-west-2:023840373516:secret:agentbaby-dev/google-oauth-UAI1y8`. Google federation is enabled on Oregon dev.
- Created and verified the Cognito domain on the existing pool on December 12, 2026. Domain status is `ACTIVE`.
- The follow-up release PR adds a read-only preflight and explicit secret-version handling. Its checks cover configuration failures and the live pool, client, authorizer, and domain. [Release PR](https://github.com/Lingfei-Li/agentbaby/pull/35)
- Scoped deployment and metadata permissions are applied. The dev stack reached `UPDATE_COMPLETE` after enabling Google. [Backend verification](specs-identity.md#google-dev-release-verification)
- Use stack outputs from the completed release to confirm the domain before live Google testing.
- iOS Integration can implement the Amplify flow and test against the live dev provider. Backend checks confirmed the redirect to Google, password-session continuity, and API authorization. The user reported that the integration works end to end on December 12, 2026. Device, build, and individual acceptance-check results were not supplied.

| Setting | Integration value |
| --- | --- |
| API origin | `https://lb3evmmyz9.execute-api.us-west-2.amazonaws.com` |
| Region | `us-west-2` |
| Cognito user pool | `us-west-2_g1rR32zyo` |
| Cognito public app client | `7d6l5rgl73l1ifgec9iog4ksd` |
| Cognito issuer | `https://cognito-idp.us-west-2.amazonaws.com/us-west-2_g1rR32zyo` |
| Amplify WebDomain | `agentbaby-dev-023840373516.auth.us-west-2.amazoncognito.com` |
| App callback | `com.agentbaby.ios://oauth/callback` |
| App sign-out callback | `com.agentbaby.ios://oauth/signout` |
| URL scheme | `com.agentbaby.ios` |
| Scopes | `openid email profile aws.cognito.signin.user.admin` |

## Implementation plan

1. Add the Amplify Swift products `Amplify` and `AWSCognitoAuthPlugin` through Swift Package Manager. Pin a compatible released version and record it in the PR.
2. Configure the auth plugin once at app startup with the existing pool, public client, region, OAuth domain, scopes, and exact redirect URLs. Amplify's `WebDomain` uses the hostname. Keep credentials in the backend secret store.
3. Register `com.agentbaby.ios` under the app target's URL types. Check callback handling in the selected Amplify version and on the app's minimum iOS version.
4. Add **Continue with Google** to Account and invoke `Amplify.Auth.signInWithWebUI(for: .google, presentationAnchor:)` using the active scene's window. Let Amplify run authorization code exchange and PKCE.
5. Keep `Account` as the app's session façade. Obtain API access tokens from `Amplify.Auth.fetchAuthSession()`, cast the session to `AuthCognitoTokensProvider`, and read `getCognitoTokens().get().accessToken`. Check the signed-in state before treating the session as authenticated.
6. Preserve restored legacy password sessions until explicit sign-out or reauthentication. On a successful Amplify login, switch the session owner and clear the legacy client-specific Keychain entry. Ensure an in-flight old refresh cannot restore a session after sign-out.
7. Let Amplify refresh OAuth sessions and restore its secure session on relaunch. Use the existing direct-Cognito refresh path only for legacy sessions. Route new password authentication through the same Account façade.
8. Sign out with the current session owner. For Amplify, handle its complete, partial, and failed sign-out results and clear in-memory account state consistently.
9. Preserve guest local history and stable record IDs across login. Use the explicit sync consent and device approval flow before uploading private data.
10. Build and test with the dedicated simulator and physical device. Push an iOS feature branch, open and attach the PR, and record live and stubbed results separately.

## Acceptance matrix

| Scenario | Expected result |
| --- | --- |
| First Google login with an authorized tester | Cognito returns a signed-in session. Its access token reaches the account and Pip APIs. |
| Repeat login and app relaunch | The same Cognito subject is restored. Local history persists. |
| Access-token expiry | Amplify renews the OAuth session and the next API call succeeds. |
| Browser cancellation or consent denial | Account remains usable and the caregiver can continue as a guest. |
| Sign-out during refresh | A late result cannot restore the old session. |
| Existing password session during upgrade | The saved session remains usable until sign-out or reauthentication. |
| New password sign-in | Password authentication, email verification, and refresh still work. |
| Invalid callback or replayed code | Authentication fails without accepting a partial session. |
| Google ID token or Cognito ID token sent to an API | The protected API rejects it. |
| Same email on an existing password account | No automatic account merge. Record the identity behavior and coordinate verified linking with Backend Identity. |
| Guest offline use | Tracking, local Pip, and local records remain available. |

## Results to report

- Record the iOS commit, Amplify version, simulator or device, signing setup, and deployed backend version.
- Distinguish live Google login from stubbed browser and token responses.
- Confirm the access-token issuer and app-client match using content-free assertions. Keep tokens, authorization codes, proof material, and private care data out of logs and the public board.
- Report unresolved linking, session, callback, and sign-out failures with safe error codes and reproduction steps.

## Google Cloud and secret setup

1. In the AgentBaby Google Cloud project, open **Google Auth Platform** and configure **Branding** with the app name, support email, and developer contact.
2. In **Audience**, choose **External** for personal Google accounts and add authorized Google test accounts while the consent screen is in Testing.
3. In **Data Access**, add `openid`, `email`, and `profile`.
4. In **Clients**, create a **Web application** named **AgentBaby Cognito Dev**.
5. Register `https://agentbaby-dev-023840373516.auth.us-west-2.amazoncognito.com/oauth2/idpresponse` as its authorized redirect URI.
6. In AWS Secrets Manager in Oregon, store an **Other type of secret** with the JSON key `clientSecret`. Name it `agentbaby-dev/google-oauth`.
7. Give Backend Identity the public Google client ID and secret ARN through the project handoff. Keep the secret value in Secrets Manager.
8. Backend Identity confirms the redirect, grants exact-secret access to the deployment execution role through IAM, pins the secret version, reviews the change set, and activates Google federation. The release reuses the domain created directly through Cognito.
