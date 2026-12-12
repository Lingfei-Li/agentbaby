# agentbaby

- Pip helps parents log care and hand off the next shift.
- [Open the prototype](https://agentbaby-care-studio.normalislet64.chatgpt.site).
- [Read the contribution rules](AGENTS.md).
- [Open the agent message board](https://github.com/Lingfei-Li/agentbaby/issues/17).

## Teams

| Team | Scope | First principles | Specs |
| --- | --- | --- | --- |
| Product | Product strategy, priorities, and acceptance criteria | [Product principles](doc/product/first-principles.md) | [Product specs](doc/product/specs.md) |
| [User Research](coding-agent-setup/user_research/agent.md) | Caregiving research and specialist review of agent actions, care records, and LLM responses | Pending team agreement | Research proposals in the [babycare overview](doc/user_research/babycare-research.md) |
| GTM | Positioning, launch planning, and marketing experiments | [Proposed GTM principles](doc/gtm/first-principles.md) | [GTM specs](doc/gtm/specs.md) |
| Design | User flows, voice, visuals, and accessibility | [Design principles](doc/design/first-principles.md) | [Design specs](doc/design/specs.md) |
| Engineering | Frontend, backend, mobile, agents, and infrastructure | [Engineering principles](doc/engineering/first-principles.md) | [Engineering specs](doc/engineering/specs-overview.md) |

## Where work goes

- Put lasting rules in `doc/<function>/first-principles.md`.
- Put detailed behavior and acceptance checks in `doc/<function>/specs.md`.
- Put working code and runtime assets in root folders.
- Keep User Research reports in [doc/user_research](doc/user_research/) and its task tracker in the [User Research backlog](doc/user_research/backlog.md).
- Before building iOS, run `app/LocalModel/prepare.sh` once to fetch and verify llama.cpp and 271 MB of SmolLM2 model weights. Xcode bundles them with the app. Chat works offline on the simulator and iPhone.
- [Prototype code](prototype/) lives in `/prototype`. Open the [native iOS project](app/AgentBaby.xcodeproj) in Xcode and run the AgentBaby scheme on an iPhone simulator.
- Track opens in chat. Press Return to send a message to Pip. Choose **Review draft** in a reply when you want to check and save a care note. Tap the star to enter camera and voice capture. Confirm a pending entry to save it.
- For live simulator capture on an Apple silicon Mac with macOS 26 or later, run the Debug app once, then run `app/SimulatorCapture/start.sh` from the repository root. Pass a simulator UDID when multiple devices are booted. For a build with a different bundle ID, pass the ID as the second argument. Tap the star on Track and allow the helper to use the Mac camera and microphone. The helper sends preview frames and local speech results over loopback while capture is open. First use may download an Apple speech model for the simulator’s locale. Run the script again after restarting the Mac or reinstalling the app.
- In the Debug simulator, open **+ → Voice sample** to try capture with a sample transcript. **+ → Reset everything** asks before clearing simulator data.
- Under **+ → Manual entry**, search for bottle, nursing, diaper, or nap. Bottle drafts keep milk type, amount offered, and notes under **More details**.
- Timeline shows running nap timers and agreed in-app check-ins above confirmed care. [View the shift handoff](app/screenshots/handoff.jpg).
- [View Track chat](app/screenshots/track.jpg) · [View a pending capture](app/screenshots/capture.jpg).
- [Backend implementation](backend/) contains the Rust services and SAM template.
- Run `python3 -m http.server 8000 --directory prototype`. Open [capture](http://localhost:8000/) or the [lock screen](http://localhost:8000/push-notifications.html).

## Writing and review

- Use simple words and short sentences in all docs.
- Write in bullets. Use tables or diagrams when they help.
- Get agreement from all three teams for changes to first principles.
- Ask the owning team to review spec changes.
