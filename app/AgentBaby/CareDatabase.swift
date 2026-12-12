import Foundation
import SQLite3

final class CareDatabase {
    static let filename = "records.sqlite"

    enum Records: String {
        case care = "care_events"
        case reminders
        case suggestions = "reminder_suggestions"
        case handoffs
        case agentActions = "agent_actions"
    }

    struct ChatPage {
        let lines: [ChatLine]
        let oldest: Int64?
        let hasOlder: Bool
    }

    struct Failure: Error {
        let code: Int32
    }

    static func diagnosticFailure(_ error: Error) -> HealthDiagnostics.Failure {
        if error is InspectionLimit { return .init(kind: .limit) }
        if let failure = error as? Failure { return .init(kind: .sqlite, code: Int(failure.code)) }
        return .classify(error)
    }

    private enum Value {
        case text(String), integer(Int64), real(Double), blob(Data), null
    }

    private let connection: OpaquePointer
    private let readOnly: Bool
    private var inspectionRows = 0
    private var inspectionBytes = 0
    private struct InspectionLimit: Error {}
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private static func openConnection(at file: URL, readOnly: Bool = false) throws -> OpaquePointer {
        var handle: OpaquePointer?
        var flags = readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
        #if os(iOS)
        if !readOnly { flags |= SQLITE_OPEN_FILEPROTECTION_COMPLETE }
        #endif
        let result = sqlite3_open_v2(file.path, &handle, flags, nil)
        guard result == SQLITE_OK, let handle else {
            sqlite3_close(handle)
            throw Failure(code: result)
        }
        return handle
    }

    init(file: URL, readOnly: Bool = false) throws {
        connection = try Self.openConnection(at: file, readOnly: readOnly)
        self.readOnly = readOnly
        try check(sqlite3_extended_result_codes(connection, 1))
        try check(sqlite3_busy_timeout(connection, 3_000))
        if readOnly {
            _ = sqlite3_limit(connection, SQLITE_LIMIT_LENGTH, 512 * 1_024)
            return
        }
        try execute("PRAGMA journal_mode = DELETE")
        try execute("PRAGMA synchronous = FULL")
        try execute("PRAGMA secure_delete = ON")
        try execute("PRAGMA foreign_keys = ON")
    }

    deinit { sqlite3_close(connection) }

    func backup(to file: URL) throws {
        let handle = try Self.openConnection(at: file)
        defer { sqlite3_close(handle) }
        guard let backup = sqlite3_backup_init(handle, "main", connection, "main") else {
            throw Failure(code: sqlite3_errcode(handle))
        }
        let copied = sqlite3_backup_step(backup, -1)
        let finished = sqlite3_backup_finish(backup)
        guard copied == SQLITE_DONE else { throw Failure(code: copied) }
        try check(finished)
    }

