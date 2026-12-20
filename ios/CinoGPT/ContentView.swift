import SwiftUI
import UniformTypeIdentifiers
import Speech
import AVFoundation
import NaturalLanguage
import PhotosUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var modelManager = ModelManager()
    @StateObject private var speechManager = SpeechManager()
    @AppStorage("cinogpt.humour") private var humour = 0.35
    @AppStorage("cinogpt.emojiLevel") private var emojiLevel = 1
    @AppStorage("cinogpt.autoHumour") private var autoHumour = false
    @State private var showingSettings = false
    @State private var messages: [ChatMessage] = [
        ChatMessage(role: "assistant", content: "Hi! I'm CinoGPT. Import your GGUF model to get started.")
    ]
    @State private var input = ""
    @State private var isSending = false
    @State private var errorText: String?
    @State private var showingModelImporter = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var selectedPhotoImage: UIImage?
    @State private var selectedPhotoData: Data?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(modelManager.isLoaded ? .green : .orange)
                        .frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(modelManager.statusText)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Text(modelManager.visionStatusText)
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button {
                        Task {
                            await modelManager.loadModelFromDocumentsIfPresent()
                        }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.footnote.weight(.medium))
                    }
                    .accessibilityLabel("Scan CinoGPT folder")
                    .disabled(modelManager.isLoading || modelManager.isLoaded || isSending)

                    Button {
                        showingModelImporter = true
                    } label: {
                        Label("Import model", systemImage: "square.and.arrow.down")
                            .font(.footnote.weight(.medium))
                    }
                    .disabled(modelManager.isLoading || isSending)
                }
                .padding(.horizontal)
                .padding(.vertical, 10)

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 14) {
                            ForEach(messages) { message in
                                MessageBubble(message: message)
                                    .id(message.id)
                            }

                            if isSending || modelManager.isLoading {
                                HStack(spacing: 8) {
                                    ProgressView()
                                    Text(modelManager.isLoading ? "Loading model…" : "CinoGPT is thinking…")
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                }
                                .padding(.horizontal)
                            }
                        }
                        .padding(.vertical, 18)
                    }
                    .onChange(of: messages.count) { _ in
                        guard let last = messages.last else { return }
                        withAnimation {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }

                if let error = errorText ?? modelManager.errorMessage {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(.horizontal)
                        .padding(.bottom, 6)
                }

                composer
            }
            .background(Color(uiColor: .systemBackground))
            .navigationTitle("CinoGPT")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                await modelManager.loadModelFromDocumentsIfPresent()
            }
            .onChange(of: selectedPhoto) { item in
                guard let item else {
                    selectedPhotoImage = nil
                    selectedPhotoData = nil
                    return
                }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let image = UIImage(data: data) {
                        selectedPhotoData = data
                        selectedPhotoImage = image
                    } else {
                        errorText = "Couldn't load that photo."
                        selectedPhoto = nil
                    }
                }
            }
            .onChange(of: scenePhase) { phase in
                if phase == .active {
                    Task {
                        await modelManager.loadModelFromDocumentsIfPresent()
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 12) {
                        Button {
                            autoHumour.toggle()
                        } label: {
                            Label("Auto-Humour", systemImage: autoHumour ? "sparkles" : "sparkle")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(autoHumour ? Color.accentColor : Color.secondary)
                        }
                        .accessibilityLabel(autoHumour ? "Turn off Auto-Humour" : "Turn on Auto-Humour")

                        Button {
                            if let latest = messages.last(where: { $0.role == "assistant" }) {
                                speechManager.speak(latest.content)
                            }
                        } label: {
                            Image(systemName: "speaker.wave.2")
                        }
                        Button {
                            showingSettings = true
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                        }
                    }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        messages = [
                            ChatMessage(role: "assistant", content: "New conversation. What would you like to discuss?")
                        ]
                        errorText = nil
                    } label: {
                        Image(systemName: "square.and.pencil")
                    }
                    .disabled(isSending)
                }
            }
            .sheet(isPresented: $showingSettings) {
                SettingsView(humour: $humour, emojiLevel: $emojiLevel)
            }
            .fileImporter(
                isPresented: $showingModelImporter,
                allowedContentTypes: [.item],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    guard url.pathExtension.lowercased() == "gguf" else {
                        errorText = "Please select a .gguf model file."
                        return
                    }
                    Task {
                        await modelManager.importAndLoad(from: url)
                    }
                case .failure(let error):
                    errorText = error.localizedDescription
                }
            }
        }
    }

    private var composer: some View {
        VStack(spacing: 8) {
            if let selectedPhotoImage {
                HStack(spacing: 10) {
                    Image(uiImage: selectedPhotoImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 58, height: 58)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Photo selected")
                            .font(.subheadline.weight(.medium))
                        Text(modelManager.isVisionReady ? "Ready for image analysis." : "Add the matching Qwen3-VL and mmproj files in Vision.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        selectedPhoto = nil
                        self.selectedPhotoImage = nil
                        self.selectedPhotoData = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityLabel("Remove selected photo")
                }
                .padding(.horizontal)
            }
            HStack(alignment: .bottom, spacing: 8) {
                PhotosPicker(selection: $selectedPhoto, matching: .images, photoLibrary: .shared()) {
                    Image(systemName: "photo")
                        .font(.system(size: 19, weight: .medium))
                        .frame(width: 40, height: 42)
                }
                .disabled(isSending || !modelManager.isVisionReady)
                .accessibilityLabel("Choose a photo")

                Button {
                    speechManager.startRecording { transcript in
                        input = transcript
                    }
                } label: {
                Image(systemName: speechManager.isRecording ? "waveform" : "mic")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(speechManager.isRecording ? .red : .primary)
                    .frame(width: 40, height: 42)
            }
            .disabled(isSending || !modelManager.isLoaded)
            TextField("Message CinoGPT…", text: $input, axis: .vertical)
                .lineLimit(1...5)
                .padding(12)
                .background(Color(uiColor: .secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 20))

            Button(action: send) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(Color.accentColor)
                    .clipShape(Circle())
            }
            .disabled((input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && selectedPhotoData == nil) || isSending || !modelManager.isLoaded)
            }
            .padding(.horizontal)
        }
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let imageData = selectedPhotoData
        guard (!text.isEmpty || imageData != nil), !isSending else { return }

        guard modelManager.isLoaded else {
            errorText = "Import your Qwen GGUF model first."
            return
        }
        if imageData != nil && !modelManager.isVisionReady {
            errorText = "Vision is not ready. Add the Qwen3-VL model and matching mmproj to the Vision folder."
            return
        }

        input = ""
        errorText = nil
        messages.append(ChatMessage(
            role: "user",
            content: text.isEmpty ? "Please describe this image." : text
        ))
        selectedPhoto = nil
        selectedPhotoImage = nil
        selectedPhotoData = nil
        isSending = true

        Task {
            defer { isSending = false }
            do {
                let reply = try await modelManager.generateReply(
                    for: messages,
                    imageData: imageData,
                    humour: humour,
                    emojiLevel: emojiLevel,
                    autoHumour: autoHumour
                )
                messages.append(ChatMessage(role: "assistant", content: reply))
            } catch {
                errorText = error.localizedDescription
            }
        }
    }
}

