# AgentBaby Chat playground

- On a Mac with Xcode selected and Python 3 installed, double-click [run.command](run.command) in Finder or run `./tools/agent-playground/run.command` from the repo root.
- Open [localhost:3000](http://localhost:3000) in your Mac browser. If the port is in use, launch with `./tools/agent-playground/run.command --port 3001` and open the printed address.
- The launcher uses the same verified app model preparation script as Xcode. The first launch can download the public weights and llama.cpp framework.
- Use synthetic messages. Send a turn and inspect the request, typed proposal, visible reply, and confirmed records. Reset clears the temporary session. Undo uses the app's saved receipt.
- Chat and the playground use the same request builder, bundled tool and skill catalogs, care validation, and SQLite store. This is a manual playground. Use the existing iOS tests for native capture, editing, and interruptions.

## Local candidate

- Choose **Local candidate** and enter the URL of your agent running on your Mac. Use `localhost` or `127.0.0.1`. The bundled provider stays available in the browser selector.
- The playground sends a JSON POST with `request` (the app's `PipRequest`) and `catalog` (the app's `tools` and `skills`). The candidate can use its own model, prompts, and routing.
- Return HTTP 200 with an encoded `PipReply`. A lookup looks like `{"lookup":{"_0":"latestFeed"}}`. A bottle proposal looks like `{"log":{"_0":[{"kind":"bottle","amount":60,"unit":"mL"}]}}`. See the [Swift types](../../app/AgentBaby/PipReplyProvider.swift) for all cases.
- Use Reset before repeating a conversation with another setup from the same empty database. The request trace shows the exact conversation and composer selections each agent received.
