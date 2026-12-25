import Foundation

public enum AIError: LocalizedError, Equatable {
    case notConfigured, badAddress, invalidKey, noCredit, modelNotFound, rateLimited, unavailable, unreachable, tooLong
    case refused, truncated, badFormat, timeout, needsConsent
    case rejected(String)

    public var errorDescription: String? {
        switch self {
        case .notConfigured: tr("Aucune IA n'est connectée. Choisis-en une dans les réglages.", "No AI is connected. Pick one in Settings.")
        case .badAddress: tr("L'adresse du service n'est pas valide. Elle doit commencer par https://.", "The service address isn't valid. It must start with https://.")
        case .invalidKey: tr("Ce service refuse la clé. Vérifie-la dans les réglages.", "The service rejected the key. Check it in Settings.")
        case .noCredit: tr("Ton compte chez ce fournisseur n'a plus de crédit.", "Your account with this provider is out of credit.")
        case .modelNotFound: tr("Ce modèle n'est pas disponible avec ta clé. Choisis-en un autre dans les réglages.", "This model isn't available with your key. Pick another in Settings.")
        case .rateLimited: tr("Trop de demandes, ou plafond atteint chez ton fournisseur. Réessaie plus tard.", "Too many requests, or your provider limit is reached. Try again later.")
        case .unavailable: tr("Le service d'IA est surchargé. Réessaie dans un instant.", "The AI service is overloaded. Try again shortly.")
        case .unreachable: tr("Impossible de joindre l'IA. Vérifie ta connexion, ou qu'Ollama est ouvert.", "Can't reach the AI. Check your connection, or that Ollama is running.")
        case .tooLong: tr("Ce texte est trop long pour cette commande.", "This text is too long for this command.")
        case .refused: tr("L'IA a refusé cette demande. Essaie de la formuler autrement.", "The AI declined this request. Try wording it differently.")
        case .truncated: tr("La réponse de l'IA a été coupée. Essaie une demande plus simple.", "The AI's answer was cut off. Try a simpler request.")
        case .badFormat: tr("L'IA n'a pas donné de réponse utilisable. Réessaie, ou choisis un autre modèle.", "The AI didn't give a usable answer. Try again, or pick another model.")
        case .timeout: tr("L'IA met trop de temps à répondre.", "The AI is taking too long to answer.")
        case .needsConsent: tr("Ouvre l'app pour accepter l'envoi du texte à ce fournisseur.", "Open the app to allow sending text to this provider.")
        case .rejected(let message): message
        }
    }
}

public struct AIModel: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
}

/// Appels HTTP directs : il n'existe pas de SDK Swift officiel, et l'app parle à trois familles de services.
public struct AIClient: Sendable {
    public let provider: Provider
    public let baseURL: URL
    public let model: String
    private let key: String?
    private let session: URLSession

    static let anthropicVersion = "2026-10-21"

    public init(provider: Provider, baseURL: URL, model: String, key: String?, configuration: URLSessionConfiguration = .ephemeral) {
        self.provider = provider; self.baseURL = baseURL; self.model = model; self.key = key
        configuration.timeoutIntervalForRequest = 300
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }

    /// Prêt à servir selon les réglages. `requiresModel` est faux quand on veut seulement lister les modèles.
    public static func current(_ preferences: Preferences, key: String? = nil, requiresModel: Bool = true) throws -> AIClient {
        guard let url = preferences.baseURL else { throw AIError.badAddress }
        let isLocal = url.scheme == "http"
        let key = key ?? (preferences.provider.needsKey ? Keychain.read(preferences.keyAccount) : nil)
        if preferences.provider.needsKey && !isLocal && (key ?? "").isEmpty { throw AIError.notConfigured }
        guard !requiresModel || preferences.model != nil else { throw AIError.notConfigured }
        return AIClient(provider: preferences.provider, baseURL: url, model: preferences.model ?? "", key: key)
    }

    // MARK: Modèles

    public func models() async throws -> [AIModel] {
        switch provider {
        case .anthropic:
            let json = try await send("models?limit=1000")
            return list(json["data"]).compactMap { entry in
                (entry["id"] as? String).map { AIModel(id: $0, name: entry["display_name"] as? String ?? $0) }
            }
        case .openai:
            return list(try await send("models")["data"]).compactMap { ($0["id"] as? String).map { AIModel(id: $0, name: $0) } }.sorted { $0.id < $1.id }
        case .ollama:
            return list(try await send("tags")["models"]).compactMap { ($0["name"] as? String).map { AIModel(id: $0, name: $0) } }
        }
    }

    // MARK: Texte

    /// Une demande, une réponse. Avec `schema`, la réponse doit être un objet JSON conforme.
    public func complete(system: String, user: String, schema: [String: Any]? = nil) async throws -> String {
        switch provider {
        case .anthropic: try await completeAnthropic(system, user, schema)
        case .openai: try await completeOpenAI(system, user, schema)
        case .ollama: try await completeOllama(system, user, schema)
        }
    }

