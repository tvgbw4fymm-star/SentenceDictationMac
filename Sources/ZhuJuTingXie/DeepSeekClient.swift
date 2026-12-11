import Foundation
import DictationCore

/// Text-only DeepSeek review client. The audio file is never passed here and
/// API keys are never logged or embedded in errors.
final class DeepSeekClient {
    enum ClientError: LocalizedError {
        case invalidEndpoint
        case invalidResponse
        case httpError(status: Int, message: String)
        case network(String)
        case decoding(String)

        var errorDescription: String? {
            switch self {
            case .invalidEndpoint:
                return "La dirección de la API en la nube no es válida."
            case .invalidResponse:
                return "La nube devolvió una respuesta no reconocida."
            case .httpError(let status, let message):
                return "La API en la nube devolvió \(status): \(message)"
            case .network(let message):
                return "No se pudo conectar con la API en la nube: \(message)"
            case .decoding(let message):
                return "No se pudo interpretar la respuesta de la nube: \(message)"
            }
        }
    }

    private let endpoint = URL(string: "https://api.deepseek.com/chat/completions")!
    private let model = "deepseek-chat"
    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 90
        configuration.timeoutIntervalForResource = 120
        configuration.httpAdditionalHeaders = ["Accept": "application/json"]
        self.session = URLSession(configuration: configuration)
    }

    func review(
        sentences: [CloudReviewSentence],
        apiKey: String
    ) async throws -> CloudReviewValidationResult {
        guard !sentences.isEmpty else {
            return CloudReviewValidationResult(suggestions: [], rejectedCount: 0, rejectionReasons: [])
        }
        guard endpoint.scheme == "https" else { throw ClientError.invalidEndpoint }

        let prompt = CloudReviewValidator.prompt(for: sentences)
        let body = RequestBody(
            model: model,
            messages: [
                Message(role: "system", content: "Return only valid JSON that matches the requested schema. Do not discuss or explain."),
                Message(role: "user", content: prompt)
            ],
            response_format: ResponseFormat(type: "json_object"),
            temperature: 0.1,
            max_tokens: 4096,
            stream: false
        )

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw ClientError.network(Self.safeNetworkMessage(error))
        }

        guard let http = response as? HTTPURLResponse else {
            throw ClientError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            let message = Self.apiErrorMessage(from: data) ?? "Inténtalo de nuevo más tarde"
            throw ClientError.httpError(status: http.statusCode, message: message)
        }

        let envelope: APIResponse
        do {
            envelope = try JSONDecoder().decode(APIResponse.self, from: data)
        } catch {
            throw ClientError.decoding("La respuesta no es el JSON esperado")
        }
        guard let content = envelope.choices.first?.message.content else {
            throw ClientError.invalidResponse
        }
        do {
            return try CloudReviewValidator.parseAndValidate(
                responseContent: content,
                localSentences: sentences
            )
        } catch {
            throw ClientError.decoding(error.localizedDescription)
        }
    }

    private static func safeNetworkMessage(_ error: Error) -> String {
        let nsError = error as NSError
        // Deliberately excludes request headers and body.
        return nsError.localizedDescription
    }

    private static func apiErrorMessage(from data: Data) -> String? {
        guard
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let error = object["error"] as? [String: Any],
            let message = error["message"] as? String
        else { return nil }
        return String(message.prefix(300))
    }

    private struct RequestBody: Encodable {
        let model: String
        let messages: [Message]
        let response_format: ResponseFormat
        let temperature: Double
        let max_tokens: Int
        let stream: Bool
    }

    private struct Message: Codable {
        let role: String
        let content: String
    }

    private struct ResponseFormat: Codable {
        let type: String
    }

    private struct APIResponse: Decodable {
        let choices: [Choice]
    }

    private struct Choice: Decodable {
        let message: Message
    }
}
