import Foundation

struct ChatService {
    let baseURL: String
    let appKey: String

    enum ServiceError: LocalizedError {
        case invalidURL
        case badStatus(Int, String)

        var errorDescription: String? {
            switch self {
            case .invalidURL:
                return "The backend URL is invalid."
            case .badStatus(let code, let detail):
                return "Server error \(code): \(detail)"
            }
        }
    }

    func send(messages: [APIMessage]) async throws -> String {
        var trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }

        guard let url = URL(string: trimmed + "/chat") else {
            throw ServiceError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(appKey, forHTTPHeaderField: "X-App-Key")
        request.httpBody = try JSONEncoder().encode(ChatRequest(messages: messages))

        let (data, response) = try await URLSession.shared.data(for: request)

        if let http = response as? HTTPURLResponse,
           !(200..<300).contains(http.statusCode) {
            let detail = String(data: data, encoding: .utf8) ?? ""
            throw ServiceError.badStatus(http.statusCode, detail)
        }

        return try JSONDecoder().decode(ChatResponse.self, from: data).reply
    }
}

