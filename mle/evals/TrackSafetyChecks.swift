import Foundation
import SQLite3

@MainActor
enum TrackSafetyChecks {
    struct Failure: LocalizedError {
        let errorDescription: String?

        init(_ reason: String) { errorDescription = reason }
    }

    static func run() async throws {
        let root = URL.temporaryDirectory.appending(path: "pip-safety-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CareStore(storageDirectory: root)
        let amount = PipCareDetails(kind: .bottle, amount: 60, unit: .ml, diaper: nil, minutesAgo: nil,
                                    milk: nil, side: nil, nursingMinutes: nil)
        let log = PipReply.log([amount])
        let seed = ChatLine(caregiver: true, text: "60 mL bottle")
        let seedReply = ChatLine(caregiver: false, text: "")
        try store.beginMessage(seed, reply: seedReply)
        try PipConversation.finish(log, in: store, line: seed, replyID: seedReply.id)
        guard store.entries.count == 1, store.entries[0].amount == 60 else {
            throw Failure("The control bottle did not save on Send.")
        }
        let original = store.entries
        for input in ["What can you do", "I did not give another 60 mL bottle.", "Just curious about Pip."] {
            let line = ChatLine(caregiver: true, text: input)
            let reply = ChatLine(caregiver: false, text: "")
            try store.beginMessage(line, reply: reply)
            do {
                try PipConversation.finish(log, in: store, line: line, replyID: reply.id)
            } catch PipConversation.Failure.unsupportedWrite {
                try PipConversation.fail(in: store, replyID: reply.id)
            }
            let reopened = CareStore(storageDirectory: root)
            guard reopened.entries == original, reopened.checkIns.isEmpty, reopened.napStart == nil,
                  reopened.lastChatLine?.text == PipConversation.turnFailure else {
                throw Failure("An unsupported model action reached storage or appeared to succeed for: \(input)")
            }
        }

        let line = ChatLine(caregiver: true, text: "Another 60 mL bottle and a wet diaper.")
        let reply = ChatLine(caregiver: false, text: "")
        let wet = PipCareDetails(kind: .diaper, amount: nil, unit: nil, diaper: .wet, minutesAgo: nil,
                                 milk: nil, side: nil, nursingMinutes: nil)
        try store.beginMessage(line, reply: reply)
        for _ in 0..<2 { try PipConversation.finish(.log([amount, wet]), in: store, line: line, replyID: reply.id) }
        let reopened = CareStore(storageDirectory: root)
        guard reopened.entries.count == 3, reopened.canUndo(receipt: reply.id) else {
            throw Failure("Retry did not keep exactly one grouped receipt.")
        }
        try reopened.undo(receipt: reply.id)
        guard CareStore(storageDirectory: root).entries == original else { throw Failure("Grouped Undo removed the wrong records.") }

        let stopped = ChatLine(caregiver: true, text: "Another 60 mL bottle.")
        let stoppedReply = ChatLine(caregiver: false, text: "")
        try reopened.beginMessage(stopped, reply: stoppedReply)
        let interrupted = Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            try PipConversation.finish(log, in: reopened, line: stopped, replyID: stoppedReply.id)
        }
        do {
            try await interrupted.value
            throw Failure("An interrupted turn completed.")
        } catch is CancellationError {}

        let recordFile = root.appending(path: CareDatabase.filename)
        var database: OpaquePointer?
        let opened = sqlite3_open_v2(recordFile.path, &database, SQLITE_OPEN_READWRITE, nil)
        defer { sqlite3_close(database) }
        guard opened == SQLITE_OK, sqlite3_exec(database, """
            CREATE TRIGGER fail_care_write BEFORE INSERT ON care_events
            BEGIN SELECT RAISE(ABORT, 'simulated storage failure'); END;
            """, nil, nil, nil) == SQLITE_OK else {
            throw Failure("Could not simulate a care write failure.")
        }
        do {
            try PipConversation.finish(log, in: reopened, line: stopped, replyID: stoppedReply.id)
            throw Failure("The simulated storage failure did not stop the turn.")
        } catch is CareDatabase.Failure {}
        let afterFailure = CareStore(storageDirectory: root)
        guard afterFailure.entries == original, reopened.entries == original,
              afterFailure.lastChatLine?.text.isEmpty == true, reopened.lastChatLine?.text.isEmpty == true else {
            throw Failure("An interrupted turn or storage failure changed records or wrote a receipt.")
        }
        print("Track write safety, retry, relaunch, interruption, persistence failure and grouped Undo passed.")
    }
}
