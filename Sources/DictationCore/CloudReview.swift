import Foundation

public struct CloudReviewSentence: Equatable, Sendable {
    public let id: String
    public let text: String
    public let units: [AlignedUnit]

    public init(id: String, text: String, units: [AlignedUnit]) {
        self.id = id
        self.text = text
        self.units = units
    }
}

public struct CloudReviewValidationResult: Equatable, Sendable {
    public let suggestions: [CloudSuggestion]
    public let rejectedCount: Int
    public let rejectionReasons: [String]

    public init(suggestions: [CloudSuggestion], rejectedCount: Int, rejectionReasons: [String]) {
        self.suggestions = suggestions
        self.rejectedCount = rejectedCount
        self.rejectionReasons = rejectionReasons
    }
}

public enum CloudReviewParseError: LocalizedError, Equatable {
    case emptyResponse
    case malformedJSON(String)
    case missingSuggestions

    public var errorDescription: String? {
        switch self {
        case .emptyResponse:
            return "La nube devolvió una respuesta vacía."
        case .malformedJSON(let detail):
            return "No se pudo interpretar el formato de la nube: \(detail)"
        case .missingSuggestions:
            return "La respuesta de la nube no incluye el array suggestions."
        }
    }
}

/// Builds a text-only review request and validates every returned suggestion
/// against locally generated sentence/word IDs. The model never provides times.
public enum CloudReviewValidator {
    public static func prompt(for sentences: [CloudReviewSentence]) -> String {
        let payload = RequestPayload(sentences: sentences.map {
            RequestSentence(
                sentence_id: $0.id,
                text: $0.text,
                units: $0.units.map { RequestUnit(id: $0.id, text: $0.text) }
            )
        })
        let json = (try? JSONEncoder().encode(payload))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{\"sentences\":[]}"
        return """
        Eres un asistente riguroso de corrección de dictado en español. Revisa solo el texto de transcripción local que te doy y corrige errores evidentes de ortografía, acentos, puntuación y segmentación. No traduzcas, no amplíes, no inventes palabras y no unas frases.

        Devuelve únicamente un objeto JSON, sin bloques Markdown ni explicaciones:
        {
          "suggestions": [
            {
              "sentence_id": "el sentence_id de entrada",
              "used_word_ids": ["todos los ID de palabras/fragmentos en el orden en que aparecen"],
              "corrected_text": "frase completa corregida; null si no hay cambios de texto",
              "split_after_word_id": "si propones un corte, un ID de palabra/fragmento de la frase; si no, null",
              "note": "una nota breve en español, o null"
            }
          ]
        }

        Reglas:
        1. sentence_id, used_word_ids y split_after_word_id solo pueden usar ID que existan en los datos de entrada.
        2. No devuelvas ninguna marca de tiempo ni campos start/end; el tiempo lo decide siempre el sistema local.
        3. Devuelve sugerencias solo cuando sean necesarias; si no hay ninguna, devuelve {"suggestions":[]}.
        4. Como máximo una sugerencia por frase. No cambies el contenido de las palabras, solo su forma escrita; si no estás seguro, déjalo igual.
        5. used_word_ids debe incluir, en orden, todos los ID de palabras/fragmentos de la frase, sin omitir ni inventar ninguno.
        6. Un corte solo puede proponerse después de una palabra/fragmento existente; no muevas, copies ni elimines tiempo de audio.

        JSON de entrada:
        \(json)
        """
    }

    public static func parseAndValidate(
        responseContent: String,
        localSentences: [CloudReviewSentence],
        receivedAt: Date = Date()
    ) throws -> CloudReviewValidationResult {
        let trimmed = responseContent.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw CloudReviewParseError.emptyResponse }
        let jsonText = extractJSONObject(from: trimmed)
        guard let data = jsonText.data(using: .utf8) else {
            throw CloudReviewParseError.malformedJSON("El texto no está en UTF-8")
        }
        let wire: WireResponse
        do {
            wire = try JSONDecoder().decode(WireResponse.self, from: data)
        } catch {
            throw CloudReviewParseError.malformedJSON(error.localizedDescription)
        }

        let localByID = Dictionary(uniqueKeysWithValues: localSentences.map { ($0.id, $0) })
        var accepted: [CloudSuggestion] = []
        var rejectedCount = 0
        var reasons: [String] = []
        var seenSentenceIDs = Set<String>()

        for item in wire.suggestions {
            let sentenceID = item.sentenceID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let local = localByID[sentenceID] else {
                rejectedCount += 1
                reasons.append("ID de frase desconocido: \(displayID(sentenceID))")
                continue
            }
            guard seenSentenceIDs.insert(sentenceID).inserted else {
                rejectedCount += 1
                reasons.append("Sugerencia duplicada: \(sentenceID)")
                continue
            }

            let localUnitIDs = local.units.map(\.id)
            let usedIDs = (item.usedWordIDs ?? []).map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let corrected = item.correctedText?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let correctedText = (corrected?.isEmpty == false) ? corrected : nil
            let splitID = item.splitAfterWordID?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let splitAfter = (splitID?.isEmpty == false) ? splitID : nil

            if let correctedText {
                guard !correctedText.isEmpty, correctedText.count <= 4_000 else {
                    rejectedCount += 1
                    reasons.append("\(sentenceID): texto corregido vacío o demasiado largo")
                    continue
                }
                guard !localUnitIDs.isEmpty else {
                    rejectedCount += 1
                    reasons.append("\(sentenceID): no hay ID de palabras/fragmentos para anclar")
                    continue
                }
                // Order-sensitive exact match: every local unit must be cited once,
                // in order, and no invented anchor may appear.
                guard usedIDs == localUnitIDs else {
                    rejectedCount += 1
                    reasons.append("\(sentenceID): used_word_ids no coincide con los ID locales")
                    continue
                }
                let correctedTokens = AnswerComparator.tokenize(correctedText)
                guard !correctedTokens.isEmpty else {
                    rejectedCount += 1
                    reasons.append("\(sentenceID): el texto corregido no tiene palabras legibles")
                    continue
                }
                guard correctedText != local.text else { continue }
            }

            var validatedSplit: String?
            if let splitAfter {
                guard let position = localUnitIDs.firstIndex(of: splitAfter) else {
                    rejectedCount += 1
                    reasons.append("\(sentenceID): el ancla de corte no es un ID local")
                    continue
                }
                guard position < localUnitIDs.count - 1 else {
                    rejectedCount += 1
                    reasons.append("\(sentenceID): el ancla de corte está al final de la frase")
                    continue
                }
                validatedSplit = splitAfter
                if correctedText == nil, usedIDs != [] {
                    // A split-only suggestion may cite no units or the full ordered set.
                    guard usedIDs == localUnitIDs else {
                        rejectedCount += 1
                        reasons.append("\(sentenceID): los ID de la sugerencia de corte no coinciden")
                        continue
                    }
                }
            }

            guard correctedText != nil || validatedSplit != nil else { continue }
            let note = item.note?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .prefix(500)
            accepted.append(CloudSuggestion(
                sentenceScriptID: sentenceID,
                correctedText: correctedText,
                splitAfterUnitID: validatedSplit,
                usedUnitIDs: usedIDs,
                note: note.map(String.init),
                receivedAt: receivedAt
            ))
        }

        return CloudReviewValidationResult(
            suggestions: accepted,
            rejectedCount: rejectedCount,
            rejectionReasons: reasons
        )
    }

