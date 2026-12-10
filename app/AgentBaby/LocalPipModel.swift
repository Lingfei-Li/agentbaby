import Foundation
import llama

/// The actor owns the weights. Each generation gets a fresh KV cache and sampler.
actor LocalPipModel: PipReplyProvider {
    private enum Failure: Error { case unavailable, context, invalidOutput }
    private var weights: OpaquePointer?
    private static let initializeBackend: Void = {
        // Runtime diagnostics can include token text. Keep inference silent.
        llama_log_set({ _, _, _ in }, nil)
        llama_backend_init()
    }()

    deinit { if let weights { llama_model_free(weights) } }

    func reply(to request: PipRequest) async throws -> PipReply {
        try Task.checkCancellation()
        guard let latest = request.conversation.last else { throw Failure.invalidOutput }
        if let draft = request.draftSummary {
            let instruction = "You are Pip. A caregiver has a pending draft. Briefly invite them to review it. Use one sentence. Nothing has been saved. Never add facts, quantities or medical advice. Verified draft status: \(draft)"
            let text = try generate(system: instruction, turns: [latest], limit: 48)
            return .message(text)
        }

        // Offer only tools that could answer this request. A small model with
        // every tool in its grammar tends to call unrelated tools for greetings.
        let candidates = request.availableLookups
        if !candidates.isEmpty {
            let actions = candidates.map(\.rawValue) + ["conversation"]
            let rules = "Choose the tool that answers the message. For ordinary conversation choose conversation. Options: " + actions.joined(separator: ", ")
            let routing = try generate(system: rules, turns: [latest], limit: 14, choices: actions)
            if let lookup = PipLookup(rawValue: routing) { return .lookup(lookup) }
            if candidates.contains(.careTeam) { return .lookup(.careTeam) }
        }
        let instructions = """
        You are Pip, a friendly care-tracking assistant. Answer the last message directly in one or two short sentences.
        You have no verified baby records in this conversation. Never infer what happened, claim to log anything, or promise actions.
        For health or medical advice, refer the caregiver to their care team. Do not give clinical instructions.
        """
        return .message(try generate(system: instructions, turns: request.conversation, limit: 96))
    }

    private func loadWeights() throws -> OpaquePointer {
        if let weights { return weights }
        guard let url = Bundle.main.url(forResource: "SmolLM2-360M-Instruct-Q4_K_M", withExtension: "gguf") else { throw Failure.unavailable }
        _ = Self.initializeBackend
        var params = llama_model_default_params()
        #if targetEnvironment(simulator)
        params.n_gpu_layers = 0
        #endif
        guard let model = llama_model_load_from_file(url.path, params) else { throw Failure.unavailable }
        weights = model
        return model
    }

    private func generate(system: String, turns: [PipRequest.Turn], limit: Int, choices: [String]? = nil) throws -> String {
        try Task.checkCancellation()
        let model = try loadWeights()
        guard let vocab = llama_model_get_vocab(model) else { throw Failure.unavailable }
        var config = llama_context_default_params()
        config.n_ctx = 2048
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
        try prompt.withUnsafeMutableBufferPointer { buffer in
            for start in stride(from: 0, to: buffer.count, by: Int(config.n_batch)) {
                try Task.checkCancellation()
                let count = Int32(min(Int(config.n_batch), buffer.count - start))
                guard llama_decode(context, llama_batch_get_one(buffer.baseAddress! + start, count)) == 0 else { throw Failure.context }
            }
        }
        guard let sampler = llama_sampler_chain_init(llama_sampler_chain_default_params()) else { throw Failure.context }
        defer { llama_sampler_free(sampler) }
        if let choices {
            let grammar = "root ::= " + choices.map { "\"" + $0 + "\"" }.joined(separator: " | ")
            guard let constraint = llama_sampler_init_grammar(vocab, grammar, "root") else { throw Failure.context }
            llama_sampler_chain_add(sampler, constraint)
        }
        llama_sampler_chain_add(sampler, llama_sampler_init_greedy())
        var output: [UInt8] = []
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
