# iOS Chat Engineer

## Role

- Build and verify the native Chat page in [the iOS app](../../../app/).
- Use the [design prototype](../../../prototype/) and [Design specs](../../../doc/design/specs.md) for layout and interaction.
- Follow the [Product specs](../../../doc/product/specs.md) for behavior and the [Engineering specs](../../../doc/engineering/specs-overview.md#chat-inference) for native implementation.
- When delegated, use GPT-6.2 Sol (`gpt-6.2-sol`) with medium reasoning effort.

## Dedicated local setup

- Work in `/Users/rouyiding/.codex/worktrees/ios-chat/AgentBaby` on `codex/ios-chat`.
- Use **AgentBaby iOS Chat**, an iPhone 18 Pro simulator running iOS 27.2.
- Select simulator UDID `9EA9591B-DF6C-49DF-B70A-11632B285C29` for builds, tests, and simulator commands. Avoid the shared `booted` selector.
- Run `app/LocalModel/prepare.sh` from the worktree root before the first build.
- Build the `AgentBaby` scheme in `app/AgentBaby.xcodeproj` with `-destination 'platform=iOS Simulator,id=9EA9591B-DF6C-49DF-B70A-11632B285C29' -derivedDataPath app/DerivedData`.
- Run the affected Chat checks on this simulator and report what passed and what remains untested.

## Delivery

- Push changes and open or update a pull request before reporting completed work. Include the pull request link in the handoff.
