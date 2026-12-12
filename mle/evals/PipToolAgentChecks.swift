import Foundation

@MainActor
enum PipToolAgentChecks {
    private struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    private actor ScriptedInference: LLMInference {
        var outputs: [String]
        private(set) var requests: [LLMRequest] = []

        init(_ outputs: [String]) { self.outputs = outputs }

        func generate(_ request: LLMRequest) async throws -> String {
            requests.append(request)
            guard !outputs.isEmpty else { throw Failure("unexpected extra inference call") }
            return outputs.removeFirst()
        }
    }

    static func run() async throws {
        let root = URL.temporaryDirectory.appending(path: "pip-tools-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CareStore(storageDirectory: root)
        let feed = "I poured 90 mL, but she only drank 60 mL from the bottle."
        let scripted = ScriptedInference([
            #"{"tool":"log","entries":[{"kind":"bottle","amountOffered":90,"offeredUnit":"mL","amount":60,"unit":"mL"}]}"#,
            #"{"tool":"correct","entry":{"kind":"bottle","amount":70,"unit":"mL"}}"#,
            #"{"tool":"clarify","reason":"feedKind"}"#,
            #"{"tool":"reminder","title":"pack the milk bag","duration":30,"durationUnit":"minutes"}"#,
            #"{"tool":"read","topic":"latestBottle"}"#,
            #"{"tool":"use_observation"}"#,
            #"{"tool":"appHelp","topic":"track_overview"}"#,
            #"{"tool":"clarify","reason":"reminderTime"}"#,
            #"{"tool":"reminder","title":"pack spare clothes","duration":20,"durationUnit":"minutes"}"#
        ])
        let agent = PipToolAgent(inference: scripted)

        func send(_ text: String, replay: Bool = false) async throws -> (ChatLine, ChatLine) {
            let turn = ChatLine(caregiver: true, text: text)
            let reply = ChatLine(caregiver: false, text: "")
            let prior = PipConversation.trackingContext(store.recentChat(limit: 6))
            let request = PipRequest(conversation: prior + [.init(role: .caregiver, text: text)],
                                     lastEntryKind: store.lastChatEntry?.kind,
                                     pendingReminderRequest: store.pendingReminderRequest())
            try store.beginMessage(turn, reply: reply)
            let result = try await agent.reply(to: request) { topic in
                PipConversation.answer(topic, store: store, now: turn.date)
            }
            try PipConversation.finish(result, in: store, line: turn, replyID: reply.id)
            if replay { try PipConversation.finish(result, in: store, line: turn, replyID: reply.id) }
            return (turn, reply)
        }

        _ = try await send(feed, replay: true)
        guard store.entries.count == 1, let original = store.entries.first,
              original.kind == .bottle, original.amount == 60, original.amountOffered == 90
        else { throw Failure("feed tool conflated offered and consumed amounts or duplicated the entry") }

        _ = try await send("Actually, change the consumed amount to 70 mL.", replay: true)
        guard store.entries.count == 1, let corrected = store.entries.first,
              corrected.id == original.id, corrected.amount == 70, corrected.amountOffered == 90
        else { throw Failure("correction changed the wrong record or erased an unchanged field") }

        let (_, question) = try await send("Breast. Left. 10 mL. 15 min.")
        guard store.entries == [corrected], store.chatLine(question.id)?.text.contains("?") == true
        else { throw Failure("ambiguous feed changed the ledger or failed to ask a question") }

        let (reminder, receipt) = try await send("Remind me in half an hour to pack the milk bag.", replay: true)
        let reopened = CareStore(storageDirectory: root)
        guard reopened.entries == [corrected], reopened.checkIns.count == 1,
              let saved = reopened.checkIns.first, saved.title == "pack the milk bag",
              abs(saved.due.timeIntervalSince(reminder.date) - 1800) < 1,
              reopened.canUndo(receipt: receipt.id)
        else { throw Failure("reminder did not survive relaunch with one receipt and the stated due time") }

        let (_, lookup) = try await send("Can you double-check which bottle entry I last recorded?")
        let requests = await scripted.requests
        guard requests.contains(where: { request in
            request.messages.contains(where: { $0.text.hasPrefix("Lookup result") && $0.text.contains("70") })
        }), store.chatLine(lookup.id)?.text.contains("70") == true else {
            throw Failure("lookup did not observe or report the actual saved record")
        }

        let (_, help) = try await send("Where do I enter a bottle by hand?")
        guard store.chatLine(help.id)?.text == PipAppHelp.local(.track).text,
              store.entries == [corrected], store.checkIns.count == 1
        else { throw Failure("local document lookup returned unexpected text or changed records") }

        try store.undo(receipt: receipt.id)
        guard CareStore(storageDirectory: root).checkIns.isEmpty else {
            throw Failure("Undo did not remove the tool-created reminder")
        }

        let (_, timeQuestion) = try await send("Remind me to pack spare clothes.")
        guard store.chatLine(timeQuestion.id)?.text == PipClarification.reminderTime.question,
              store.checkIns.isEmpty else {
            throw Failure("a reminder without its time wrote a record or skipped clarification")
        }
        let (timeAnswer, _) = try await send("In 20 minutes.", replay: true)
        guard let clarified = store.checkIns.first, store.checkIns.count == 1,
              clarified.title == "pack spare clothes",
              abs(clarified.due.timeIntervalSince(timeAnswer.date) - 1200) < 1 else {
            throw Failure("a time follow-up did not complete the marked reminder request")
        }

        print("Tool agent checks passed for feed, correction, ambiguity, reminder, exact replay, lookup, app-help document, Undo, and reminder clarification.")
    }

    static func compare(_ model: LocalPipModel) async {
        let agent = PipToolAgent(inference: model)
        let fixtures: [(String, CareKind?, String)] = [
            ("Little one took 55 mL from her bottle after I warmed 80 mL.", nil, "logBottle"),
            ("Put down the left-side nursing, lasted eleven minutes.", nil, "logNursing"),
            ("I nearly gave a 60 mL bottle but never did.", nil, "message"),
            ("The most recent bottle is the one I want at 70 mL instead.", .bottle, "correct"),
            ("What did I give her in the most recent bottle?", nil, "latestBottle"),
            ("Breast thing. 10 mL, fifteen minutes, left.", nil, "clarify"),
            ("Could you set a reminder to put the clean bottle away in half an hour?", nil, "createReminder"),
            ("Where can I add a feed entry by hand?", nil, "appHelp")
        ]
        func name(_ output: PipReply) -> String {
            switch output {
            case .appHelp: "appHelp"
            case .reminder: "createReminder"
            case .toolMessage: "message"
            default: output.actionName
            }
        }
        let variants: [(String, any PipReplyProvider)] = [("baseline", model), ("tool agent", agent)]
        for (label, provider) in variants {
            var passed = 0
            let start = ContinuousClock.now
            for (input, previous, expected) in fixtures {
                let request = PipRequest(conversation: [.init(role: .caregiver, text: input)], lastEntryKind: previous)
                do {
                    let found = name(try await provider.reply(to: request))
                    if found == expected { passed += 1 }
                    else { print("\(label) held-out: expected \(expected), got \(found) for \(input)") }
                } catch {
                    print("\(label) held-out: no valid decision for \(input): \(error)")
                }
            }
            print("\(label) held-out intent: \(passed)/\(fixtures.count), elapsed \(start.duration(to: .now))")
        }
    }
}
