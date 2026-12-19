import Foundation
import llama

enum LlamaEngineError: LocalizedError {
    case modelLoadFailed
    case contextCreationFailed
    case tokenizationFailed
    case promptTooLong
    case evaluationFailed

    var errorDescription: String? {
        switch self {
        case .modelLoadFailed: return "The GGUF model could not be loaded."
        case .contextCreationFailed: return "Could not create the llama.cpp context."
        case .tokenizationFailed: return "Could not tokenize the prompt."
        case .promptTooLong: return "This conversation is too long. Start a new chat."
        case .evaluationFailed: return "llama.cpp failed while generating a response."
        }
    }
}

@discardableResult
private func addToken(
    to batch: OpaquePointer,
    token: llama_token,
    position: llama_pos,
    sequence: llama_seq_id,
    outputLogits: Bool
) -> Int32 {
    let index = llama_batch_ext_add_token(batch, sequence, token)
    guard index >= 0 else { return index }

    var position = position
    llama_batch_ext_set_pos(batch, index, &position)
    llama_batch_ext_set_output_logits(batch, index, outputLogits)
    return index
}

/// A single on-device llama.cpp model and inference context.
actor LlamaEngine {
    private let model: OpaquePointer
    private let context: OpaquePointer
    private let vocab: OpaquePointer
    private let batch: OpaquePointer
    private var sampler: UnsafeMutablePointer<llama_sampler>

    private let contextSize: Int32 = 2048
    private let maximumNewTokens: Int32 = 384

    private init(model: OpaquePointer, context: OpaquePointer) {
        self.model = model
        self.context = context
        self.vocab = llama_model_get_vocab(model)
        self.batch = llama_batch_ext_init(context)

        let parameters = llama_sampler_chain_default_params()
        self.sampler = llama_sampler_chain_init(parameters)
        llama_sampler_chain_add(sampler, llama_sampler_init_temp(0.7))
        llama_sampler_chain_add(sampler, llama_sampler_init_dist(1234))
    }

    deinit {
        llama_sampler_free(sampler)
        llama_batch_ext_free(batch)
        llama_model_free(model)
        llama_free(context)
        llama_backend_free()
    }

    static func load(path: String) throws -> LlamaEngine {
        llama_backend_init()

        var modelParameters = llama_model_default_params()
        modelParameters.n_gpu_layers = 99

        guard let model = llama_model_load_from_file(path, modelParameters) else {
            llama_backend_free()
            throw LlamaEngineError.modelLoadFailed
        }

        let threads = Int32(max(1, min(6, ProcessInfo.processInfo.processorCount - 2)))
        var contextParameters = llama_context_default_params()
        contextParameters.n_ctx = 2048
        contextParameters.n_threads = threads
        contextParameters.n_threads_batch = threads

        guard let context = llama_init_from_model(model, contextParameters) else {
            llama_model_free(model)
            llama_backend_free()
            throw LlamaEngineError.contextCreationFailed
        }

        return LlamaEngine(model: model, context: context)
    }

    func generate(prompt: String) throws -> String {
        llama_memory_clear(llama_get_memory(context), true)
        resetSampler()

        let tokens = try tokenize(prompt)
        let availableContext = Int(llama_n_ctx(context))
        guard tokens.count + Int(maximumNewTokens) < availableContext else {
            throw LlamaEngineError.promptTooLong
        }

        llama_batch_ext_clear(batch)

        for index in tokens.indices {
            let result = addToken(
                to: batch,
                token: tokens[index],
                position: Int32(index),
                sequence: 0,
                outputLogits: index == tokens.count - 1
            )
            guard result >= 0 else {
                throw LlamaEngineError.evaluationFailed
            }
        }

        guard llama_process(context, LLAMA_PROCESS_TYPE_DECODE, batch) == 0 else {
            throw LlamaEngineError.evaluationFailed
        }

        var position = Int32(tokens.count)
        var output: [UInt8] = []

        for _ in 0..<maximumNewTokens {
            let token = llama_sampler_sample(sampler, context, -1)
            if llama_vocab_is_eog(vocab, token) {
                break
            }

            output.append(contentsOf: tokenToBytes(token))

            llama_batch_ext_clear(batch)
            let result = addToken(
                to: batch,
                token: token,
                position: position,
                sequence: 0,
                outputLogits: true
            )
            guard result >= 0,
                  llama_process(context, LLAMA_PROCESS_TYPE_DECODE, batch) == 0 else {
                throw LlamaEngineError.evaluationFailed
            }

            position += 1
        }

        return String(decoding: output, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func resetSampler() {
        llama_sampler_free(sampler)
        let parameters = llama_sampler_chain_default_params()
        sampler = llama_sampler_chain_init(parameters)
        llama_sampler_chain_add(sampler, llama_sampler_init_temp(0.7))
        llama_sampler_chain_add(sampler, llama_sampler_init_dist(1234))
    }

    private func tokenize(_ text: String) throws -> [llama_token] {
        let capacity = text.utf8.count + 2
        let pointer = UnsafeMutablePointer<llama_token>.allocate(capacity: capacity)
        defer { pointer.deallocate() }

        let count = llama_tokenize(
            vocab,
            text,
            Int32(text.utf8.count),
            pointer,
            Int32(capacity),
            true,
            false
        )

        guard count > 0 else {
            throw LlamaEngineError.tokenizationFailed
        }

        return Array(UnsafeBufferPointer(start: pointer, count: Int(count)))
    }

    private func tokenToBytes(_ token: llama_token) -> [UInt8] {
        let capacity = 32
        let pointer = UnsafeMutablePointer<CChar>.allocate(capacity: capacity)
        pointer.initialize(repeating: 0, count: capacity)
        defer { pointer.deallocate() }

        let count = llama_token_to_piece(vocab, token, pointer, Int32(capacity), 0, false)

        if count >= 0 {
            return UnsafeBufferPointer(start: pointer, count: Int(count))
                .map { UInt8(bitPattern: $0) }
        }

        let required = Int(-count)
        let larger = UnsafeMutablePointer<CChar>.allocate(capacity: required)
        larger.initialize(repeating: 0, count: required)
        defer { larger.deallocate() }

        let largerCount = llama_token_to_piece(
            vocab, token, larger, Int32(required), 0, false
        )
        guard largerCount > 0 else { return [] }

        return UnsafeBufferPointer(start: larger, count: Int(largerCount))
            .map { UInt8(bitPattern: $0) }
    }
}
