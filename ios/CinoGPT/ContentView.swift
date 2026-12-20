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
    @AppStorage("cinogpt.voiceLanguage") private var voiceLanguage = "en-US"
    @State private var showingVoiceMode = false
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

                        Button { showingVoiceMode = true } label: {
                            Image(systemName: "waveform")
                        }
                        .accessibilityLabel("Open Voice Mode")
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
            .sheet(isPresented: $showingVoiceMode) {
                VoiceModeView(modelManager: modelManager, speechManager: speechManager, messages: $messages, humour: humour, emojiLevel: emojiLevel, autoHumour: autoHumour, language: $voiceLanguage)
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
                    speechManager.startRecording(language: voiceLanguage) { transcript, _ in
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
                .font(.system(size: 16))
                .lineSpacing(7)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .foregroundStyle(isUser ? .white : .primary)
                .background(
                    isUser ? Color.accentColor : Color(uiColor: .secondarySystemBackground)
                )
                .clipShape(RoundedRectangle(cornerRadius: 19))

            if !isUser { Spacer(minLength: 35) }
        }
        .padding(.horizontal)
        .frame(maxWidth: 760, alignment: isUser ? .trailing : .leading)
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

private struct VoiceLanguage: Identifiable {
    let id: String
    let name: String
    let flag: String
    static let all = [
        VoiceLanguage(id: "tr-TR", name: "Türkçe", flag: "🇹🇷"),
        VoiceLanguage(id: "fr-FR", name: "Français", flag: "🇫🇷"),
        VoiceLanguage(id: "en-US", name: "English", flag: "🇬🇧"),
        VoiceLanguage(id: "de-DE", name: "Deutsch", flag: "🇩🇪")
    ]
}

private struct VoiceModeView: View {
    @ObservedObject var modelManager: ModelManager
    @ObservedObject var speechManager: SpeechManager
    @Binding var messages: [ChatMessage]
    let humour: Double
    let emojiLevel: Int
    let autoHumour: Bool
    @Binding var language: String
    @Environment(\.dismiss) private var dismiss
    @State private var transcript = ""
    @State private var status = "Choose a language and start speaking."
    @State private var handsFree = true
    @State private var speakReplies = true
    @State private var isThinking = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                Picker("Language", selection: $language) {
                    ForEach(VoiceLanguage.all) { item in
                        Text("\(item.flag) \(item.name)").tag(item.id)
                    }
                }
                .pickerStyle(.segmented).padding(.horizontal)
                Spacer()
                Image(systemName: speechManager.isRecording ? "waveform.circle.fill" : "waveform.circle")
                    .font(.system(size: 82))
                    .foregroundStyle(speechManager.isRecording ? .red : Color.accentColor)
                Text(speechManager.isRecording ? "Listening…" : isThinking ? "CinoGPT is thinking…" : "Voice Mode")
                    .font(.title2.weight(.semibold))
                Text(status).font(.footnote).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).padding(.horizontal)
                ScrollView {
                    Text(transcript.isEmpty ? "Your words will appear here…" : transcript)
                        .frame(maxWidth: .infinity, alignment: .leading).padding()
                        .background(Color(uiColor: .secondarySystemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                }.frame(maxHeight: 140).padding(.horizontal)
                Toggle("Hands-free conversation", isOn: $handsFree).padding(.horizontal)
                Toggle("Speak CinoGPT's replies", isOn: $speakReplies).padding(.horizontal)
                HStack(spacing: 12) {
                    Button {
                        if speechManager.isRecording {
                            speechManager.stopRecording()
                            status = "Recording stopped. Review your words, then send."
                        } else {
                            transcript = ""
                            status = "Listening on this iPad. No cloud transcription."
                            speechManager.startRecording(language: language) { text, isFinal in
                                transcript = text
                                if isFinal && handsFree && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    sendTranscript(text)
                                }
                            } onError: { status = $0 }
                        }
                    } label: {
                        Label(speechManager.isRecording ? "Stop" : "Speak", systemImage: speechManager.isRecording ? "stop.fill" : "mic.fill")
                            .frame(maxWidth: .infinity).padding()
                            .background(speechManager.isRecording ? Color.red : Color.accentColor)
                            .foregroundStyle(.white).clipShape(RoundedRectangle(cornerRadius: 15))
                    }.disabled(isThinking || !modelManager.isLoaded)
                    Button { sendTranscript(transcript) } label: {
                        Label("Send", systemImage: "arrow.up")
                            .frame(maxWidth: .infinity).padding()
                            .background(Color(uiColor: .secondarySystemBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 15))
                    }.disabled(transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isThinking || !modelManager.isLoaded)
                }.padding(.horizontal)
                Spacer(minLength: 4)
            }.padding(.top, 18)
            .navigationTitle("Voice Mode").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { speechManager.stopRecording(); dismiss() }
                }
            }
        }.onDisappear { speechManager.stopRecording() }
    }

    private func sendTranscript(_ text: String) {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, !isThinking else { return }
        speechManager.stopRecording()
        transcript = ""
        messages.append(ChatMessage(role: "user", content: cleaned))
        isThinking = true
        status = "Thinking locally…"
        Task {
            defer { isThinking = false }
            do {
                let reply = try await modelManager.generateReply(for: messages, humour: humour, emojiLevel: emojiLevel, autoHumour: autoHumour, responseLanguage: language)
                messages.append(ChatMessage(role: "assistant", content: reply))
                status = "Ready. Speak whenever you are."
                if speakReplies { speechManager.speak(reply, language: language) }
            } catch { status = error.localizedDescription }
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

    func speak(_ text: String, language: String? = nil) {
        synthesizer.stopSpeaking(at: .immediate)

        let detector = NLLanguageRecognizer()
        detector.processString(text)
        let preferred = language ?? detector.dominantLanguage?.rawValue ?? Locale.preferredLanguages.first ?? "en-US"
        let languageCode = String(preferred.prefix(2)).lowercased()

        // Prefer Apple's higher-quality downloaded voices for the requested language.
        let matchingVoices = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.lowercased().hasPrefix(languageCode) }
            .sorted { lhs, rhs in
                func qualityRank(_ quality: AVSpeechSynthesisVoiceQuality) -> Int {
                    switch quality {
                    case .premium: return 3
                    case .enhanced: return 2
                    default: return 1
                    }
                }
                return qualityRank(lhs.quality) > qualityRank(rhs.quality)
            }

        let voice = AVSpeechSynthesisVoice(language: preferred)
            .flatMap { exactVoice in
                exactVoice.quality == .default
                    ? (matchingVoices.first(where: { $0.quality != .default }) ?? exactVoice)
                    : exactVoice
            }
            ?? matchingVoices.first
            ?? AVSpeechSynthesisVoice(language: preferred)

        // Speak readable text rather than announcing Markdown punctuation.
        let readableText = (try? AttributedString(markdown: text))
            .map { String($0.characters) } ?? text
        let utterance = AVSpeechUtterance(string: readableText)
        utterance.voice = voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.94
        utterance.pitchMultiplier = 1.02
        utterance.volume = 1.0
        utterance.preUtteranceDelay = 0.08
        utterance.postUtteranceDelay = 0.12

        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try AVAudioSession.sharedInstance().setActive(true)
        } catch { }
        synthesizer.speak(utterance)
    }

    func startRecording(language: String, onTranscript: @escaping (String, Bool) -> Void, onError: @escaping (String) -> Void = { _ in }) {
        guard !isRecording else { stopRecording(); return }
        SFSpeechRecognizer.requestAuthorization { [weak self] authorization in
            guard authorization == .authorized else {
                DispatchQueue.main.async { onError("Allow Speech Recognition in Settings to use Voice Mode.") }
                return
            }
            AVAudioSession.sharedInstance().requestRecordPermission { granted in
                guard granted else {
                    DispatchQueue.main.async { onError("Allow microphone access in Settings to use Voice Mode.") }
                    return
                }
                Task { @MainActor in
                    self?.beginRecognition(language: language, onTranscript: onTranscript, onError: onError)
                }
            }
        }
    }

    private func beginRecognition(language: String, onTranscript: @escaping (String, Bool) -> Void, onError: @escaping (String) -> Void) {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: language)), recognizer.isAvailable else {
            onError("Speech recognition for this language is unavailable on this iPad.")
            return
        }
        guard recognizer.supportsOnDeviceRecognition else {
            onError("Offline recognition is unavailable for this language. Download its Dictation language in iPad Settings, then try again.")
            return
        }
        do {
            try AVAudioSession.sharedInstance().setCategory(.record, mode: .measurement, options: [.duckOthers])
            try AVAudioSession.sharedInstance().setActive(true)
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.requiresOnDeviceRecognition = true
            recognitionRequest = request
            recognitionTask?.cancel()
            let node = audioEngine.inputNode
            node.installTap(onBus: 0, bufferSize: 1024, format: node.outputFormat(forBus: 0)) { buffer, _ in request.append(buffer) }
            audioEngine.prepare()
            try audioEngine.start()
            isRecording = true
            recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
                if let result {
                    DispatchQueue.main.async { onTranscript(result.bestTranscription.formattedString, result.isFinal) }
                }
                if let error {
                    Task { @MainActor in self?.finishAudioCapture(); onError(error.localizedDescription) }
                } else if result?.isFinal == true {
                    Task { @MainActor in self?.finishAudioCapture() }
                }
            }
        } catch {
            finishAudioCapture()
            onError(error.localizedDescription)
        }
    }

    func stopRecording() { finishAudioCapture() }
    private func finishAudioCapture() {
        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        isRecording = false
        try? AVAudioSession.sharedInstance().setActive(false)
    }
}
