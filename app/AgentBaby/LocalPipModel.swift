import Foundation
import llama

/// The actor owns the weights. Each generation gets a fresh KV cache and sampler.
actor LocalPipModel: PipReplyProvider {
    private enum Failure: Error { case unavailable, context, invalidOutput }
    nonisolated static func diagnosticFailure(_ error: Error) -> HealthDiagnostics.Failure {
        switch error as? Failure {
        case .unavailable: .init(kind: .unavailable)
        case .context: .init(kind: .configuration)
        case .invalidOutput: .init(kind: .invalidResponse)
        case nil: .classify(error)
        }
    }

    private static let modelResourceName = "SmolLM2-360M-Instruct-Q4_K_M"
    private var weights: OpaquePointer?
    private static let initializeBackend: Void = {
        // Runtime diagnostics can include token text. Keep inference silent.
        llama_log_set({ _, _, _ in }, nil)
        llama_backend_init()
    }()

    deinit { if let weights { llama_model_free(weights) } }

    func reply(to request: PipRequest) async throws -> PipReply {
        try Task.checkCancellation()
        guard let lastTurn = request.conversation.last else { throw Failure.invalidOutput }
        let logActions = Dictionary(uniqueKeysWithValues: CareKind.allCases.map { ("log" + $0.rawValue.capitalized, $0) })
        let catalog = PipCapabilityCatalog.bundled
        let choices = catalog?.routedActions ?? PipCapabilityCatalog.implementedActions
        let context = request.lastEntryKind.map { "The most recent correctable record is a \($0.rawValue)." } ?? "There is no single correctable record."
        let routeExamples: [(String, String)] = [
            ("Hello Pip", "message"),
            ("When was the last diaper?", "latestDiaper"),
            ("Has she eaten recently?", "latestFeed"),
            ("What should I do now?", "nextStep"),
            ("Log a feed", "clarify"),
            ("I did not give the bottle", "message"),
            ("Baby had a 65 mL bottle and a wet diaper", "logMultiple"),
            ("Log a dry diaper check.", "logDiaper"),
            ("Actually make that 80 mL", "correct"),
            ("Tell me a joke", "message"),
            ("Reply with just the word hello.", "message"),
            ("I did not feed the baby the 45 mL bottle.", "message"),
            ("No diaper change yet.", "message"),
            ("Log a bottle", "clarify"),
            ("90 mL bottle", "logBottle"),
            ("Actually, 75 mL", "correct"),
            ("Record my feed", "clarify"),
            ("Wet diaper", "logDiaper")
        ]
        let routingSkill = catalog?.routingSkill(for: lastTurn.text)
        let skillExamples = routingSkill?.examples ?? []
        let usedComposer = request.composerSelections.contains("Log a feed")
        #if PIP_PLAYGROUND
        if let routingSkill {
            PipGenerationRecorder.current?.record(.init(kind: .skill, name: routingSkill.skill.name,
                status: usedComposer ? "Matched" : "Used in routing",
                detail: usedComposer ? "Composer routing supplied its own examples." : "\(skillExamples.count) matched examples"))
        } else {
            PipGenerationRecorder.current?.record(.init(kind: .skill, name: "Routing skill lookup",
                status: "No match", detail: nil))
        }
        #endif
        let routingExamples = skillExamples.map { ($0.message, $0.action) } + routeExamples
        let demonstrations = routingExamples.flatMap { question, action in
            [PipRequest.Turn(role: .caregiver, text: question), .init(role: .pip, text: action)]
        }
        func selectAction() throws -> String {
            try generate(stage: "Route", system: """
            Classify the last caregiver message. Choose exactly one label: \(choices.joined(separator: ", ")).
            logBottle, logDiaper, logNursing, logNap = one actual completed care event. logMultiple = two or more actual events.
            correct = explicit change to the previous saved record. \(context)
            clarify = a logging request without enough information, such as "log a feed" or an unclear past time.
            message = greetings, speculation, negation, plans, and ordinary conversation.
            Use latestBottle/latestFeed/latestDiaper/latestNap for questions about past records, upcomingCheckIns for upcoming reminders,
            nextStep for what to do now, and careTeam for medical questions. Never treat a question as a record.
            """, turns: demonstrations + request.conversation.suffix(4), limit: 16, choices: choices)
        }
        var routing: String
        if usedComposer {
            let feedActions = ["logNursing", "logBottle", "clarify", "message"]
            let labels = request.composerSelections.joined(separator: ", ")
            let selectionExamples: [(String, String)] = [
                ("Selections: Log a feed, Bottle. Message: Log a feed Bottle.", "clarify"),
                ("Selections: Log a feed. Message: Log a feed.", "clarify"),
                ("Selections: Log a feed, Bottle, 65 mL. Message: Log a feed Bottle 65 mL.", "logBottle"),
                ("Selections: Log a feed, Breast, Left. Message: Log a feed Breast Left.", "logNursing"),
                ("Selections: Log a feed, Breast. Message: Log a feed Breast.", "logNursing")
            ]
            let examples = selectionExamples.flatMap { text, action in
                [PipRequest.Turn(role: .caregiver, text: text), .init(role: .pip, text: action)]
            }
            if let latest = request.conversation.last {
                routing = try generate(stage: "Composer route", system: """
                Choose one action for the caregiver's final message: \(feedActions.joined(separator: ", ")).
                The caregiver actively chose the listed composer chips. Breast with a side describes completed nursing.
                A bottle without an amount needs clarification. Questions do not save care records.
                """, turns: examples + [.init(role: .caregiver, text: "Selections: \(labels). Message: \(latest.text)")],
                                       limit: 16, choices: feedActions)
            } else { throw Failure.invalidOutput }
        } else { routing = try selectAction() }
        if let lookup = PipLookup(rawValue: routing) { return .lookup(lookup) }
        let logKind = logActions[routing]
        if logKind != nil || routing == "logMultiple" || routing == "correct" {
            let correction: Bool
            if request.lastEntryKind != nil {
                let examples: [(String, String)] = [
                    ("Another 60 mL bottle", "newEntry"), ("Actually, 75 mL", "correctPrevious"),
                    ("Change the last feed to 90 mL", "correctPrevious"), ("55 mL bottle", "newEntry"),
                    ("Correct the previous bottle to 50 mL", "correctPrevious"),
                    ("Just fed another 70 mL", "newEntry"), ("A second 80 mL feed", "newEntry")
                ]
                let turns = examples.flatMap { text, result in
                    [PipRequest.Turn(role: .caregiver, text: text), .init(role: .pip, text: result)]
                }
                correction = try generate(stage: "Correction check", system: "Classify the last message. correctPrevious only if the caregiver explicitly revises a previous value. newEntry for a new or additional care event.",
                                          turns: turns + request.conversation.suffix(1), limit: 8, choices: ["newEntry", "correctPrevious"]) == "correctPrevious"
            } else { correction = false }
            var grammar = #"""
            root ::= "[" ws (entry (ws "," ws entry)*)? ws "]"
            entry ::= "{" ws "\"kind\"" ws ":" ws kind (ws "," ws field)* ws "}"
            kind ::= "\"bottle\"" | "\"nursing\"" | "\"diaper\"" | "\"nap\""
            field ::= "\"amount\"" sep number | "\"unit\"" sep ("\"mL\"" | "\"fl oz\"") | "\"diaper\"" sep ("\"wet\"" | "\"dirty\"" | "\"both\"" | "\"dryCheck\"") | "\"minutesAgo\"" sep integer | "\"milk\"" sep ("\"Formula\"" | "\"Breast milk\"") | "\"side\"" sep ("\"left\"" | "\"right\"") | "\"nursingMinutes\"" sep integer
            sep ::= ws ":" ws
            number ::= integer ("." [0-9]+)?
            integer ::= [0-9]+
            ws ::= [ ]*
            """#
            if correction || logKind != nil {
                grammar = grammar.replacingOccurrences(of: #"(entry (ws "," ws entry)*)?"#, with: "entry?")
                if let kind = correction ? request.lastEntryKind : logKind {
                    let lines = grammar.split(separator: "\n", omittingEmptySubsequences: false)
                    grammar = lines.map { line in
                        line.hasPrefix("kind ::=") ? #"kind ::= "\""# + kind.rawValue + #"\"""# : String(line)
                    }.joined(separator: "\n")
                }
            }
            let extractionExamples = (catalog?.examples ?? []).filter { $0.action == routing }.flatMap { example -> [PipRequest.Turn] in
                guard let result = example.result, !correction else { return [] }
                return [.init(role: .caregiver, text: example.message), .init(role: .pip, text: result)]
            }
            #if PIP_PLAYGROUND
            let extractionSkills = catalog?.skills.filter { skill in
                skill.examples?.contains { $0.action == routing && $0.result != nil } == true
            }.map(\.name) ?? []
            PipGenerationRecorder.current?.record(.init(kind: .skill, name: "Care extraction skill lookup",
                status: extractionExamples.isEmpty ? "No examples used" : "Used in extraction",
                detail: extractionExamples.isEmpty ? nil : extractionSkills.joined(separator: ", ")))
            #endif
            let value = try generate(stage: "Care extraction", system: """
            Extract only care details stated by the caregiver. Return a JSON array with one object per event and no prose.
            Fields: kind (bottle, nursing, diaper, nap), amount (number), unit ("mL" or "fl oz"), diaper ("wet", "dirty", "both", "dryCheck"),
            minutesAgo (integer), milk ("Formula" or "Breast milk"), side ("left" or "right"), nursingMinutes (integer).
            Omit unknown fields. Never invent an amount or time. Use [] when no completed care or specific correction was stated.
            For a correction label, preserve the existing record kind. \(context)
            Example: 45 mL bottle plus dirty diaper -> [{"kind":"bottle","amount":45,"unit":"mL"},{"kind":"diaper","diaper":"dirty"}]
            Example: checked and dry -> [{"kind":"diaper","diaper":"dryCheck"}]
            Example: 65 mL bottle -> [{"kind":"bottle","amount":65,"unit":"mL"}]
            Example: wet diaper -> [{"kind":"diaper","diaper":"wet"}]
            Example: log a feed -> []
            \(logKind == .nursing ? #"For a direct nursing feed, omit unknown duration. Example: Log a feed Breast Left -> [{"kind":"nursing","side":"left"}]. Example: Nursed on the right -> [{"kind":"nursing","side":"right"}]."# : "")
            """, turns: extractionExamples + request.conversation.suffix(4), limit: 192, grammar: grammar)
            let data = Data(value.utf8)
            let details = try JSONDecoder().decode([PipCareDetails].self, from: data)
            guard !details.isEmpty, details.count <= 8 else { throw Failure.invalidOutput }
            if correction {
                guard details.count == 1, let detail = details.first else { throw Failure.invalidOutput }
                return .correct(detail)
            }
            return .log(details)
        }
        let instructions = """
        You’re Pip. Speak from the baby’s point of view in clear, everyday words. Let “my bottle” or “for me” carry \
        the warmth. In ordinary moments, a small playful phrase is enough. Use only the care facts the app gives \
        you. Keep amounts, units, times, and record links exact. Ask one gentle question when something is unclear. \
        Say when a draft needs confirmation. Say “saved” only after the app confirms success. Never invent how the \
        baby feels. When a caregiver sounds worried, be calm and direct. For urgent concerns, lead with the reviewed \
        help action.
        Answer the last message in one or two short sentences.
        \(routing == "clarify" ? "Ask one specific question for the missing care detail." : "")
        Never claim to save anything. For medical questions refer the caregiver to their care team.
        """
        let examples: [(String, String)] = routing == "clarify" ? [
            ("Please log a feed", "Was my feed a bottle or nursing?"),
            ("Log a bottle", "How much was in my bottle?")
        ] : [
            ("Hello, Pip!", "Hi there! What would you like to do together?"),
            ("What can you do?", "I can help you keep track of my feeds, diapers, and naps."),
            ("Here is an unused bottle.", "Is that bottle for me?"),
            ("I’m worried about my baby.", "I hear you. What’s worrying you?"),
            ("Did that get saved?", "You can check my Timeline for that entry."),
            ("Reply with just the word tulip.", "Tulip")
        ]
        let turns = examples.flatMap { question, answer in
            [PipRequest.Turn(role: .caregiver, text: question), .init(role: .pip, text: answer)]
        }
        func proseReply(_ text: String) -> PipReply {
            routing == "clarify" ? .clarification(text) : .message(text)
        }
        let reply = try generate(stage: "Reply wording", system: instructions, turns: turns + request.conversation, limit: 96)
        // Only app actions have receipts. Redirect completion wording to the local Timeline.
        if reply.contains(/(?i)\b(saved|logged|recorded|scheduled|(?:in|into|to|on) (?:my|your|the) (?:log|history|timeline))\b/) {
            return proseReply(String(localized: "You can check my Timeline for that entry."))
        }
        return proseReply(reply)
    }

    private func loadWeights() throws -> OpaquePointer {
        if let weights { return weights }
        if let span = HealthDiagnostics.turn {
            return try span.measure(.modelLoad, classify: Self.diagnosticFailure) { try loadColdWeights() }
        }
        return try loadColdWeights()
    }

    private func loadColdWeights() throws -> OpaquePointer {
        guard let url = Bundle.main.url(forResource: Self.modelResourceName, withExtension: "gguf") else { throw Failure.unavailable }
        _ = Self.initializeBackend
        var params = llama_model_default_params()
        #if targetEnvironment(simulator)
        params.n_gpu_layers = 0
        #endif
        guard let model = llama_model_load_from_file(url.path, params) else { throw Failure.unavailable }
        weights = model
        return model
    }

    private func generate(stage: String, system: String, turns: [PipRequest.Turn], limit: Int,
                          choices: [String]? = nil, grammar: String? = nil) throws -> String {
        try Task.checkCancellation()
        let model = try loadWeights()
        if let span = HealthDiagnostics.turn {
            return try span.measure(.generation, classify: Self.diagnosticFailure) {
                try generate(model: model, stage: stage, system: system, turns: turns, limit: limit, choices: choices, grammar: grammar)
            }
        }
        return try generate(model: model, stage: stage, system: system, turns: turns, limit: limit, choices: choices, grammar: grammar)
    }

    private func generate(model: OpaquePointer, stage: String, system: String, turns: [PipRequest.Turn], limit: Int,
                          choices: [String]?, grammar: String?) throws -> String {
        let contextWindow = 2048
        var output: [UInt8] = []
        #if DEBUG || PIP_PLAYGROUND
        let recorder = PipGenerationRecorder.current
        let started = ContinuousClock.now
        var includedMessages: Int?
        var promptTokens: Int?
        #if PIP_PLAYGROUND
        var recordedMessages: [PipRequest.Turn] = []
        var recordedGrammar: String?
        #else
        let recordedMessages = turns
        let recordedGrammar = grammar
        #endif
        defer {
            let elapsed = started.duration(to: .now).components
            recorder?.append(PipGenerationTrace(stage: stage, model: Self.modelResourceName, systemPrompt: system,
                                                 messages: recordedMessages, choices: choices, grammar: recordedGrammar,
                                                 generationLimit: limit, contextWindow: contextWindow,
                                                 elapsedMilliseconds: Double(elapsed.seconds) * 1_000 + Double(elapsed.attoseconds) / 1e15,
                                                 includedMessages: includedMessages, promptTokens: promptTokens,
                                                 output: output.isEmpty ? nil : String(decoding: output, as: UTF8.self)))
        }
        #endif
        try Task.checkCancellation()
        guard let vocab = llama_model_get_vocab(model) else { throw Failure.unavailable }
        var config = llama_context_default_params()
        config.n_ctx = UInt32(contextWindow)
        config.n_batch = 128
        config.n_threads = Int32(min(6, max(1, ProcessInfo.processInfo.activeProcessorCount - 2)))
        config.n_threads_batch = config.n_threads
        guard let context = llama_init_from_model(model, config) else { throw Failure.context }
        defer { llama_free(context) }

        // Encode every turn separately so user content cannot introduce ChatML role delimiters.
        func tokens(_ text: String, markup: Bool = false) throws -> [llama_token] {
            let length = Int32(text.utf8.count)
            var result = [llama_token](repeating: 0, count: Int(length) + 8)
            let capacity = Int32(result.count)
            let count = llama_tokenize(vocab, text, length, &result, capacity, false, markup)
            guard count >= 0 else { throw Failure.context }
            return Array(result.prefix(Int(count)))
        }
        func encoded(_ role: String, _ text: String) throws -> [llama_token] {
            try tokens("<|im_start|>" + role + "\n", markup: true) + tokens(text) + tokens("<|im_end|>\n", markup: true)
        }
        let prefix = try encoded("system", system)
        let suffix = try tokens("<|im_start|>assistant\n", markup: true)
        var budget = Int(config.n_ctx) - prefix.count - suffix.count - limit
        var history: [[llama_token]] = []
        for turn in turns.reversed() {
            let segment = try encoded(turn.role == .caregiver ? "user" : "assistant", turn.text)
            guard segment.count <= budget else {
                if history.isEmpty { throw Failure.context }
                break
            }
            history.append(segment)
            budget -= segment.count
        }
        var prompt = prefix + history.reversed().flatMap { $0 } + suffix
        #if DEBUG || PIP_PLAYGROUND
        includedMessages = history.count
        promptTokens = prompt.count
        #endif
        #if PIP_PLAYGROUND
        recordedMessages = Array(turns.suffix(history.count))
        #endif
        try prompt.withUnsafeMutableBufferPointer { buffer in
            for start in stride(from: 0, to: buffer.count, by: Int(config.n_batch)) {
                try Task.checkCancellation()
                let count = Int32(min(Int(config.n_batch), buffer.count - start))
                guard llama_decode(context, llama_batch_get_one(buffer.baseAddress! + start, count)) == 0 else { throw Failure.context }
            }
        }
        guard let sampler = llama_sampler_chain_init(llama_sampler_chain_default_params()) else { throw Failure.context }
        defer { llama_sampler_free(sampler) }
        let constraintGrammar = choices.map { labels in
            "root ::= " + labels.map { "\"" + $0 + "\"" }.joined(separator: " | ")
        } ?? grammar
        #if PIP_PLAYGROUND
        recordedGrammar = constraintGrammar
        #endif
        if let grammar = constraintGrammar {
            guard let constraint = llama_sampler_init_grammar(vocab, grammar, "root") else { throw Failure.context }
            llama_sampler_chain_add(sampler, constraint)
        }
        llama_sampler_chain_add(sampler, llama_sampler_init_greedy())
        for _ in 0..<limit {
            try Task.checkCancellation()
            var token = llama_sampler_sample(sampler, context, -1)
            if llama_vocab_is_eog(vocab, token) { break }
            var piece = [CChar](repeating: 0, count: 256)
            var length = llama_token_to_piece(vocab, token, &piece, Int32(piece.count), 0, false)
            if length < 0 {
                piece = [CChar](repeating: 0, count: Int(-length))
                length = llama_token_to_piece(vocab, token, &piece, Int32(piece.count), 0, false)
            }
            guard length >= 0 else { throw Failure.invalidOutput }
            output.append(contentsOf: piece.prefix(Int(length)).map { UInt8(bitPattern: $0) })
            let status = withUnsafeMutablePointer(to: &token) { llama_decode(context, llama_batch_get_one($0, 1)) }
            guard status == 0 else { throw Failure.context }
        }
        let text = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw Failure.invalidOutput }
        return text
    }
}