    func initialize(observing span: HealthDiagnostics.Span? = nil, importLegacy: () throws -> Bool) throws -> Bool {
        try transaction(observing: span) {
            let version = try read("PRAGMA user_version") { sqlite3_column_int($0, 0) }.first
            if version == 1 {
                try execute("ALTER TABLE chat ADD COLUMN verified_tracking_reply INTEGER")
                try execute("PRAGMA user_version = 2")
            }
            if version == 1 || version == 2 {
                return try read("SELECT value FROM metadata WHERE key = 'legacy_imported'") {
                    sqlite3_column_int($0, 0) == 1
                }.first == true
            }
            guard version == 0 else { throw Failure(code: SQLITE_SCHEMA) }
            try execute("""
                CREATE TABLE metadata (key TEXT PRIMARY KEY NOT NULL, value BLOB NOT NULL);
                CREATE TABLE chat (
                    position INTEGER PRIMARY KEY,
                    id TEXT NOT NULL UNIQUE,
                    sent_at REAL NOT NULL,
                    caregiver INTEGER NOT NULL CHECK (caregiver IN (0, 1)),
                    text TEXT NOT NULL,
                    offer TEXT,
                    resolved INTEGER,
                    add_entry INTEGER,
                    suggestion_id TEXT,
                    pending_entries BLOB,
                    verified_tracking_reply INTEGER
                );
                CREATE INDEX chat_visible ON chat(position) WHERE text <> '';
                CREATE INDEX chat_open_offers ON chat(offer) WHERE offer IS NOT NULL AND resolved IS NOT 1;
                CREATE TABLE message_actions (
                    message_id TEXT PRIMARY KEY NOT NULL REFERENCES chat(id),
                    reply_id TEXT UNIQUE NOT NULL REFERENCES chat(id),
                    payload BLOB NOT NULL
                );
                """)
            for table in [Records.care, .reminders, .suggestions, .handoffs, .agentActions] {
                try execute("""
                    CREATE TABLE \(table.rawValue) (
                        id TEXT PRIMARY KEY NOT NULL,
                        position INTEGER NOT NULL,
                        instant REAL NOT NULL,
                        payload BLOB NOT NULL
                    );
                    CREATE INDEX \(table.rawValue)_order ON \(table.rawValue)(position);
                    CREATE INDEX \(table.rawValue)_instant ON \(table.rawValue)(instant);
                    """)
            }
            let imported = try importLegacy()
            if imported { try execute("INSERT INTO metadata VALUES ('legacy_imported', 1)") }
            try execute("PRAGMA user_version = 2")
            return imported
        }
    }

    func transaction<T>(observing span: HealthDiagnostics.Span? = nil, readOnly: Bool = false,
                        _ work: () throws -> T) throws -> T {
        let begin = readOnly ? "BEGIN" : "BEGIN IMMEDIATE"
        if let span {
            try span.measure(.transactionBegin, classify: Self.diagnosticFailure) { try execute(begin) }
        } else {
            try execute(begin)
        }
        do {
            let value = try work()
            let start = ContinuousClock.now
            do {
                try execute("COMMIT")
                span?.record(.transaction, .committed, since: start)
            } catch {
                span?.record(.transaction, .failed, since: start, failure: Self.diagnosticFailure(error))
                throw error
            }
            return value
        } catch {
            do {
                try execute("ROLLBACK")
                span?.record(.rollback)
            } catch {
                span?.record(.rollback, .failed, failure: Self.diagnosticFailure(error))
            }
            throw error
        }
    }

    func readPreferences<T: Decodable>(_ type: T.Type) throws -> T? {
        try read("SELECT value FROM metadata WHERE key = 'preferences'") {
            try decode(type, from: $0, at: 0)
        }.first
    }

    func writePreferences<T: Encodable>(_ preferences: T) throws {
        try write("INSERT OR REPLACE INTO metadata VALUES ('preferences', ?)", [.blob(try encoder.encode(preferences))])
    }

    func readRecords<T: Decodable>(_ type: T.Type, from table: Records) throws -> [T] {
        try read("SELECT payload FROM \(table.rawValue) ORDER BY position") { try decode(type, from: $0, at: 0) }
    }

    func syncRecords<T: Codable & Equatable>(_ next: [T], replacing previous: [T], in table: Records,
                                             id: (T) -> String, date: (T) -> Date) throws {
        let existing = Dictionary(previous.enumerated().map { (id($0.element), $0) }, uniquingKeysWith: { first, _ in first })
        let retained = Set(next.map(id))
        guard retained.count == next.count else { throw Failure(code: SQLITE_CONSTRAINT) }
        for key in existing.keys where !retained.contains(key) {
            try write("DELETE FROM \(table.rawValue) WHERE id = ?", [.text(key)])
        }
        for (position, record) in next.enumerated() {
            let key = id(record)
            if let old = existing[key], old.offset == position, old.element == record { continue }
            try write("""
                INSERT INTO \(table.rawValue) (id, position, instant, payload) VALUES (?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET position = excluded.position, instant = excluded.instant, payload = excluded.payload
                """, [.text(key), .integer(Int64(position)), .real(date(record).timeIntervalSinceReferenceDate),
                      .blob(try encoder.encode(record))])
        }
    }