    private func completeAnthropic(_ system: String, _ user: String, _ schema: [String: Any]?) async throws -> String {
        var body: [String: Any] = ["model": model, "max_tokens": 16000, "system": system, "messages": [["role": "user", "content": user]]]
        if let schema { body["output_config"] = ["format": ["type": "json_schema", "schema": schema]] }
        let json = try await send("messages", body: body)
        // Toujours lire la raison d'arrêt avant le contenu.
        switch json["stop_reason"] as? String {
        case "refusal": throw AIError.refused
        case "max_tokens", "model_context_window_exceeded": throw AIError.truncated
        case "end_turn", "stop_sequence": break
        default: throw AIError.badFormat
        }
        let texts = list(json["content"]).filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }
        guard let text = schema == nil ? texts.joined() : texts.last, !text.isEmpty else { throw AIError.badFormat }
        return text
    }

    private func completeOpenAI(_ system: String, _ user: String, _ schema: [String: Any]?) async throws -> String {
        func body(_ system: String, format: Bool) -> [String: Any] {
            var body: [String: Any] = ["model": model, "messages": [["role": "system", "content": system], ["role": "user", "content": user]]]
            if format, let schema { body["response_format"] = ["type": "json_schema", "json_schema": ["name": "command", "strict": true, "schema": schema] as [String: Any]] }
            return body
        }
        let json: [String: Any]
        do {
            json = try await send("chat/completions", body: body(system, format: true))
        } catch AIError.rejected(let message) {
            guard let schema else { throw AIError.rejected(message) }
            // Certains services compatibles ne connaissent pas `json_schema` : on décrit alors le format dans la consigne.
            json = try await send("chat/completions", body: body(system + "\n\nAnswer with a single JSON object matching this schema, and nothing else:\n" + Self.text(schema), format: false))
        }
        guard let choice = list(json["choices"]).first, let message = choice["message"] as? [String: Any] else { throw AIError.badFormat }
        if let refusal = message["refusal"] as? String, !refusal.isEmpty { throw AIError.refused }
        switch choice["finish_reason"] as? String {
        case "length": throw AIError.truncated
        case "content_filter": throw AIError.refused
        default: break
        }
        guard let text = message["content"] as? String, !text.isEmpty else { throw AIError.badFormat }
        return text
    }

    private func completeOllama(_ system: String, _ user: String, _ schema: [String: Any]?) async throws -> String {
        var body: [String: Any] = ["model": model, "stream": false, "options": ["num_ctx": 16384],
                                   "messages": [["role": "system", "content": system], ["role": "user", "content": user]]]
        if let schema { body["format"] = schema }
        let json = try await send("chat", body: body)
        if json["done_reason"] as? String == "length" { throw AIError.truncated }
        guard let text = (json["message"] as? [String: Any])?["content"] as? String, !text.isEmpty else { throw AIError.badFormat }
        return text
    }

    // MARK: Réseau

    private func send(_ path: String, body: [String: Any]? = nil) async throws -> [String: Any] {
        guard let url = URL(string: baseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/" + path) else { throw AIError.badAddress }
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(AppInfo.name, forHTTPHeaderField: "User-Agent")
        switch provider {
        case .anthropic:
            request.setValue(Self.anthropicVersion, forHTTPHeaderField: "anthropic-version")
            request.setValue(key, forHTTPHeaderField: "x-api-key")
        case .openai: if let key, !key.isEmpty { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        case .ollama: break
        }
        if let body {
            request.httpMethod = "POST"
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            switch error.code {
            case .cancelled: throw CancellationError()
            case .timedOut: throw AIError.timeout
            default: throw AIError.unreachable
            }
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard status == 200 else { throw failure(status, json) }
        guard let json else { throw AIError.badFormat }
        return json
    }

    private func failure(_ status: Int, _ json: [String: Any]?) -> AIError {
        let error = json?["error"] as? [String: Any]
        let message = error?["message"] as? String ?? json?["error"] as? String ?? ""
        switch status {
        case 401, 403: return .invalidKey
        case 402: return .noCredit
        case 404: return .modelNotFound
        case 413: return .tooLong
        case 429: return (error?["code"] as? String) == "insufficient_quota" ? .noCredit : .rateLimited
        case 500...: return .unavailable
        default:
            if message.localizedCaseInsensitiveContains("credit balance") { return .noCredit }
            // On retire la clé au cas où un service la recopierait dans son message.
            var safe = String(message.prefix(300))
            if let key, !key.isEmpty { safe = safe.replacingOccurrences(of: key, with: "•••") }
            return .rejected(safe.isEmpty ? tr("Le service a refusé la demande (\(status)).", "The service refused the request (\(status)).") : safe)
        }
    }

    private func list(_ value: Any?) -> [[String: Any]] { value as? [[String: Any]] ?? [] }
    static func text(_ object: [String: Any]) -> String {
        (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}

/// Une redirection pourrait emmener la clé vers un autre serveur : on les refuse toutes.
private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? { nil }
}
