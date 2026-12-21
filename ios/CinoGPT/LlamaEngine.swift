import Foundation
import UIKit
import llama

enum LlamaEngineError: LocalizedError {
    case modelLoadFailed
    case contextCreationFailed
    case visionLoadFailed
    case visionNotAvailable
    case imageDecodeFailed
    case tokenizationFailed
    case promptTooLong
    case evaluationFailed(stage: String, code: Int32)

    var errorDescription: String? {
        switch self {
        case .modelLoadFailed: return "The GGUF model could not be loaded."
        case .contextCreationFailed: return "Could not create the llama.cpp context."
        case .visionLoadFailed: return "The mmproj vision projector could not be loaded."
        case .visionNotAvailable: return "Vision is not ready. Check that the matching Qwen3-VL model and mmproj are in Files > CinoGPT > Vision."
        case .imageDecodeFailed: return "The selected photo could not be decoded."
        case .tokenizationFailed: return "Could not tokenize the prompt."
        case .promptTooLong: return "This conversation is too long. Start a new chat."
        case .evaluationFailed(let stage, let code):
            return "llama.cpp failed during \(stage) (error code: \(code)). Try a shorter conversation or close other apps, then retry."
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
    private let visionContext: OpaquePointer?
    private var sampler: UnsafeMutablePointer<llama_sampler>

    private let contextSize: Int32 = 2048
    private let maximumNewTokens: Int32 = 384

    private init(model: OpaquePointer, context: OpaquePointer, visionContext: OpaquePointer?) {
        self.model = model
        self.context = context
        self.visionContext = visionContext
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
        if let visionContext { mtmd_free(visionContext) }
        llama_model_free(model)
        llama_free(context)
        llama_backend_free()
    }

    static func load(path: String, mmprojPath: String? = nil) throws -> LlamaEngine {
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
        contextParameters.n_batch = 512
        contextParameters.n_ubatch = 256
        contextParameters.n_threads = threads
        contextParameters.n_threads_batch = threads

        guard let context = llama_init_from_model(model, contextParameters) else {
            llama_model_free(model)
            llama_backend_free()
            throw LlamaEngineError.contextCreationFailed
        }

        var visionContext: OpaquePointer?
        if let mmprojPath {
            var visionParameters = mtmd_context_params_default()
            visionParameters.use_gpu = true
            visionParameters.n_threads = threads
            visionContext = mtmd_init_from_file(mmprojPath, model, visionParameters)
            guard visionContext != nil else {
                llama_free(context)
                llama_model_free(model)
                llama_backend_free()
                throw LlamaEngineError.visionLoadFailed
            }
        }

        return LlamaEngine(model: model, context: context, visionContext: visionContext)
    }

    func generate(prompt: String, imageData: Data? = nil) throws -> String {
        llama_memory_clear(llama_get_memory(context), true)
        resetSampler()

        var position: Int32
        if let imageData {
            position = try evaluateVisionPrompt(prompt, imageData: imageData)
        } else {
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
                guard result >= 0 else { throw LlamaEngineError.evaluationFailed(stage: "prompt batch setup", code: result) }
            }

            let promptDecodeResult = llama_process(context, LLAMA_PROCESS_TYPE_DECODE, batch)
            guard promptDecodeResult == 0 else {
                throw LlamaEngineError.evaluationFailed(stage: "initial prompt evaluation", code: promptDecodeResult)
            }
            position = Int32(tokens.count)
        }

        var output: [UInt8] = []
        for _ in 0..<maximumNewTokens {
            let token = llama_sampler_sample(sampler, context, -1)
            if llama_vocab_is_eog(vocab, token) { break }

            output.append(contentsOf: tokenToBytes(token))
            llama_batch_ext_clear(batch)
            let result = addToken(
                to: batch,
                token: token,
                position: position,
                sequence: 0,
                outputLogits: true
            )
            guard result >= 0 else {
                throw LlamaEngineError.evaluationFailed(stage: "generated-token batch setup", code: result)
            }
            let tokenDecodeResult = llama_process(context, LLAMA_PROCESS_TYPE_DECODE, batch)
            guard tokenDecodeResult == 0 else {
                throw LlamaEngineError.evaluationFailed(stage: "token generation", code: tokenDecodeResult)
            }
            position += 1
        }

        return String(decoding: output, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func evaluateVisionPrompt(_ prompt: String, imageData: Data) throws -> Int32 {
        guard let visionContext else { throw LlamaEngineError.visionNotAvailable }
        guard let image = UIImage(data: imageData), let cgImage = image.cgImage else {
            throw LlamaEngineError.imageDecodeFailed
        }

        let width = cgImage.width
        let height = cgImage.height
        guard width > 0, height > 0 else { throw LlamaEngineError.imageDecodeFailed }

        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        let rendered = rgba.withUnsafeMutableBytes { buffer -> Bool in
            guard let base = buffer.baseAddress,
                  let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
                  let bitmap = CGContext(
                    data: base,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width * 4,
                    space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return false }
            bitmap.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard rendered else { throw LlamaEngineError.imageDecodeFailed }

        var rgb = [UInt8](repeating: 0, count: width * height * 3)
        for pixel in 0..<(width * height) {
            rgb[pixel * 3] = rgba[pixel * 4]
            rgb[pixel * 3 + 1] = rgba[pixel * 4 + 1]
            rgb[pixel * 3 + 2] = rgba[pixel * 4 + 2]
        }

        let bitmap: OpaquePointer? = rgb.withUnsafeBufferPointer { pixels in
            mtmd_bitmap_init(UInt32(width), UInt32(height), pixels.baseAddress)
        }
        guard let bitmap else { throw LlamaEngineError.imageDecodeFailed }
        defer { mtmd_bitmap_free(bitmap) }

        guard let chunks = mtmd_input_chunks_init() else {
            throw LlamaEngineError.evaluationFailed(stage: "vision chunk allocation", code: -1)
        }
        defer { mtmd_input_chunks_free(chunks) }

        var result: Int32 = -1
        let markerPrompt = prompt
        markerPrompt.withCString { promptPointer in
            var inputText = mtmd_input_text(
                text: promptPointer,
                text_len: markerPrompt.utf8.count,
                add_special: true,
                parse_special: true
            )
            var bitmapPointer: OpaquePointer? = bitmap
            result = mtmd_tokenize(visionContext, chunks, &inputText, &bitmapPointer, 1)
        }
        guard result == 0 else { throw LlamaEngineError.tokenizationFailed }

        var newPosition: llama_pos = 0
        let evaluation = mtmd_helper_eval_chunks(
            visionContext,
            context,
            chunks,
            0,
            0,
            Int32(llama_n_batch(context)),
            true,
            &newPosition
        )
        guard evaluation == 0 else {
            throw LlamaEngineError.evaluationFailed(stage: "vision prompt evaluation", code: evaluation)
        }

        let availableContext = Int(llama_n_ctx(context))
        guard Int(newPosition) + Int(maximumNewTokens) < availableContext else {
            throw LlamaEngineError.promptTooLong
        }
        return Int32(newPosition)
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
            true
        )

        guard count > 0 else { throw LlamaEngineError.tokenizationFailed }
        return Array(UnsafeBufferPointer(start: pointer, count: Int(count)))
    }

    private func tokenToBytes(_ token: llama_token) -> [UInt8] {
        let capacity = 32
        let pointer = UnsafeMutablePointer<CChar>.allocate(capacity: capacity)
        pointer.initialize(repeating: 0, count: capacity)
        defer { pointer.deallocate() }

        let count = llama_token_to_piece(vocab, token, pointer, Int32(capacity), 0, false)
        if count >= 0 {
            return UnsafeBufferPointer(start: pointer, count: Int(count)).map { UInt8(bitPattern: $0) }
        }

        let required = Int(-count)
        let larger = UnsafeMutablePointer<CChar>.allocate(capacity: required)
        larger.initialize(repeating: 0, count: required)
        defer { larger.deallocate() }
        let largerCount = llama_token_to_piece(vocab, token, larger, Int32(required), 0, false)
        guard largerCount > 0 else { return [] }
        return UnsafeBufferPointer(start: larger, count: Int(largerCount)).map { UInt8(bitPattern: $0) }
    }
}
