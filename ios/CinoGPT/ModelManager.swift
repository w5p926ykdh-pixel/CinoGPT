import Foundation
import SwiftUI
import UniformTypeIdentifiers
import NaturalLanguage

@MainActor
final class ModelManager: ObservableObject {
    @Published private(set) var isLoaded = false
    @Published private(set) var isLoading = false
    @Published private(set) var modelName: String?
    @Published var errorMessage: String?
    @Published private(set) var visionStatusText = "Preparing Vision folder…"
    @Published private(set) var isVisionReady = false

    private var engine: LlamaEngine?
    private var textModelURL: URL?
    private var visionEngine: LlamaEngine?
    private var isVisionLoading = false

    var statusText: String {
        if isLoading { return "Loading model…" }
        if isLoaded, let modelName { return "Ready · \(modelName)" }
        return "No model loaded · Add a .gguf file in Files"
    }

    private var documentsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    /// User-facing folder: Files > On My iPad > CinoGPT > Vision
    private var visionDirectory: URL {
        documentsDirectory.appendingPathComponent("Vision", isDirectory: true)
    }

    private func prepareVisionFolderAndInspectFiles() throws {
        try FileManager.default.createDirectory(
            at: visionDirectory,
            withIntermediateDirectories: true
        )

        let files = try FileManager.default.contentsOfDirectory(
            at: visionDirectory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        )
        let ggufFiles = files.filter { $0.pathExtension.lowercased() == "gguf" }
        let projector = ggufFiles.first {
            $0.lastPathComponent.lowercased().contains("mmproj")
        }
        let visionModel = ggufFiles.first {
            !$0.lastPathComponent.lowercased().contains("mmproj")
        }

        switch (visionModel, projector) {
        case (.some, .some):
            visionStatusText = visionEngine == nil
                ? "Both vision files found · loading vision runtime…"
                : "Vision ready · Qwen3-VL loaded"
        case (.none, .some):
            visionStatusText = "Projector found · add the matching Qwen3-VL model GGUF"
        case (.some, .none):
            visionStatusText = "Vision model found · add its matching mmproj GGUF"
        case (.none, .none):
            visionStatusText = "Vision folder ready · add both vision GGUF files"
        }
    }

    func loadModelFromDocumentsIfPresent() async {
        guard !isLoading else { return }

        do {
            try FileManager.default.createDirectory(
                at: documentsDirectory,
                withIntermediateDirectories: true
            )
            try prepareVisionFolderAndInspectFiles()

            guard !isLoaded else { return }
            let files = try FileManager.default.contentsOfDirectory(
                at: documentsDirectory,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            )
            guard let modelURL = files
                .filter({ $0.pathExtension.lowercased() == "gguf" })
                .sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
                .first else { return }

            await loadModel(at: modelURL)
        } catch {
            errorMessage = "Couldn't check the CinoGPT folder: \(error.localizedDescription)"
        }
    }

    private func loadVisionModelIfPresent() async {
        guard visionEngine == nil, !isVisionLoading else { return }
        isVisionLoading = true
        defer { isVisionLoading = false }

        do {
            let files = try FileManager.default.contentsOfDirectory(
                at: visionDirectory,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            )
            let ggufFiles = files.filter { $0.pathExtension.lowercased() == "gguf" }
            guard let projector = ggufFiles.first(where: {
                $0.lastPathComponent.lowercased().contains("mmproj")
            }), let visionModel = ggufFiles.first(where: {
                !$0.lastPathComponent.lowercased().contains("mmproj")
            }) else {
                isVisionReady = false
                return
            }

            let loadedVisionEngine = try await Task.detached(priority: .userInitiated) {
                try LlamaEngine.load(path: visionModel.path, mmprojPath: projector.path)
            }.value

            visionEngine = loadedVisionEngine
            isVisionReady = true
            visionStatusText = "Vision ready · \(visionModel.lastPathComponent)"
        } catch {
            isVisionReady = false
            visionStatusText = "Vision runtime failed · \(error.localizedDescription)"
        }
    }

    func importAndLoad(from sourceURL: URL) async {
        guard !isLoading else { return }
        errorMessage = nil

        let hasAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if hasAccess { sourceURL.stopAccessingSecurityScopedResource() }
        }

