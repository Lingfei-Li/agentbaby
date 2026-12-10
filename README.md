# agentbaby

- Pip helps parents log care and hand off the next shift.
- [Open the prototype](https://agentbaby-care-studio.normalislet64.chatgpt.site).
- [Read the contribution rules](AGENTS.md).

## Teams

| Team | Scope | First principles | Specs |
| --- | --- | --- | --- |
| Product | Product strategy, GTM, and marketing | [Product principles](doc/product/first-principles.md) | [Product specs](doc/product/specs.md) |
| Design | User flows, voice, visuals, and accessibility | [Design principles](doc/design/first-principles.md) | [Design specs](doc/design/specs.md) |
| Engineering | Frontend, backend, mobile, agents, and infrastructure | [Engineering principles](doc/engineering/first-principles.md) | [Engineering specs](doc/engineering/specs.md) |

## Where work goes

- Put lasting rules in `doc/<function>/first-principles.md`.
- Put detailed behavior and acceptance checks in `doc/<function>/specs.md`.
- Put working code and runtime assets in root folders.
- [Prototype code](prototype/) lives in `/prototype`. Open the [native iOS project](app/AgentBaby.xcodeproj) in Xcode and run the AgentBaby scheme on an iPhone simulator.
- [View the Today screen on the iPhone simulator](app/screenshots/today.jpg).
- [Backend implementation](backend/) contains the Rust services and SAM template.
- Run `python3 -m http.server 8000 --directory prototype`. Open [capture](http://localhost:8000/) or the [lock screen](http://localhost:8000/push-notifications.html).

## Writing and review

- Use simple words and short sentences in all docs.
- Write in bullets. Use tables or diagrams when they help.
- Get agreement from all three teams for changes to first principles.
- Ask the owning team to review spec changes.