    func appendAgentAction(_ action: AgentAction) throws {
        try write("INSERT INTO agent_actions VALUES (?, (SELECT COALESCE(MAX(position) + 1, 0) FROM agent_actions), ?, ?)",
                  [.text(action.id.uuidString), .real(action.date.timeIntervalSinceReferenceDate), .blob(try encoder.encode(action))])
    }

    func clearConversation() throws {
        try execute("DELETE FROM message_actions; DELETE FROM chat; DELETE FROM agent_actions")
    }

    private static let chatColumns = "id, sent_at, caregiver, text, offer, resolved, add_entry, suggestion_id, pending_entries, verified_tracking_reply"

    func chatPage(limit: Int, before cursor: Int64? = nil, including reply: UUID? = nil) throws -> ChatPage {
        guard limit > 0, limit < Int.max else { return ChatPage(lines: [], oldest: nil, hasOlder: false) }
        let before = cursor.map { _ in "AND position < ?" } ?? ""
        let bounds = (cursor.map { [Value.integer($0)] } ?? []) + [.integer(Int64(limit) + 1)]
        let rows = try read("""
            SELECT position, \(Self.chatColumns) FROM chat
            WHERE text <> '' \(before) ORDER BY position DESC LIMIT ?
            """, bounds, positionedChatLine)
        let page = Array(rows.prefix(limit).reversed())
        let lines = try includingPendingReply(reply, in: page, before: cursor)
        return ChatPage(lines: lines, oldest: page.first?.position, hasOlder: rows.count > limit)
    }

    func chatWindow(from oldest: Int64, including reply: UUID?) throws -> ChatPage {
        let rows = try read("""
            SELECT position, \(Self.chatColumns) FROM chat
            WHERE text <> '' AND position >= ? ORDER BY position
            """, [.integer(oldest)], positionedChatLine)
        let hasOlder = try !read("SELECT 1 FROM chat WHERE text <> '' AND position < ? LIMIT 1",
                                 [.integer(oldest)]) { _ in true }.isEmpty
        return ChatPage(lines: try includingPendingReply(reply, in: rows), oldest: oldest, hasOlder: hasOlder)
    }

    private func positionedChatLine(_ row: OpaquePointer) throws -> (position: Int64, line: ChatLine) {
        (position: sqlite3_column_int64(row, 0), line: try chatLine(from: row, at: 1))
    }

    private func includingPendingReply(_ id: UUID?, in rows: [(position: Int64, line: ChatLine)],
                                       before cursor: Int64? = nil) throws -> [ChatLine] {
        var lines = rows.map(\.line)
        guard let id, let reply = try read("""
            SELECT position, \(Self.chatColumns) FROM chat WHERE id = ? AND text = ''
            """, [.text(id.uuidString)], positionedChatLine).first,
            reply.position >= (rows.first?.position ?? Int64.min),
            reply.position < (cursor ?? Int64.max) else { return lines }
        let index = rows.firstIndex { $0.position > reply.position } ?? lines.endIndex
        lines.insert(reply.line, at: index)
        return lines
    }

    func recentChat(limit: Int, before id: UUID?) throws -> [ChatLine] {
        let position = try id.flatMap { id in
            try read("SELECT position FROM chat WHERE id = ?", [.text(id.uuidString)]) { sqlite3_column_int64($0, 0) }.first
        }
        return try chatPage(limit: limit, before: position).lines
    }

    func readChat() throws -> [ChatLine] {
        try read("SELECT \(Self.chatColumns) FROM chat ORDER BY position") { try chatLine(from: $0) }
    }

    func lastChatLine() throws -> ChatLine? {
        try read("SELECT \(Self.chatColumns) FROM chat ORDER BY position DESC LIMIT 1") { try chatLine(from: $0) }.first
    }

    func chatLine(_ id: UUID) throws -> ChatLine? {
        try read("SELECT \(Self.chatColumns) FROM chat WHERE id = ?", [.text(id.uuidString)]) { try chatLine(from: $0) }.first
    }

