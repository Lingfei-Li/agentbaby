# iOS development build handoff

## Local build and signing

- Use your own worktree and the simulator UDID in your role guide. See the [shared bundle ID and signing settings](agent.md#local-development-bundle-id).
- From the worktree root, prepare the bundled model with `app/LocalModel/prepare.sh` before the first build.
- Build for your simulator with `xcodebuild -project app/AgentBaby.xcodeproj -scheme AgentBaby -configuration Debug -destination 'platform=iOS Simulator,id=<your simulator UDID>' -derivedDataPath app/DerivedData PRODUCT_BUNDLE_IDENTIFIER=agentbaby.cslilingfei.gmail.com build`.
- In the build command, use `-destination 'generic/platform=iOS'` and add `DEVELOPMENT_TEAM=5672L74FQG` to sign the local build for an iPhone covered by the development profile.
- Check the built app's `CFBundleIdentifier` before installing. The local build has its own app data and sign-in session, including when both AgentBaby builds are installed on the same device.
- The local build launched on **AgentBaby iOS Integration**. The iPhone build passed signature verification. Physical installation is pending.

## Account and API checks

- Check the app's connection from **Settings → Developer → Dev API → Check dev gateway**. Use an authorized dev account for the signed-in synthetic Pip sample.
- For Google through Cognito managed login, use a Google **Web application** OAuth client, the Cognito redirect URI, and the iOS callback scheme in the [Google login contract](../../doc/engineering/specs-identity.md#google-login-with-amplify-swift).
- Keep the Google client secret in AWS Secrets Manager. Google sign-in still needs deployment and native integration. [Google login contract](../../doc/engineering/specs-identity.md#google-login-with-amplify-swift)
- For real App Attest checks, use a physical iPhone and a development provisioning profile for `5V6E6Z26D5.com.agentbaby.ios`. See the [guest integration PR](https://github.com/Lingfei-Li/agentbaby/pull/27) and [device verification thread](https://github.com/Lingfei-Li/agentbaby/issues/26).
