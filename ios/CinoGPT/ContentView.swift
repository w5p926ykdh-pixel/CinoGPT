
import SwiftUI

struct ContentView: View {
    @AppStorage("backendURL")
    private var backendURL = ""

    @State private var appKey =
        KeychainStore.read(account: "appKey")

    @State private var messages: [ChatMessage] = [
        ChatMessage(
            role: "assistant",
            content: "Hi! I'm CinoGPT. What are we thinking about today?"
        )
    ]

    @State private var input = ""
    @State private var isSending = false
    @State private var errorText: String?
    @State private var showingSettings = false

    private let systemPrompt = """
    You are CinoGPT, a helpful, intelligent and friendly AI.
    Answer naturally, explain things clearly and admit when
    you do not know something.
    """

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 14) {
                            ForEach(messages) { message in
                                MessageBubble(message: message)
                                    .id(message.id)
                            }

                            if isSending {
                                HStack {
                                    ProgressView()
                                    Text("CinoGPT is thinking...")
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
                        if let last = messages.last {
                            withAnimation {
                                proxy.scrollTo(
                                    last.id,
                                    anchor: .bottom
                                )
                            }
                        }
                    }
                }

                if let errorText {
                    Text(errorText)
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

            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        messages = [
                            ChatMessage(
                                role: "assistant",
                                content: "New conversation. What would you like to discuss?"
                            )
                        ]
                        errorText = nil
                    } label: {
                        Image(systemName: "square.and.pencil")
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }

            .sheet(isPresented: $showingSettings) {
                SettingsView(
                    backendURL: $backendURL,
                    appKey: $appKey
                )
            }
        }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 10) {

            TextField(
                "Message CinoGPT...",
                text: $input,
                axis: .vertical
            )
            .lineLimit(1...5)
            .padding(12)
            .background(
                Color(uiColor: .secondarySystemBackground)
            )
            .clipShape(RoundedRectangle(cornerRadius: 20))

            Button(action: send) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(Color.accentColor)
                    .clipShape(Circle())
            }
            .disabled(
                input.trimmingCharacters(
                    in: .whitespacesAndNewlines
                ).isEmpty || isSending
            )
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func send() {
        let text = input.trimmingCharacters(
            in: .whitespacesAndNewlines
        )

        guard !text.isEmpty, !isSending else {
            return
        }

        guard !backendURL.isEmpty, !appKey.isEmpty else {
            errorText = "Configure your backend in Settings."
            showingSettings = true
            return
        }

        input = ""
        errorText = nil

        messages.append(
            ChatMessage(role: "user", content: text)
        )

        isSending = true

        Task {
            defer {
                isSending = false
            }

            do {
                let history = messages.suffix(20).map {
                    APIMessage(
                        role: $0.role,
                        content: $0.content
                    )
                }

                let requestMessages = [
                    APIMessage(
                        role: "system",
                        content: systemPrompt
                    )
                ] + history

                let service = ChatService(
                    baseURL: backendURL,
                    appKey: appKey
                )

                let reply = try await service.send(
                    messages: requestMessages
                )

                messages.append(
                    ChatMessage(
                        role: "assistant",
                        content: reply
                    )
                )

            } catch {
                errorText = error.localizedDescription
            }
        }
    }
}

private struct MessageBubble: View {
    let message: ChatMessage

    private var isUser: Bool {
        message.role == "user"
    }

    var body: some View {
        HStack {
            if isUser {
                Spacer(minLength: 45)
            }

            Text(message.content)
                .textSelection(.enabled)
                .padding(.horizontal, 15)
                .padding(.vertical, 11)
                .foregroundStyle(
                    isUser ? .white : .primary
                )
                .background(
                    isUser
                    ? Color.accentColor
                    : Color(uiColor: .secondarySystemBackground)
                )
                .clipShape(
                    RoundedRectangle(cornerRadius: 19)
                )

            if !isUser {
                Spacer(minLength: 35)
            }
        }
        .padding(.horizontal)
        .frame(maxWidth: .infinity)
    }
}

private struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss

    @Binding var backendURL: String
    @Binding var appKey: String

    @State private var draftURL = ""
    @State private var draftKey = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Backend") {
                    TextField(
                        "https://your-server.example.com",
                        text: $draftURL
                    )
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()

                    SecureField(
                        "Backend app key",
                        text: $draftKey
                    )
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                }

                Section {
                    Text(
                        "Your Hugging Face token belongs on the server, never in this app."
                    )
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)

            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        backendURL = draftURL.trimmingCharacters(
                            in: .whitespacesAndNewlines
                        )

                        appKey = draftKey

                        KeychainStore.save(
                            draftKey,
                            account: "appKey"
                        )

                        dismiss()
                    }
                }
            }
            .onAppear {
                draftURL = backendURL
                draftKey = appKey
            }
        }
    }
}
