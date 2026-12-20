import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var modelManager = ModelManager()
    @State private var messages: [ChatMessage] = [
        ChatMessage(role: "assistant", content: "Hi! I'm CinoGPT. Import your GGUF model to get started.")
    ]
    @State private var input = ""
    @State private var isSending = false
    @State private var errorText: String?
    @State private var showingModelImporter = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(modelManager.isLoaded ? .green : .orange)
                        .frame(width: 8, height: 8)
                    Text(modelManager.statusText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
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
            .onChange(of: scenePhase) { phase in
                if phase == .active {
                    Task {
                        await modelManager.loadModelFromDocumentsIfPresent()
                    }
                }
            }
            .toolbar {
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
        HStack(alignment: .bottom, spacing: 10) {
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
            .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSending || !modelManager.isLoaded)
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSending else { return }

        guard modelManager.isLoaded else {
            errorText = "Import your Qwen GGUF model first."
            return
        }

        input = ""
        errorText = nil
        messages.append(ChatMessage(role: "user", content: text))
        isSending = true

        Task {
            defer { isSending = false }
            do {
                let reply = try await modelManager.generateReply(for: messages)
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

            Text(message.content)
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
