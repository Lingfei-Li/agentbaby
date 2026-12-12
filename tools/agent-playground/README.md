# AgentBaby Chat playground

- On a Mac with Xcode selected and Python 3 installed, double-click [run.command](run.command) in Finder or run `./tools/agent-playground/run.command` from the repo root.
- Open [localhost:3000](http://localhost:3000) in your Mac browser. If the port is in use, launch with `./tools/agent-playground/run.command --port 3001` and open the printed address.
- The launcher uses the same verified app model preparation script as Xcode. The first launch can download the public weights and llama.cpp framework. The launcher reads the OpenAPI YAML through Ruby’s bundled YAML library.
- Use synthetic messages. Send a turn and inspect the request, typed proposal, visible reply, and confirmed records. Reset clears the temporary session. Undo uses the app's saved receipt.
- Open Capabilities to see available tools, skills, and MCP servers. Next-turn context previews the chat messages included by the native request builder.
- After a turn, use Focused to see the decision summary, system prompts, and action outcome. Use Complete to inspect each bundled model request with its actual input messages and settings.
- Agent actions shows the last 200 observed or reported events in the session. Look for skill example selection, model stage outputs, tool proposals, validation, gateway exchanges, and Undo.
- Bundled Pip runs discrete routing, extraction, and response stages as needed. The decision summary is built from these observable steps and the app’s validation result.
- Chat and the playground use the same request builder, bundled tool and skill catalogs, care validation, and SQLite store. This is a manual playground. Use the existing iOS tests for native capture, editing, and interruptions.

## Local candidate

- Choose **Local candidate** and enter the URL of your agent running on your Mac. Use `localhost` or `127.0.0.1`. The bundled provider stays available in the browser selector.
- The playground sends a JSON POST with `request` (the app's `PipRequest`) and `catalog` (the app's `tools` and `skills`). The candidate can use its own model, prompts, and routing.
- Return HTTP 200 with an encoded `PipReply`. A lookup looks like `{"lookup":{"_0":"latestFeed"}}`. A bottle proposal looks like `{"log":{"_0":[{"kind":"bottle","amount":60,"unit":"mL"}]}}`. See the [Swift types](../../app/AgentBaby/PipReplyProvider.swift) for all cases.
- To report candidate internals, return an envelope with `reply` and an optional `inspection` object. Its optional fields are `systemPrompt` (string), `llmRequest` (the serialized request as a string), `toolCalls` (array of strings), `mcps` (array of MCP server names), `actions` (array of objects with a `name` and optional `detail`), and `decisionSummary` (a brief explanation). Use an empty `mcps` array to report zero servers. Plain `PipReply` responses still work.
- Use Reset before repeating a conversation from the same empty database. The inspector shows the request sent to the candidate and labels any information it reports.

## Dev API

- Choose **Dev API** and select a model from [OpenAPI](../../doc/engineering/openapi.yaml). The Server default option omits the model field.
- Enter a Cognito access token for your dev account or provide it in `AGENTBABY_DEV_ACCESS_TOKEN` when launching. The browser field keeps its value only on the open page. Traces exclude credentials.
- Send synthetic or public text. The gateway receives the current draft as `input`. Earlier messages and local capabilities stay in the playground.
- Inspect the request envelope, selected model, response status, elapsed time, and request ID when returned. A pending response can be checked with the same request bytes.
- The Dev API returns a text reply. The playground displays it without creating a care record. Gateway-managed prompts and model internals are outside the response contract.