    /// Extracts the first JSON object from either a raw payload or a fenced reply.
    /// This intentionally does not use model-provided timestamps for anything.
    public static func extractJSONObject(from content: String) -> String {
        guard let start = content.firstIndex(of: "{"),
              let end = content.lastIndex(of: "}"),
              start < end
        else { return content }
        return String(content[start...end])
    }

    private static func displayID(_ value: String) -> String {
        value.isEmpty ? "(vacío)" : String(value.prefix(80))
    }

    private struct WireResponse: Decodable {
        let suggestions: [WireSuggestion]
    }

    private struct WireSuggestion: Decodable {
        let sentenceID: String
        let correctedText: String?
        let splitAfterWordID: String?
        let usedWordIDs: [String]?
        let note: String?

        enum CodingKeys: String, CodingKey {
            case sentenceID = "sentence_id"
            case correctedText = "corrected_text"
            case splitAfterWordID = "split_after_word_id"
            case usedWordIDs = "used_word_ids"
            case note
        }
    }

    private struct RequestPayload: Encodable {
        let sentences: [RequestSentence]
    }

    private struct RequestSentence: Encodable {
        let sentence_id: String
        let text: String
        let units: [RequestUnit]
    }

    private struct RequestUnit: Encodable {
        let id: String
        let text: String
    }
}