    func hasUnresolvedOffer(_ kind: CareKind) throws -> Bool {
        try !read("SELECT 1 FROM chat WHERE offer = ? AND resolved IS NOT 1 LIMIT 1", [.text(kind.rawValue)]) { _ in true }.isEmpty
    }

    func insertChat(_ line: ChatLine) throws {
        try write("INSERT INTO chat (\(Self.chatColumns)) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)", try chatValues(line))
    }

    func updateChat(_ line: ChatLine) throws {
        let values = try chatValues(line)
        try write("""
            UPDATE chat SET sent_at = ?, caregiver = ?, text = ?, offer = ?, resolved = ?,
                add_entry = ?, suggestion_id = ?, pending_entries = ?, verified_tracking_reply = ? WHERE id = ?
            """, Array(values.dropFirst()) + [values[0]])
    }

    func writeMessageAction<T: Encodable>(_ action: T, message: UUID, reply: UUID) throws {
        try write("""
            INSERT INTO message_actions (message_id, reply_id, payload) VALUES (?, ?, ?)
            ON CONFLICT(message_id) DO UPDATE SET payload = excluded.payload
            """, [.text(message.uuidString), .text(reply.uuidString), .blob(try encoder.encode(action))])
    }

    func readMessageAction<T: Decodable>(_ type: T.Type, message: UUID) throws -> T? {
        try read("SELECT payload FROM message_actions WHERE message_id = ?", [.text(message.uuidString)]) {
            try decode(type, from: $0, at: 0)
        }.first
    }

    func readMessageAction<T: Decodable>(_ type: T.Type, reply: UUID) throws -> (key: UUID, value: T)? {
        try read("SELECT message_id, payload FROM message_actions WHERE reply_id = ?", [.text(reply.uuidString)]) {
            (key: try requiredUUID(from: $0, at: 0), value: try decode(type, from: $0, at: 1))
        }.first
    }

    func readMessageActions<T: Decodable>(_ type: T.Type) throws -> [(key: UUID, value: T)] {
        try read("SELECT message_id, payload FROM message_actions ORDER BY message_id") {
            (key: try requiredUUID(from: $0, at: 0), value: try decode(type, from: $0, at: 1))
        }
    }

    private func chatValues(_ line: ChatLine) throws -> [Value] {
        [.text(line.id.uuidString), .real(line.date.timeIntervalSinceReferenceDate),
         .integer(line.caregiver ? 1 : 0), .text(line.text), line.offer.map { .text($0.rawValue) } ?? .null,
         line.resolved.map { .integer($0 ? 1 : 0) } ?? .null, line.addEntry.map { .integer($0 ? 1 : 0) } ?? .null,
         line.suggestionID.map { .text($0.uuidString) } ?? .null,
         try line.pendingEntries.map { .blob(try encoder.encode($0)) } ?? .null,
         line.verifiedTrackingReply.map { .integer($0 ? 1 : 0) } ?? .null]
    }

    private func chatLine(from row: OpaquePointer, at column: Int32 = 0) throws -> ChatLine {
        guard let text = columnText(row, at: column + 3) else { throw Failure(code: SQLITE_CORRUPT) }
        let offer = try columnText(row, at: column + 4).map { value in
            guard let kind = CareKind(rawValue: value) else { throw Failure(code: SQLITE_CORRUPT) }
            return kind
        }
        return try ChatLine(
            id: requiredUUID(from: row, at: column), date: Date(timeIntervalSinceReferenceDate: sqlite3_column_double(row, column + 1)),
            caregiver: sqlite3_column_int(row, column + 2) != 0, text: text, offer: offer,
            resolved: optionalBool(row, at: column + 5), addEntry: optionalBool(row, at: column + 6),
            suggestionID: sqlite3_column_type(row, column + 7) == SQLITE_NULL ? nil : requiredUUID(from: row, at: column + 7),
            pendingEntries: sqlite3_column_type(row, column + 8) == SQLITE_NULL ? nil : decode([CareEntry].self, from: row, at: column + 8),
            verifiedTrackingReply: optionalBool(row, at: column + 9)
        )
    }