        do {
            let destination = documentsDirectory.appendingPathComponent(sourceURL.lastPathComponent)
            if sourceURL.standardizedFileURL != destination.standardizedFileURL {
                if FileManager.default.fileExists(atPath: destination.path) {
                    try FileManager.default.removeItem(at: destination)
                }
                try FileManager.default.copyItem(at: sourceURL, to: destination)
            }
            await loadModel(at: destination)
        } catch {
            errorMessage = "Couldn't copy the model: \(error.localizedDescription)"
        }
    }

    private func loadModel(at url: URL) async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let loadedEngine = try await Task.detached(priority: .userInitiated) {
                try LlamaEngine.load(path: url.path)
            }.value

            engine = loadedEngine
            textModelURL = url
            modelName = url.lastPathComponent
            isLoaded = true
        } catch {
            isLoaded = false
            engine = nil
            errorMessage = "Couldn't load \(url.lastPathComponent): \(error.localizedDescription)"
        }
    }

    func generateReply(
        for messages: [ChatMessage],
        imageData: Data? = nil,
        humour: Double = 0.35,
        emojiLevel: Int = 1,
        autoHumour: Bool = false,
        responseLanguage: String? = nil
    ) async throws -> String {
        let selectedEngine: LlamaEngine
        if imageData != nil {
            // Keep only one large model resident at a time on memory-constrained iPads.
            engine = nil
            isLoaded = false
            modelName = nil
            await loadVisionModelIfPresent()
            guard let visionEngine else { throw LlamaEngineError.visionNotAvailable }
            selectedEngine = visionEngine
        } else {
            // Release the vision model before restoring the text model.
            if visionEngine != nil {
                visionEngine = nil
                isVisionReady = false
                visionStatusText = "Vision files found · loads when an image is sent"
            }
            if engine == nil, let textModelURL {
                await loadModel(at: textModelURL)
            }
            guard let engine else { throw ModelManagerError.noModel }
            selectedEngine = engine
        }

        let system = """
        You are CinoGPT, a helpful, intelligent, natural conversational AI.
        Write like a concise, thoughtful assistant: direct, clear, warm, and occasionally witty when appropriate.
        Keep simple replies extremely short. A greeting gets a greeting, not an essay.
        Usually answer in 1–3 sentences. Give more detail only when the user asks for it or the subject genuinely needs it.
        Never reveal, print, summarize, or discuss private chain-of-thought or internal reasoning. Do not output <think> tags or anything between them.
        Do not narrate what you are about to do. Do not say "The user said..." or explain how you decided on an answer.
        Do not add unnecessary introductions, repeated conclusions, filler, or generic offers to help.
        Use natural paragraph breaks: put a blank line between distinct paragraphs. Use short bullet lists only when they make the answer easier to scan.
        For yes/no questions, answer yes or no first, followed by one brief reason.
        Be accurate. If you do not know, say so plainly.
        Humour level: \(autoHumour ? 78 : Int(humour * 100))/100. At low levels, stay straightforward; at high levels, be playful and witty without being distracting.
        Emoji frequency: \(autoHumour ? 2 : emojiLevel). 0 = none, 1 = occasional, 2 = frequent, 3 = very frequent. Follow this preference naturally.
        \(autoHumour ? "Auto-Humour is ON. Use a lively, conversational writing style: concise but expressive, clever dry humour and light sarcasm when appropriate, natural reactions, occasional playful phrasing, and a few well-placed emojis. Be warm and genuinely helpful underneath the jokes. Never force humour into serious, sensitive, or safety-related topics. Do not claim to be ChatGPT or copy exact responses; use this as a general style guide." : "")
        """

        let recentMessages = Array(messages.suffix(12))
        let latestUserText = recentMessages.last(where: { $0.role != "assistant" })?.content ?? ""
        let detectedLanguage: String? = {
            let recognizer = NLLanguageRecognizer()
            recognizer.processString(latestUserText)
            return recognizer.dominantLanguage?.rawValue
        }()
        let languageCode = responseLanguage ?? detectedLanguage
        let languageName: String? = {
            guard let code = languageCode?.lowercased() else { return nil }
            if code.hasPrefix("tr") { return "Turkish" }
            if code.hasPrefix("fr") { return "French" }
            if code.hasPrefix("de") { return "German" }
            if code.hasPrefix("en") { return "English" }
            return Locale.current.localizedString(forLanguageCode: code) ?? code
        }()
        let languageInstruction = languageName.map { name in
            "LANGUAGE REQUIREMENT: Reply entirely in \(name). Do not begin in English, do not translate the user's message, and do not switch languages unless the user explicitly asks you to. This instruction overrides your default language."
        } ?? "LANGUAGE REQUIREMENT: Reply in the same language as the user's latest message. Never default to English when the user writes in another language."
        let completeSystem = system + "\\n" + languageInstruction + "\\n/no_think"
        var prompt = "<|im_start|>system\\n\\(completeSystem)<|im_end|>\\n"
        for (index, message) in recentMessages.enumerated() {
            let role = message.role == "assistant" ? "assistant" : "user"
            let marker = (index == recentMessages.count - 1 && imageData != nil) ? "\n<__media__>" : ""
            prompt += "<|im_start|>\(role)\n\(message.content)\(marker)<|im_end|>\n"
        }
        prompt += "<|im_start|>assistant\n"

        let rawReply = try await selectedEngine.generate(prompt: prompt, imageData: imageData)
        return Self.cleanModelReply(rawReply)
    }

    /// Defensive cleanup for reasoning tags that some Qwen builds may emit despite no-think mode.
    private static func cleanModelReply(_ text: String) -> String {
        var cleaned = text
        let patterns = [
            "(?is)<think>.*?</think>",
            "(?is)<think>.*$",
            "(?is)</think>"
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(cleaned.startIndex..., in: cleaned)
            cleaned = regex.stringByReplacingMatches(in: cleaned, range: range, withTemplate: "")
        }
        cleaned = cleaned.replacingOccurrences(of: "<|im_start|>assistant", with: "")
        cleaned = cleaned.replacingOccurrences(of: "<|im_end|>", with: "")
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum ModelManagerError: LocalizedError {
    case noModel

    var errorDescription: String? {
        "Put a .gguf model in Files > On My iPad > CinoGPT, then reopen the app."
    }
}
