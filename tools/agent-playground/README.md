# AgentBaby Chat playground

- On a Mac with Xcode selected and Python 3 installed, double-click [run.command](run.command) in Finder or run `./tools/agent-playground/run.command` from the repo root.
- Open [localhost:3000](http://localhost:3000) in your Mac browser. If the port is in use, launch with `./tools/agent-playground/run.command --port 3001` and open the printed address.
- The launcher uses the same verified app model preparation script as Xcode. The first launch can download the public weights and llama.cpp framework.
- Use synthetic messages. Send a turn and inspect the request, typed proposal, visible reply, and confirmed records. Reset clears the temporary session. Undo uses the app's saved receipt.
- Open Capabilities to see available tools, skills, and MCP servers. Next-turn context previews the chat messages included by the native request builder.
- After a turn, use Focused to see system prompts, the proposed action, and what the app applied. Use Complete to inspect each bundled model request with its actual input messages and settings.
- Chat and the playground use the same request builder, bundled tool and skill catalogs, care validation, and SQLite store. This is a manual playground. Use the existing iOS tests for native capture, editing, and interruptions.

## Local candidate

- Choose **Local candidate** and enter the URL of your agent running on your Mac. Use `localhost` or `127.0.0.1`. The bundled provider stays available in the browser selector.
- The playground sends a JSON POST with `request` (the app's `PipRequest`) and `catalog` (the app's `tools` and `skills`). The candidate can use its own model, prompts, and routing.
- Return HTTP 200 with an encoded `PipReply`. A lookup looks like `{"lookup":{"_0":"latestFeed"}}`. A bottle proposal looks like `{"log":{"_0":[{"kind":"bottle","amount":60,"unit":"mL"}]}}`. See the [Swift types](../../app/AgentBaby/PipReplyProvider.swift) for all cases.
- To report candidate internals, return an envelope with `reply` and an optional `inspection` object. Its optional fields are `systemPrompt` (string), `llmRequest` (the serialized request as a string), `toolCalls` (array of strings), and `mcps` (array of MCP server names). Use an empty `mcps` array to report zero servers. Plain `PipReply` responses still work.
- Use Reset before repeating a conversation from the same empty database. The inspector shows the request sent to the candidate and labels any information it reports.
