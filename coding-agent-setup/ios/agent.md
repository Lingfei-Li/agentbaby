# iOS agents

- [Chat Engineer](chat/agent.md) owns native Chat implementation and simulator checks.
- [Integration Engineer](integration/agent.md) owns native iOS integration with backend services.
- [Developer Experience Engineer](developer/agent.md) owns native developer tools, data inspection, logs, and telemetry.
- [Internationalization Engineer](internationalization/agent.md) owns app language consistency, translation coverage, and multilingual checks.
- Timeline and Theming role guides are pending.

## Local development bundle ID

- The Debug configuration uses `agentbaby.cslilingfei.gmail.com` and development team `5672L74FQG`. Use the matching development profile for iPhone signing.
- The local development build installs as a separate app with its own app data and session.
- If you create a native Google iOS OAuth client for this build, enter `agentbaby.cslilingfei.gmail.com` as its Bundle ID. For Cognito managed login, use the Web OAuth client and the redirect URLs in the [Google login contract](../../doc/engineering/specs-identity.md#google-login-with-amplify-swift).
- For Oregon dev App Attest verification, pass `AGENTBABY_BUNDLE_ID=com.agentbaby.ios DEVELOPMENT_TEAM=5V6E6Z26D5` and use the matching App Attest development profile. [App Attest contract](../../doc/engineering/specs-identity.md)

- Follow the [iOS development build handoff](dev-signing-handoff.md) for build commands and account checks.
