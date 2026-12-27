import Foundation
import Security

struct ChatMessage: Identifiable, Codable, Hashable {
    let id: UUID
    let role: String
    let content: String

    init(role: String, content: String) {
        self.id = UUID()
        self.role = role
        self.content = content
    }
}

private struct ChatRequest: Encodable {
    let messages: [ChatMessage]
}

private struct ChatResponse: Decodable {
    let reply: String
}

struct ChatService {
    enum ServiceError: LocalizedError {
        case missingConfiguration
        case invalidURL
        case server(String)

        var errorDescription: String? {
            switch self {
            case .missingConfiguration:
                return "Add your AI backend URL and app token in Settings."
            case .invalidURL:
                return "The backend URL is invalid."
            case .server(let message):
                return message
            }
        }
    }

    let baseURL: String
    let appToken: String

    func send(messages: [ChatMessage]) async throws -> String {
        guard !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !appToken.isEmpty else {
            throw ServiceError.missingConfiguration
        }

        let root = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard let url = URL(string: root + "/chat") else {
            throw ServiceError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(appToken, forHTTPHeaderField: "X-App-Key")
        request.httpBody = try JSONEncoder().encode(ChatRequest(messages: messages))

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ServiceError.server("The server returned an invalid response.")
        }
        guard (200..<300).contains(http.statusCode) else {
            let detail = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw ServiceError.server(detail)
        }
        return try JSONDecoder().decode(ChatResponse.self, from: data).reply
    }
}

enum SecureToken {
    private static let service = "com.cino.CinoIsland"

    static func read() -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "backend-token",
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let value = String(data: data, encoding: .utf8) else { return "" }
        return value
    }

    static func save(_ value: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "backend-token"
        ]
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }
}
