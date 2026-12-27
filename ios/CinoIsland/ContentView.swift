import ActivityKit
import SwiftUI

private enum IslandPalette {
    static func color(_ hex: String) -> Color {
        let value = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        let number = UInt64(value, radix: 16) ?? 0xAFFF5C
        return Color(
            red: Double((number >> 16) & 0xFF) / 255,
            green: Double((number >> 8) & 0xFF) / 255,
            blue: Double(number & 0xFF) / 255
        )
    }
}

struct ContentView: View {
    @AppStorage("island.backendURL") private var backendURL = ""
    @AppStorage("island.cat") private var cat = "🐈"
    @AppStorage("island.accent") private var accentHex = "B2F56B"
    @AppStorage("island.clock24") private var clock24 = true
    @AppStorage("island.seconds") private var showSeconds = true
    @AppStorage("island.catStyle") private var catStyle = "Pixel cat"

    @State private var appToken = SecureToken.read()
    @State private var draft = ""
    @State private var messages: [ChatMessage] = []
    @State private var sending = false
    @State private var errorText: String?
    @State private var selectedTab = 0

    private let colors = ["B2F56B", "71D7FF", "C5A3FF", "FF9FBD", "FFFFFF"]
    private let cats = ["🐈", "🐈‍⬛", "ฅ^•ﻌ•^ฅ", "=^.^=", "ᓚᘏᗢ"]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Section", selection: $selectedTab) {
                    Text("Chat").tag(0)
                    Text("Customize").tag(1)
                }
                .pickerStyle(.segmented)
                .padding()

                if selectedTab == 0 {
                    chatView
                } else {
                    customizeView
                }
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("CinoIsland")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await startOrUpdateActivity(preview: "Ready when you are.", status: "Clock running") }
                    } label: {
                        Image(systemName: "island")
                    }
                    .accessibilityLabel("Start or refresh island")
                }
            }
        }
        .onAppear {
            Task { await startOrUpdateActivity(preview: "Ready when you are.", status: "Clock running") }
        }
        .onOpenURL { url in
            if url.host == "chat" { selectedTab = 0 }
        }
    }

    private var chatView: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Text(cat).font(.system(size: 34))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Your island assistant").font(.headline)
                    Text("Tap the island to return to this chat.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Circle().fill(IslandPalette.color(accentHex)).frame(width: 9, height: 9)
            }
            .padding()
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18))

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if messages.isEmpty {
                        Text("Hey! I'm ready. Connect an AI backend in Customize to start chatting.")
                            .foregroundStyle(.secondary)
                            .padding()
                    }
                    ForEach(messages) { message in
                        HStack {
                            if message.role == "assistant" { bubble(message.content, assistant: true); Spacer(minLength: 35) }
                            else { Spacer(minLength: 35); bubble(message.content, assistant: false) }
                        }
                    }
                    if sending {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Thinking…").foregroundStyle(.secondary).font(.caption)
                        }.padding(.horizontal)
                    }
                }
            }

            if let errorText {
                Text(errorText).font(.caption).foregroundStyle(.red).frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(alignment: .bottom, spacing: 10) {
                TextField("Message CinoIsland…", text: $draft, axis: .vertical)
                    .lineLimit(1...5)
                    .padding(12)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
                Button(action: send) {
                    Image(systemName: "arrow.up")
                        .font(.headline)
                        .foregroundStyle(.black)
                        .frame(width: 44, height: 44)
                        .background(IslandPalette.color(accentHex), in: Circle())
                }
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || sending)
            }
        }
        .padding()
    }

    private func bubble(_ text: String, assistant: Bool) -> some View {
        Text(text)
            .padding(12)
            .foregroundStyle(.white)
            .background(assistant ? Color.white.opacity(0.10) : IslandPalette.color(accentHex).opacity(0.22),
                        in: RoundedRectangle(cornerRadius: 16))
    }

    private var customizeView: some View {
        Form {
            Section("Compact pill") {
                HStack {
                    Text("Pixel cat")
                    Spacer()
                    Text(cat).font(.title2)
                }
                Picker("Cat style", selection: $catStyle) {
                    Text("Pixel cat").tag("Pixel cat")
                    Text("Minimal").tag("Minimal")
                    Text("Cute text cat").tag("Cute text cat")
                }
                .onChange(of: catStyle) { _, value in
                    switch value {
                    case "Minimal": cat = "🐈‍⬛"
                    case "Cute text cat": cat = "ฅ^•ﻌ•^ฅ"
                    default: cat = "🐈"
                    }
                    refreshActivity()
                }
                Picker("Cat", selection: $cat) {
                    ForEach(cats, id: \.self) { Text($0).tag($0) }
                }
            }

            Section("Giant island clock") {
                Toggle("24-hour clock", isOn: $clock24)
                Toggle("Show seconds", isOn: $showSeconds)
                HStack {
                    Text("Accent")
                    Spacer()
                    ForEach(colors, id: \.self) { hex in
                        Circle()
                            .fill(IslandPalette.color(hex))
                            .frame(width: 27, height: 27)
                            .overlay(Circle().stroke(.white.opacity(accentHex == hex ? 1 : 0), lineWidth: 2))
                            .onTapGesture { accentHex = hex; refreshActivity() }
                    }
                }
            }

            Section("AI connection") {
                TextField("Backend URL (https://…)", text: $backendURL)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                SecureField("Backend app token", text: $appToken)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Save connection") {
                    SecureToken.save(appToken)
                    errorText = "Connection settings saved."
                }
                Text("Use a private backend that exposes POST /chat and returns { reply: "…" }. Keep provider credentials on that server, never in the app.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Button("Refresh Dynamic Island") { refreshActivity() }
                Button("End Dynamic Island activity", role: .destructive) {
                    Task {
                        for activity in Activity<CinoIslandAttributes>.activities {
                            await activity.end(nil, dismissalPolicy: .immediate)
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .onChange(of: cat) { _, _ in refreshActivity() }
        .onChange(of: clock24) { _, _ in refreshActivity() }
        .onChange(of: showSeconds) { _, _ in refreshActivity() }
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !sending else { return }
        draft = ""
        messages.append(ChatMessage(role: "user", content: text))
        sending = true
        errorText = nil

        Task {
            do {
                let reply = try await ChatService(baseURL: backendURL, appToken: appToken)
                    .send(messages: messages)
                messages.append(ChatMessage(role: "assistant", content: reply))
                await startOrUpdateActivity(preview: reply, status: "AI replied")
            } catch {
                errorText = error.localizedDescription
                await startOrUpdateActivity(preview: "Tap to continue chatting.", status: "Needs connection")
            }
            sending = false
        }
    }

    private func refreshActivity() {
        Task { await startOrUpdateActivity(preview: messages.last?.content ?? "Ready when you are.", status: "Clock running") }
    }

    @MainActor
    private func startOrUpdateActivity(preview: String, status: String) async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let state = CinoIslandAttributes.ContentState(
            cat: cat,
            accentHex: accentHex,
            clock24h: clock24,
            showSeconds: showSeconds,
            preview: String(preview.prefix(90)),
            status: status
        )
        let content = ActivityContent(state: state, staleDate: nil)

        if let activity = Activity<CinoIslandAttributes>.activities.first {
            await activity.update(content)
        } else {
            let attributes = CinoIslandAttributes(appName: "CinoIsland")
            do {
                _ = try Activity.request(attributes: attributes, content: content, pushType: nil)
            } catch {
                errorText = "Could not start Live Activity: \(error.localizedDescription)"
            }
        }
    }
}