private struct MessageBubble: View {
    let message: ChatMessage

    private var isUser: Bool { message.role == "user" }

    var body: some View {
        HStack {
            if isUser { Spacer(minLength: 45) }

            Text((try? AttributedString(markdown: message.content)) ?? AttributedString(message.content))
                .textSelection(.enabled)
                .padding(.horizontal, 15)
                .padding(.vertical, 11)
                .foregroundStyle(isUser ? .white : .primary)
                .background(
                    isUser ? Color.accentColor : Color(uiColor: .secondarySystemBackground)
                )
                .clipShape(RoundedRectangle(cornerRadius: 19))

            if !isUser { Spacer(minLength: 35) }
        }
        .padding(.horizontal)
        .frame(maxWidth: .infinity)
    }
}


private struct SettingsView: View {
    @Binding var humour: Double
    @Binding var emojiLevel: Int
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Personality") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Humour")
                            Spacer()
                            Text(humour < 0.25 ? "Serious" : humour < 0.65 ? "Balanced" : "Playful")
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $humour, in: 0...1)
                        HStack {
                            Text("Serious")
                            Spacer()
                            Text("Playful")
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
                Section("Emojis") {
                    Picker("Emoji frequency", selection: $emojiLevel) {
                        Text("None").tag(0)
                        Text("Occasional").tag(1)
                        Text("Frequent").tag(2)
                        Text("A lot").tag(3)
                    }
                }
                Section {
                    Text("These preferences are added to CinoGPT's system prompt. The model may not follow them perfectly every time.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

@MainActor
private final class SpeechManager: ObservableObject {
    @Published private(set) var isRecording = false
    private let audioEngine = AVAudioEngine()
    private let synthesizer = AVSpeechSynthesizer()
    private var recognitionTask: SFSpeechRecognitionTask?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private let recognizer = SFSpeechRecognizer()

    func speak(_ text: String) {
        synthesizer.stopSpeaking(at: .immediate)

        // Detect the language of the actual reply instead of always using
        // the iPad's default voice (which may be a different language).
        let languageDetector = NLLanguageRecognizer()
        languageDetector.processString(text)
        let detectedLanguage = languageDetector.dominantLanguage?.rawValue

        let matchingVoice = detectedLanguage.flatMap { code in
            AVSpeechSynthesisVoice(language: code)
                ?? AVSpeechSynthesisVoice.speechVoices().first {
                    $0.language == code || $0.language.hasPrefix(code + "-")
                }
        }

        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = matchingVoice ?? AVSpeechSynthesisVoice(language: Locale.preferredLanguages.first)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate

        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            // Speech can still be attempted with the current audio session.
        }

        synthesizer.speak(utterance)
    }

    func startRecording(onTranscript: @escaping (String) -> Void) {
        guard !isRecording else {
            stopRecording()
            return
        }
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            guard status == .authorized else { return }
            AVAudioSession.sharedInstance().requestRecordPermission { granted in
                guard granted else { return }
                Task { @MainActor in
                    self?.beginRecognition(onTranscript: onTranscript)
                }
            }
        }
    }

    private func beginRecognition(onTranscript: @escaping (String) -> Void) {
        guard let recognizer, recognizer.isAvailable else { return }
        do {
            try AVAudioSession.sharedInstance().setCategory(.record, mode: .measurement, options: .duckOthers)
            try AVAudioSession.sharedInstance().setActive(true)
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            recognitionRequest = request
            let inputNode = audioEngine.inputNode
            let format = inputNode.outputFormat(forBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                request.append(buffer)
            }
            audioEngine.prepare()
            try audioEngine.start()
            isRecording = true
            recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
                if let result {
                    DispatchQueue.main.async {
                        onTranscript(result.bestTranscription.formattedString)
                    }
                }
                if error != nil || result?.isFinal == true {
                    Task { @MainActor in self?.stopRecording() }
                }
            }
        } catch {
            stopRecording()
        }
    }

    private func stopRecording() {
        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionRequest = nil
        recognitionTask = nil
        isRecording = false
        try? AVAudioSession.sharedInstance().setActive(false)
    }
}
