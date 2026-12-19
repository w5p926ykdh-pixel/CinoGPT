import Foundation
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class ModelManager: ObservableObject {
    @Published private(set) var isLoaded = false
    @Published private(set) var isLoading = false
    @Published private(set) var modelName: String?
    @Published var errorMessage: String?

    private var engine: LlamaEngine?

    var statusText: String {
        if isLoading { return "Loading model…" }
        if isLoaded, let modelName { return "Ready · \(modelName)" }
        return "No model loaded"
    }

    func importAndLoad(from sourceURL: URL) async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        let hasAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if hasAccess { sourceURL.stopAccessingSecurityScopedResource() }
        }

        do {
            let documents = FileManager.default.urls(
                for: .documentDirectory,
                in: .userDomainMask
            )[0]
            let destination = documents.appendingPathComponent(
                sourceURL.lastPathComponent
            )

            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: sourceURL, to: destination)

            let loadedEngine = try await Task.detached(priority: .userInitiated) {
                try LlamaEngine.load(path: destination.path)
            }.value

            engine = loadedEngine
            modelName = destination.lastPathComponent
            isLoaded = true
        } catch {
            isLoaded = false
            engine = nil
            errorMessage = error.localizedDescription
        }
    }

    func generateReply(for messages: [ChatMessage]) async throws -> String {
        guard let engine else {
            throw ModelManagerError.noModel
        }

        let system = """
        You are CinoGPT, a helpful, intelligent and friendly AI.
        Answer naturally, explain things clearly, and admit when you do not know.
        """

        var prompt = "<|im_start|>system\n\(system)<|im_end|>\n"
        for message in messages.suffix(12) {
            let role = message.role == "assistant" ? "assistant" : "user"
            prompt += "<|im_start|>\(role)\n\(message.content)<|im_end|>\n"
        }
        prompt += "<|im_start|>assistant\n"

        return try await engine.generate(prompt: prompt)
    }
}

enum ModelManagerError: LocalizedError {
    case noModel

    var errorDescription: String? {
        "Import your Qwen GGUF model before sending a message."
    }
}
