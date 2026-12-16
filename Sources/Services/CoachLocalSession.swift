import Foundation
import Security
import CryptoKit

struct CoachOnlineError: LocalizedError {
    let message: String
    var retryable = true
    var errorDescription: String? { message }
}

enum CoachKeychain {
    private static let service = "com.runtracker.app.coach.openrouter"
    private static let account = "personal-api-key"
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service, kSecAttrAccount as String: account]
    }
    static func read() -> String? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func write(_ key: String) throws {
        let data = Data(key.utf8)
        let updated = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if updated == errSecSuccess { return }
        guard updated == errSecItemNotFound else {
            throw CoachOnlineError(message: "Не удалось сохранить подключение в Keychain.")
        }
        var request = query
        request[kSecValueData as String] = data
        request[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(request as CFDictionary, nil) == errSecSuccess else {
            throw CoachOnlineError(message: "Не удалось сохранить подключение в Keychain.")
        }
    }
    static func remove() { SecItemDelete(query as CFDictionary) }
}

struct CoachOnlineModel: Codable, Identifiable {
    let id: String
    let name: String
    static let automatic = Self(id: "openrouter/free", name: "Автовыбор бесплатной модели")
}

struct CoachOnlineMessage: Codable {
    let role: String
    let content: String
}

enum OpenRouterClient {
    static func authorization() throws -> (url: URL, verifier: String) {
        var random = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, random.count, &random) == errSecSuccess else {
            throw CoachOnlineError(message: "Не удалось создать защищённый код входа.")
        }
        let verifier = base64URL(Data(random))
        let challenge = base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        var url = URLComponents(string: "https://openrouter.ai/auth")!
        url.queryItems = [
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "key_label", value: "RunTracker Coach")
        ]
        guard let address = url.url else { throw URLError(.badURL) }
        return (address, verifier)
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    static func exchange(code: String, verifier: String) async throws -> String {
        var request = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/auth/keys")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "code": code, "code_verifier": verifier, "code_challenge_method": "S256"
        ])
        let (data, response) = try await URLSession.shared.data(for: request)
        try check(response)
        let result = try JSONDecoder().decode(KeyResponse.self, from: data)
        guard !result.key.isEmpty else { throw CoachOnlineError(message: "OpenRouter не вернул ключ.") }
        return result.key
    }

    static func models() async throws -> [CoachOnlineModel] {
        let (data, response) = try await URLSession.shared.data(from: URL(string: "https://openrouter.ai/api/v1/models")!)
        try check(response)
        let catalog = try JSONDecoder().decode(ModelResponse.self, from: data)
        let free = catalog.data.filter {
            $0.id.hasSuffix(":free") &&
            Double($0.pricing.prompt) == 0 && Double($0.pricing.completion) == 0 &&
            ($0.architecture?.output_modalities?.contains("text") ?? true)
        }.map { CoachOnlineModel(id: $0.id, name: $0.name) }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return [.automatic] + free
    }

    @MainActor
    static func complete(key: String, model: String, messages: [CoachOnlineMessage],
                         stream: Bool, maxTokens: Int, timeoutInterval: TimeInterval = 120,
                         onText: ((String) -> Void)? = nil) async throws -> String {
        guard model == CoachOnlineModel.automatic.id || model.hasSuffix(":free") else {
            throw CoachOnlineError(message: "Разрешены только бесплатные модели.")
        }
        var request = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/chat/completions")!)
        request.httpMethod = "POST"
        request.timeoutInterval = timeoutInterval
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("RunTracker Coach", forHTTPHeaderField: "X-Title")
        let rows = messages.map { ["role": $0.role, "content": $0.content] }
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": model, "messages": rows, "stream": stream,
            "max_tokens": maxTokens, "temperature": stream ? 0.6 : 0.2
        ])
        if !stream {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForResource = timeoutInterval
            let session = URLSession(configuration: config)
            defer { session.finishTasksAndInvalidate() }
            let (data, response) = try await session.data(for: request)
            try check(response)
            let result = try JSONDecoder().decode(Completion.self, from: data)
            if let providerError = result.error {
                throw CoachOnlineError(message: "OpenRouter: \(providerError.message ?? "поставщик не вернул описание ошибки").")
            }
            guard let choice = result.choices?.first else {
                throw CoachOnlineError(message: "Модель \(model) вернула пустой список ответов. Попробую другую бесплатную модель.")
            }
            guard let value = choice.message?.content?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !value.isEmpty else {
                let reason = choice.finishReason ?? "не указан"
                throw CoachOnlineError(message: "Модель \(model) завершила запрос без текста (finish_reason: \(reason)). Попробую другую бесплатную модель.")
            }
            return value
        }
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        try check(response)
        var answer = ""
        var finished = false
        for try await line in bytes.lines {
            try Task.checkCancellation()
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if payload == "[DONE]" { finished = true; break }
            guard let event = try? JSONDecoder().decode(Completion.self, from: Data(payload.utf8)) else { continue }
            if let providerError = event.error {
                throw CoachOnlineError(message: "OpenRouter: \(providerError.message ?? "ответ модели прерван провайдером").")
            }
            if let reason = event.choices?.first?.finishReason {
                guard reason == "stop" else { throw CoachOnlineError(message: "Ответ прерван. Попробуй задать вопрос короче.") }
                finished = true
            }
            if let delta = event.choices?.first?.delta?.content {
                answer += delta
                onText?(answer)
            }
        }
        guard finished, !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CoachOnlineError(message: "Модель не вернула текст. Попробуй другую бесплатную модель.")
        }
        return answer
    }

    private static func check(_ response: URLResponse) throws {
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw URLError(.badServerResponse) }
        switch status {
        case 200...299: return
        case 401, 403: throw CoachOnlineError(message: "OpenRouter отклонил запрос. Проверь подключение аккаунта и доступность сервиса.", retryable: false)
        case 402: throw CoachOnlineError(message: "Провайдер требует оплату. RunTracker не переключается на платные модели.", retryable: false)
        case 429: throw CoachOnlineError(message: "Достигнут лимит бесплатных запросов или модель перегружена. Попробуй позже.", retryable: false)
        default: throw CoachOnlineError(message: "Ошибка OpenRouter (HTTP \(status)). Попробуй позже или выбери другую модель.")
        }
    }

    private struct KeyResponse: Decodable { let key: String }
    private struct ModelResponse: Decodable {
        let data: [Model]
        struct Model: Decodable {
            let id: String
            let name: String
            let pricing: Pricing
            let architecture: Architecture?
            struct Pricing: Decodable { let prompt: String; let completion: String }
            struct Architecture: Decodable { let output_modalities: [String]? }
        }
    }
    private struct Completion: Decodable {
        let choices: [Choice]?
        let error: ServiceError?
        struct Choice: Decodable {
            let message: Content?
            let delta: Content?
            let finishReason: String?
            enum CodingKeys: String, CodingKey { case message, delta; case finishReason = "finish_reason" }
        }
        struct Content: Decodable {
            let content: String?

            private enum CodingKeys: String, CodingKey { case content }

            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                if let text = try? container.decode(String.self, forKey: .content) {
                    content = text
                } else if let parts = try? container.decode([Part].self, forKey: .content) {
                    content = parts.compactMap(\.text).joined()
                } else {
                    content = nil
                }
            }

            private struct Part: Decodable {
                let text: String?
            }
        }
        struct ServiceError: Decodable { let message: String? }
    }
}
