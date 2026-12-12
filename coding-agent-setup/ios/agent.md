# iOS agents

- [Chat Engineer](chat/agent.md) owns native Chat implementation and simulator checks.
- [Integration Engineer](integration/agent.md) owns native iOS integration with backend services.
- [Developer Experience Engineer](developer/agent.md) owns native developer tools, data inspection, logs, and telemetry.
- Timeline and Theming role guides are pending.

## Local development bundle ID

- Use `agentbaby.cslilingfei.gmail.com` for shared local development builds.
- Pass `PRODUCT_BUNDLE_IDENTIFIER=agentbaby.cslilingfei.gmail.com` to `xcodebuild`. For iPhone signing, use `DEVELOPMENT_TEAM=5672L74FQG` and the matching development profile.
- The local development build installs as a separate app with its own app data and session.
- If you create a native Google iOS OAuth client for this build, enter `agentbaby.cslilingfei.gmail.com` as its Bundle ID. For Cognito managed login, use the Web OAuth client and the redirect URLs in the [Google login contract](../../doc/engineering/specs-identity.md#google-login-with-amplify-swift).
- For Oregon dev App Attest verification, sign the canonical `com.agentbaby.ios` build with the profile that matches `5V6E6Z26D5.com.agentbaby.ios`. [App Attest contract](../../doc/engineering/specs-identity.md)

- Follow the [iOS development build handoff](dev-signing-handoff.md) for build commands and account checks.
