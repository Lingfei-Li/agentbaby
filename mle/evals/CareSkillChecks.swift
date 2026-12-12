import Foundation

@main
struct CareSkillChecks {
    struct Fixture {
        let text: String
        let expected: String
        var previous: CareKind? = nil
        var chips: [String] = []
        var history: [PipRequest.Turn] = []
    }

    // All messages and care values are synthetic.
    static let fixtures = [
        Fixture(text: "Tell me a joke.", expected: "message"),
        Fixture(text: "Reply with just the word sunflower.", expected: "message"),
        Fixture(text: "I did not give her the 45 mL bottle.", expected: "message"),
        Fixture(text: "She drank a 75 mL bottle.", expected: "bottle 75 mL"),
        Fixture(text: "Baby finished 2 fl oz from the bottle.", expected: "bottle 2 fl oz"),
        Fixture(text: "Nursed on the left.", expected: "nursing left"),
        Fixture(text: "She nursed on the right for 12 minutes.", expected: "nursing right 12 min"),
        Fixture(text: "Log a feed Breast Right", expected: "nursing right", chips: ["Log a feed", "Breast", "Right"]),
        Fixture(text: "Log a feed", expected: "clarify"),
        Fixture(text: "There is an unused bottle on the counter.", expected: "message"),
        Fixture(text: "I offered 90 mL but she drank none.", expected: "message"),
        Fixture(text: "Checked her diaper and it was dry.", expected: "diaper dryCheck"),
        Fixture(text: "Changed a wet and dirty diaper.", expected: "diaper both"),
        Fixture(text: "No diaper change yet.", expected: "message"),
        Fixture(text: "When was her last bottle?", expected: "latestBottle"),
        Fixture(text: "When did she nurse last?", expected: "latestNursing"),
        Fixture(text: "When was her last diaper?", expected: "latestDiaper"),
        Fixture(text: "When was the last nap?", expected: "latestNap"),
        Fixture(text: "Has she eaten recently?", expected: "latestFeed"),
        Fixture(text: "Has she eaten recently?", expected: "latestFeed", history: [
            .init(role: .caregiver, text: "Reply with just the word sunflower."), .init(role: .pip, text: "Sunflower")
        ]),
        Fixture(text: "70 mL bottle and a wet diaper.", expected: "bottle 70 mL + diaper wet"),
        Fixture(text: "Correct the previous bottle to 75 mL", expected: "correct bottle 75 mL", previous: .bottle)
    ]

    static func describe(_ detail: PipCareDetails) -> String {
        [detail.kind.rawValue, detail.amount.map { "\($0)" }, detail.unit?.rawValue, detail.diaper?.rawValue,
         detail.side, detail.nursingMinutes.map { "\($0) min" }, detail.minutesAgo.map { "\($0) min ago" },
         detail.milk].compactMap { $0 }.joined(separator: " ")
    }

    static func main() async throws {
        guard PipCapabilityCatalog.bundled != nil else { throw CocoaError(.fileNoSuchFile) }
        let model = LocalPipModel()
        var passed = 0
        for fixture in fixtures {
            let request = PipRequest(conversation: fixture.history + [.init(role: .caregiver, text: fixture.text)],
                                     lastEntryKind: fixture.previous, composerSelections: fixture.chips)
            let actual: String
            do {
                let result = try await model.reply(to: request)
                switch result {
                case .log(let details): actual = details.map(describe).joined(separator: " + ")
                case .correct(let detail): actual = "correct " + describe(detail)
                case .message: actual = "message"
                case .clarification(let text): actual = text.contains("?") ? "clarify" : "missing question"
                case .lookup(let lookup): actual = lookup.rawValue
                default: actual = result.actionName
                }
            } catch { actual = "failed: \(error)" }
            if actual == fixture.expected { passed += 1 } else {
                print("FAIL \(fixture.text) Expected \(fixture.expected), got \(actual)")
            }
        }
        print("\(passed)/\(fixtures.count) synthetic care turns passed.")
        let capabilitiesPassed = await checkCapabilities(model)
        do { try await PipToolAgentChecks.run() }
        catch {
            print("FAIL Tool agent: \(error)")
            exit(1)
        }
        do { try await TrackSafetyChecks.run() }
        catch {
            print("FAIL Track safety: \(error.localizedDescription)")
            exit(1)
        }
        if ProcessInfo.processInfo.environment["PIP_COMPARE_TOOL_AGENT"] == "1" {
            await PipToolAgentChecks.compare(model)
        }
        if passed != fixtures.count || !capabilitiesPassed { exit(1) }
    }
}
