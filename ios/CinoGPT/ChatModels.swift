
import Foundation

struct ChatMessage: Identifiable, Codable {
    let id: UUID
    let role: String
    let content: String

    init(
        id: UUID = UUID(),
        role: String,
        content: String
    ) {
        self.id = id
        self.role = role
        self.content = content
    }
}

struct APIMessage: Codable {
    let role: String
    let content: String
}

struct ChatRequest: Codable {
    let messages: [APIMessage]
}

struct ChatResponse: Codable {
    let reply: String
}