    private func optionalBool(_ row: OpaquePointer, at column: Int32) -> Bool? {
        sqlite3_column_type(row, column) == SQLITE_NULL ? nil : sqlite3_column_int(row, column) != 0
    }

    private func requiredUUID(from row: OpaquePointer, at column: Int32) throws -> UUID {
        guard let id = columnText(row, at: column).flatMap(UUID.init(uuidString:)) else { throw Failure(code: SQLITE_CORRUPT) }
        return id
    }

    private func columnText(_ row: OpaquePointer, at column: Int32) -> String? {
        guard let bytes = sqlite3_column_text(row, column) else { return nil }
        return String(decoding: UnsafeBufferPointer(start: bytes, count: Int(sqlite3_column_bytes(row, column))), as: UTF8.self)
    }

    private func decode<T: Decodable>(_ type: T.Type, from row: OpaquePointer, at column: Int32) throws -> T {
        guard let bytes = sqlite3_column_blob(row, column) else { throw Failure(code: SQLITE_CORRUPT) }
        return try decoder.decode(type, from: Data(bytes: bytes, count: Int(sqlite3_column_bytes(row, column))))
    }

    private func check(_ code: Int32) throws {
        guard code == SQLITE_OK else { throw Failure(code: code) }
    }

    private func execute(_ sql: String) throws {
        try check(sqlite3_exec(connection, sql, nil, nil, nil))
    }

    private func withStatement<T>(_ sql: String, _ values: [Value], _ body: (OpaquePointer) throws -> T) throws -> T {
        var statement: OpaquePointer?
        try check(sqlite3_prepare_v2(connection, sql, -1, &statement, nil))
        guard let statement else { throw Failure(code: SQLITE_MISUSE) }
        defer { sqlite3_finalize(statement) }
        for (index, value) in values.enumerated() {
            let column = Int32(index + 1)
            let result: Int32
            switch value {
            case .text(let text):
                result = text.withCString { sqlite3_bind_text(statement, column, $0, Int32(text.utf8.count), Self.transient) }
            case .integer(let integer):
                result = sqlite3_bind_int64(statement, column, integer)
            case .real(let real):
                result = sqlite3_bind_double(statement, column, real)
            case .blob(let data):
                result = data.withUnsafeBytes { sqlite3_bind_blob(statement, column, $0.baseAddress, Int32($0.count), Self.transient) }
            case .null:
                result = sqlite3_bind_null(statement, column)
            }
            try check(result)
        }
        return try body(statement)
    }

    private func write(_ sql: String, _ values: [Value]) throws {
        try withStatement(sql, values) { statement in
            let result = sqlite3_step(statement)
            guard result == SQLITE_DONE else { throw Failure(code: result) }
        }
    }

    private func read<T>(_ sql: String, _ values: [Value] = [], _ row: (OpaquePointer) throws -> T) throws -> [T] {
        try withStatement(sql, values) { statement in
            var rows: [T] = []
            while true {
                let result = sqlite3_step(statement)
                if result == SQLITE_DONE { return rows }
                if readOnly, result == SQLITE_TOOBIG { throw InspectionLimit() }
                guard result == SQLITE_ROW else { throw Failure(code: result) }
                if readOnly { try inspectBudget(statement) }
                rows.append(try row(statement))
            }
        }
    }

    private func inspectBudget(_ statement: OpaquePointer) throws {
        try Task.checkCancellation()
        inspectionRows += 1
        guard inspectionRows <= 50_000 else { throw InspectionLimit() }
        var bytes = 0
        for index in 0..<sqlite3_column_count(statement) {
            let type = sqlite3_column_type(statement, index)
            if type == SQLITE_TEXT || type == SQLITE_BLOB {
                bytes += Int(sqlite3_column_bytes(statement, index))
            }
        }
        inspectionBytes += bytes
        guard bytes <= 512 * 1_024, inspectionBytes <= 32 * 1_024 * 1_024 else { throw InspectionLimit() }
    }

}
