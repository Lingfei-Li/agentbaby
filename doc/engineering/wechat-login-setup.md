# WeChat login setup

## Status and prerequisites

- Apple sign-in is deferred at the user's request. Google and password sign-in already work.
- WeChat registration and credentials are not ready. No WeChat backend endpoint or iOS integration is live.
- Register through [WeChat Open Platform](https://open.weixin.qq.com/), not the Official Accounts or Mini Program portals.
- The native iOS path requires a mobile application with WeChat Login enabled and approved for its intended use.
- Check the current portal's account eligibility, verification documents, review rules, and any fees before paying. Creating an application does not by itself establish login eligibility.
- The standard iOS SDK registers an AppID and Universal Link. Universal Links need the Associated Domains entitlement. Apple's capability table lists this for paid Developer Program teams, not a free Apple Developer account.
- The user's current lack of Apple Developer Program membership blocks that standard iOS configuration. Preparing WeChat and backend work can proceed, but live native testing needs an eligible signing team.

## Register the application

- Create or sign in to a WeChat Open Platform account and complete the verification required by the current console.
- Open Management Center → Mobile Applications → Create Mobile Application, commonly shown as 管理中心 → 移动应用 → 创建移动应用.
- Supply the application name, description, icon, privacy policy, and other review material requested by the portal. Use accurate application and organization details.
- Enable the iOS platform and enter the exact Bundle ID used by the build that will be tested. Coordinate release identity separately from local development.
- The current shared local development guide uses `agentbaby.cslilingfei.gmail.com`, team `5672L74FQG`. The repository also uses `com.agentbaby.ios` for the canonical app and existing dev App Attest configuration. Do not mix these identifiers or assume the teams have the same capabilities.
- Configure the iOS Universal Link only after Engineering has provisioned its domain and the app has the matching entitlement. Do not enter a placeholder URL to finish registration.
- Submit the mobile application for review. Confirm that WeChat Login, commonly shown as 微信登录, is approved and available for this application.
- Copy the issued public AppID. Retrieve the AppSecret privately and store it as described below.

## Configure the iOS return path

- Use an AgentBaby-controlled HTTPS hostname and a dedicated path. The final hostname and path have not been selected.
- Publish the matching `apple-app-site-association` file at `/.well-known/apple-app-site-association` on that hostname, without redirects. Bind it to the app's actual application identifier from the signing configuration and the allowed callback path.
- Add `applinks:<hostname>` to the app's Associated Domains entitlement. Confirm the provisioning profile permits it.
- Register the exact Universal Link with WeChat and pass the same link to the SDK. The iOS team must also configure the AppID URL scheme and SDK callback handlers according to the current SDK guide.
- Do not use Google's Cognito `/oauth2/idpresponse` redirect for the native WeChat flow. Our Cognito-hosted hostname cannot serve our app's association file.
- Test Universal Link delivery on a physical iPhone with WeChat installed and the correctly signed app before treating setup as complete.

## Store the credential

- In AWS Secrets Manager in `us-west-2`, create a secret named `agentbaby-dev/wechat-oauth` with JSON field `appSecret` containing the actual AppSecret.
- Share the public AppID and secret ARN with Backend Identity. Keep the AppSecret out of chat, Git, iOS configuration, and logs.
- Backend Identity will inspect the secret metadata and grant only the runtime access required by the reviewed implementation. Manage IAM directly; do not add permission resources to CloudFormation.

## Backend and iOS implementation follow-up

- Cognito supports selected social providers plus OIDC and SAML; WeChat's native authorization-code flow is not a built-in Cognito provider. Amplify's Google or Apple implementation cannot be copied with a provider name change.
- Review the choice of a Cognito-compatible identity bridge or Cognito custom authentication before writing the API contract. Keep the existing API's verified Cognito issuer, audience, and access-token requirements.
- The intended native sequence is an SDK authorization request with a fresh state, a callback containing a short-lived code, and a server-side code exchange with WeChat. Bind completion to the initiating attempt, prevent replay, and keep provider tokens private.
- WeChat `openid` is app-scoped. Use `unionid` only when returned and its platform-account scope is verified. Do not identify or link people by display name, avatar, or a fabricated email address.
- Preserve local guest history through sign-in and require consent before sync.
- Keep the native WeChat button unavailable until registration, server verification, session issuance, and device checks are complete.
- Verify first and repeat login, cancellation, missing WeChat, expired or reused code, incorrect state, provider errors, stable account identity, session refresh, sign-out, and protected API access. Recheck Google, password, and guest flows.

## Sources and verification limits

- [WeChat iOS access guide](https://developers.weixin.qq.com/doc/oplatform/Mobile_App/Access_Guide/iOS.html) and [WeChat mobile login guide](https://developers.weixin.qq.com/doc/oplatform/Mobile_App/WeChat_Login/Development_Guide.html) are the registration and implementation references. This Cloud executor could not fetch them because its network proxy returned HTTP 403; confirm current portal labels and review rules during setup.
- [WeChat SDK header mirror](https://github.com/yanyin1986/WechatOpenSDK/blob/master/Sources/WechatOpenSDK-XCFramework.xcframework/ios-arm64_armv7/Headers/WXApi.h) confirms `registerApp:universalLink:`, Universal Link callback handling, and a link readiness check. This is a third-party SDK mirror, not the source for current eligibility or pricing.
- [Apple's supported capabilities](https://developer.apple.com/help/account/reference/supported-capabilities-ios/) confirms Associated Domains is unavailable to a free Apple Developer account.
- [Cognito external identity providers](https://docs.aws.amazon.com/cognito/latest/developerguide/cognito-user-pools-identity-provider.html) describes the supported provider integrations.
- This is a setup handoff. It does not claim Tencent approval, domain ownership, backend deployment, or successful device login.
