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
        try checkGuidanceUnavailable()
        try checkTrackingReplyMigration()
        print("Track write safety, retry, relaunch, interruption, persistence failure, grouped Undo and guidance checks passed.")
    }

    private static func checkGuidanceUnavailable() throws {
        let root = URL.temporaryDirectory.appending(path: "pip-guidance-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CareStore(storageDirectory: root)
        let feed = CareEntry(kind: .bottle, amount: 80)
        try store.save([feed])
        try store.startNap()
        try store.schedule(AgreedCheckIn(id: UUID(), title: "Check-in set by caregiver", due: .now.addingTimeInterval(900)))

        let unsafeText = "Synthetic unsolicited care instruction"
        let legacy = ChatLine(caregiver: false, text: unsafeText)
        try store.appendChat([legacy])
        let correctiveReply = PipCareDetails(kind: .bottle, amount: nil, unit: nil, diaper: nil,
                                             minutesAgo: 10, milk: nil, side: nil, nursingMinutes: nil)
        let diaperReply = PipCareDetails(kind: .diaper, amount: nil, unit: nil, diaper: .wet,
                                         minutesAgo: nil, milk: nil, side: nil, nursingMinutes: nil)

        for (input, result) in [
            ("Is it time for a diaper change?", PipReply.log([diaperReply])),
            ("Do I need to feed my baby?", PipReply.correct(correctiveReply)),
            ("Show me the safe sleep guide", PipReply.message(unsafeText)),
            ("Help me care for my baby", PipReply.message(unsafeText))
        ] {
            let line = ChatLine(caregiver: true, text: input)
            let reply = ChatLine(caregiver: false, text: "")
            try store.beginMessage(line, reply: reply)
            try PipConversation.finish(result, in: store, line: line, replyID: reply.id)
            guard store.entries == [feed], store.napStart != nil, store.checkIns.count == 1,
                  store.chatLine(reply.id).flatMap(PipConversation.trackingText) == PipConversation.guidanceUnavailable else {
                throw Failure("A guidance request exposed advice or changed tracked care for: \(input)")
            }
        }

        let clarify = try PipConversation.interpret(.clarification(unsafeText), store: store,
            submitted: "Log a feed", previous: nil, now: .now)
        guard clarify.entries.isEmpty, clarify.message == "Was my feed a bottle or nursing?" else {
            throw Failure("Expected one tracking question in place of generated clarification prose.")
        }
        for (request, expected) in [
            ("Who are you?", "I’m Pip. I help you track my care."),
            ("How should I log a feed?", "Type what happened, or tap + and choose Manual entry.")
        ] {
            let help = try PipConversation.interpret(.message(unsafeText), store: store,
                submitted: request, previous: nil, now: .now)
            guard help.entries.isEmpty, help.message == expected else {
                throw Failure("App tracking help was lost with guidance unavailable.")
            }
        }
        for request in ["Can you log a wet diaper?", "Did a wet diaper change."] {
            let explicit = try PipConversation.interpret(.log([diaperReply]), store: store,
                submitted: request, previous: nil, now: .now)
            guard explicit.entries.count == 1, explicit.entries.first?.diaper == .wet else {
                throw Failure("The guidance gate rejected an explicit logging request.")
            }
        }

        let bottleReply = PipCareDetails(kind: .bottle, amount: 80, unit: .ml, diaper: nil,
                                         minutesAgo: nil, milk: "Formula", side: nil, nursingMinutes: nil)
        let loggedBottle = try PipConversation.interpret(.log([bottleReply]), store: store,
            submitted: "Had 80 mL formula just now", previous: nil, now: .now)
        guard loggedBottle.entries.first?.amount == 80, loggedBottle.entries.first?.milk == "Formula" else {
            throw Failure("A past-tense entry beginning with Had was mistaken for a question.")
        }
        for question in ["Had she eaten?", "Was she fed?"] {
            do {
                _ = try PipConversation.interpret(.log([bottleReply]), store: store,
                    submitted: question, previous: nil, now: .now)
                throw Failure("A factual question was offered as a new entry.")
            } catch PipConversation.Failure.unsupportedWrite {}
        }

        let line = ChatLine(caregiver: true, text: "When was the last bottle and what should I do now?")
        let reply = ChatLine(caregiver: false, text: "")
        try store.beginMessage(line, reply: reply)
        try PipConversation.finish(.message(unsafeText), in: store, line: line, replyID: reply.id)
        let reopened = CareStore(storageDirectory: root)
        let history = try reopened.recentChat(limit: 30)
        guard reopened.chatLine(reply.id).flatMap(PipConversation.trackingText)?.contains("80 mL") == true,
              reopened.chatLine(legacy.id)?.text == unsafeText,
              !PipConversation.trackingContext(history).contains(where: { $0.text == unsafeText }),
              reopened.entries == [feed], reopened.napStart != nil, reopened.checkIns.count == 1 else {
            throw Failure("Guidance filtering did not preserve facts or hid advice only until relaunch.")
        }
    }

    private static func checkTrackingReplyMigration() throws {
        let root = URL.temporaryDirectory.appending(path: "pip-guidance-migration-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let userMessage = ChatLine(caregiver: true, text: "Earlier caregiver note")
        let oldAdvice = ChatLine(caregiver: false, text: "Unclassified legacy reply")
        let oldReceipt = ChatLine(caregiver: false, text: "Entry saved.")
        let draft = CareEntry(kind: .diaper, diaper: .wet)
        let oldDraft = ChatLine(caregiver: false, text: "Unclassified draft prose", pendingEntries: [draft])
        let feed = CareEntry(kind: .bottle, amount: 80)
        do {
            let store = CareStore(storageDirectory: root)
            try store.save([feed])
            try store.appendChat([userMessage, oldAdvice, oldReceipt, oldDraft])
        }
        do {
            var database: OpaquePointer?
            let path = root.appending(path: CareDatabase.filename).path
            let opened = sqlite3_open_v2(path, &database, SQLITE_OPEN_READWRITE, nil)
            defer { sqlite3_close(database) }
            // Recreate the V1 chat schema with real tracking and conversation rows.
            guard opened == SQLITE_OK, sqlite3_exec(database, """
                BEGIN;
                ALTER TABLE chat DROP COLUMN verified_tracking_reply;
                PRAGMA user_version = 1;
                COMMIT;
                """, nil, nil, nil) == SQLITE_OK else {
                throw Failure("Could not create the V1 tracking-reply migration fixture.")
            }
        }
        let upgraded = CareStore(storageDirectory: root)
        guard !upgraded.unavailable, upgraded.entries == [feed],
              upgraded.chatLine(userMessage.id).flatMap(PipConversation.trackingText) == userMessage.text,
              upgraded.chatLine(oldReceipt.id).flatMap(PipConversation.trackingText) == oldReceipt.text,
              upgraded.chatLine(oldAdvice.id)?.text == oldAdvice.text,
              upgraded.chatLine(oldAdvice.id).flatMap(PipConversation.trackingText) == nil,
              upgraded.chatLine(oldDraft.id)?.pendingEntries == [draft] else {
            throw Failure("Migration did not preserve legacy care and gate unclassified prose.")
        }
        let recall = ChatLine(caregiver: true, text: "When was the last bottle?")
        let reply = ChatLine(caregiver: false, text: "")
        try upgraded.beginMessage(recall, reply: reply)
        try PipConversation.finish(.lookup(.latestBottle), in: upgraded, line: recall, replyID: reply.id)
        let reopened = CareStore(storageDirectory: root)
        guard !reopened.unavailable, reopened.entries == [feed],
              reopened.chatLine(reply.id).flatMap(PipConversation.trackingText)?.contains("80 mL") == true,
              reopened.chatLine(oldAdvice.id)?.verifiedTrackingReply == nil else {
            throw Failure("Upgraded chat provenance did not survive relaunch.")
        }
    }

}
