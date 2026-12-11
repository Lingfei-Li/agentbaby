import Foundation

// Compile with: swiftc -enable-bare-slash-regex app/AgentBaby/{Care,SampleCareWeek}.swift app/CareStoreTests/MessageEditChecks.swift -o /tmp/message-edit-checks
@main
struct MessageEditChecks {
    struct Failure: Error { let message: String }

    static func expect(_ value: Bool, _ message: String) throws {
        if !value { throw Failure(message: message) }
    }

    @MainActor
    static func main() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        // A pre-journal store with a historical caregiver message must still open.
        struct Legacy: Encodable {
            var entries: [CareEntry] = []
            var chat: [ChatLine]
            var sampleWeek = SampleCareWeek()
        }
        let historical = ChatLine(caregiver: true, text: "Earlier message")
        try JSONEncoder().encode(Legacy(chat: [historical])).write(to: directory.appending(path: "records.json"))
        let store = CareStore(storageDirectory: directory)
        try expect(!store.unavailable && !store.canEditMessage(historical.id), "legacy messages are copy-only")

        func start(_ text: String) throws -> (ChatLine, ChatLine) {
            let line = ChatLine(caregiver: true, text: text)
            let reply = ChatLine(caregiver: false, text: "")
            try store.beginMessage(line, reply: reply)
            return (line, reply)
        }
        let (feed, feedReply) = try start("60 mL and a wet diaper")
        let bottle = CareEntry(kind: .bottle, date: feed.date, amount: 60)
        let diaper = CareEntry(kind: .diaper, date: feed.date, diaper: .wet)
        try store.save([bottle, diaper], replacingReply: feedReply.id, agentAction: "logMultiple")
        try store.save([CareEntry(kind: .nap)], replacingReply: feedReply.id, agentAction: "logNap")
        try expect(store.entries.count == 2, "repeated original completion must have one effect")
        let (nap, napReply) = try start("Nap")
        let napEntry = CareEntry(kind: .nap)
        try store.save([napEntry], replacingReply: napReply.id)

        let edit = try store.prepareEdit(feed.id)
        try expect(edit.submittedAt == feed.date && edit.entries == [napEntry], "prepare retains anchor and unrelated care")
        let revised = CareEntry(kind: .bottle, date: edit.submittedAt.addingTimeInterval(-600), amount: 75)
        try store.commitEdit(edit, text: "75 mL ten minutes ago", entries: [revised], reply: nil, agentAction: "logBottle")
        try expect(store.entries.count == 2 && store.lastChatEntry?.id == napEntry.id, "preserve later care and correction target")
        let saved = store.entries.first { $0.id == bottle.id }
        try expect(saved?.amount == 75 && saved?.date == revised.date, "edit updates original bottle and occurrence")
        try expect(store.wasMessageEdited(feed.id) && store.chat.filter { $0.id == feedReply.id }.count == 1, "receipt replaced in place")
        do {
            try store.commitEdit(edit, text: "stale", entries: [], reply: "stale")
            throw Failure(message: "stale edit accepted")
        } catch CareStore.EditFailure.changed {}

        // A subsequent correction owns its change independently from the original message.
        let (correction, correctionReply) = try start("Correct the last nap")
        var updated = napEntry
        updated.end = napEntry.date.addingTimeInterval(900)
        try store.save([updated], replacingReply: correctionReply.id)
        do {
            _ = try store.prepareEdit(nap.id)
            throw Failure(message: "editing a superseded record must conflict")
        } catch CareStore.EditFailure.changed {}
        let change = try store.prepareEdit(correction.id)
        try expect(change.previousEntry == napEntry && change.entries.contains(napEntry), "restore pre-correction care")
        try store.commitEdit(change, text: "Thank you", entries: [], reply: "You’re welcome.")
        try expect(store.entries.contains(napEntry) && store.entries.contains(where: { $0.id == bottle.id }), "rollback correction independently")
        let napEdit = try store.prepareEdit(nap.id)
        let (lateChange, lateReply) = try start("Correct the nap")
        try store.save([updated], replacingReply: lateReply.id)
        do {
            try store.commitEdit(napEdit, text: "delete", entries: [], reply: "Done")
            throw Failure(message: "concurrent correction accepted")
        } catch CareStore.EditFailure.changed {}
        try expect(store.entries.contains(updated) && !store.wasMessageEdited(nap.id), "conflict is atomic")
        let (_, lookupReply) = try start("When was the last feed?")
        try store.updateReply(lookupReply.id, text: "75 mL", agentAction: "latestFeed")
        try store.updateReply(lookupReply.id, text: "Duplicate", agentAction: "latestFeed")
        let (_, failedReply) = try start("Hello")
        try store.updateReply(failedReply.id, text: "Unavailable", agentAction: "turn", outcome: .failed)
        try store.recordProactiveAgentAction("nextStep", outcome: .completed)
        struct Journal: Decodable { let agentActions: [AgentAction] }
        let data = try Data(contentsOf: directory.appending(path: "records.json"))
        let actions = try JSONDecoder().decode(Journal.self, from: data).agentActions
        try expect(actions.map(\.name) == ["logMultiple", "logBottle", "latestFeed", "turn", "nextStep"], "journal includes each distinct execution")
        try expect(Set(actions[0].recordIDs) == [bottle.id, diaper.id], "journal links both records in a group")
        try expect(actions[1].revision == 1 && actions[1].messageID == feed.id, "journal records replay separately")
        try expect(actions[3].outcome == .failed && actions[4].trigger == .proactive && actions[4].messageID == nil, "journal distinguishes failure and autonomous actions")
        let reopened = CareStore(storageDirectory: directory)
        try expect(reopened.wasMessageEdited(feed.id) && reopened.canEditMessage(lateChange.id), "journal survives relaunch")
        try expect(!reopened.canEditMessage(historical.id), "relaunch preserves legacy state")

        try expect(reopened.canUndo(receipt: lateReply.id) && !reopened.canUndo(receipt: napReply.id), "show only applicable receipt actions")
        try reopened.undo(receipt: lateReply.id)
        try reopened.undo(receipt: lateReply.id)
        try expect(reopened.entries.contains(napEntry) && reopened.chat.suffix(2).map(\.caregiver) == [true, false], "undo restores old entry and records both turns")
        let afterUndo = CareStore(storageDirectory: directory)
        try expect(!afterUndo.canUndo(receipt: lateReply.id) && afterUndo.canUndo(receipt: feedReply.id), "independent receipts survive restart")
        try afterUndo.undo(receipt: feedReply.id)
        try expect(afterUndo.entries == [napEntry], "historical group undo preserves newer care")

        print("Passed legacy loading, group replay, stable IDs, relative time, repeated replies, conflict rollback, and journal persistence.")
    }
}
