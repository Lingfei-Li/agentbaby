import Foundation

extension CareSkillChecks {
    static func checkCapabilities(_ model: LocalPipModel) async -> Bool {
        func exchange(_ question: String, _ reply: String) -> [PipRequest.Turn] {
            [.init(role: .caregiver, text: question), .init(role: .pip, text: reply)]
        }
        let intent = "What can you do"
        let cases: [(String, String, [PipRequest.Turn], CareKind?)] = [
            ("cap-fresh", intent, [], nil),
            ("cap-punctuation", intent + "?", [], nil),
            ("cap-history", intent, exchange("When was the last feed?", "There’s no matching entry in History yet."), nil),
            ("cap-current-history", intent, exchange("When was the last feed?", "I don’t see an entry for that in my History yet."), nil),
            ("cap-nursing", intent, exchange("Nursed on the left.", "Entry saved."), .nursing),
            ("cap-past-amount", intent, exchange("60 mL bottle", "Entry saved."), .bottle),
            ("cap-help", "What can you help me with", [], nil),
            ("cap-ask", "What can I ask you to do", [], nil)
        ]
        func answer(_ id: String, _ input: String, _ history: [PipRequest.Turn], _ previous: CareKind?) async -> String? {
            do {
                let result = try await model.reply(to: .init(conversation: history + [.init(role: .caregiver, text: input)],
                                                            lastEntryKind: previous))
                if case .message(let reply) = result,
                   reply.contains(#/(?i)\b(feed|feeds|feeding|naps?|diapers?|bottles?|nursing|care)\b/#),
                   reply != PipConversation.turnFailure {
                    return reply
                }
                print("FAIL \(id): expected a capability answer, got \(result.actionName)")
            } catch {
                print("FAIL \(id): provider error \(error)")
            }
            return nil
        }
        var passed = 0
        var firstAnswer: String?
        for (id, input, history, previous) in cases {
            if let reply = await answer(id, input, history, previous) {
                passed += 1
                if id == "cap-fresh" { firstAnswer = reply }
            }
        }
        if let firstAnswer, await answer("cap-repeat", intent, exchange(intent, firstAnswer), nil) != nil { passed += 1 }
        let total = cases.count + 1
        print("\(passed)/\(total) capability probes passed.")
        return passed == total
    }
}
