import Foundation

/// Reader for the local JSON emitted by `Scripts/dictation_pipeline.py`.
public struct LocalTranscriptionFile: Decodable {
    public let schemaVersion: Int?
    public let source: String
    public let language: String?
    public let model: String?
    public let sentences: [LocalSentence]

    public struct LocalSentence: Decodable {
        public let index: Int
        public let scriptID: String
        public let text: String
        public let start: Double
        public let end: Double
        public let units: [LocalUnit]

        enum CodingKeys: String, CodingKey {
            case index
            case scriptID = "script_id"
            case text
            case start
            case end
            case units
        }
    }

    public struct LocalUnit: Decodable {
        public let id: String
        public let text: String
        public let start: Double
        public let end: Double
    }

    public enum ParseError: LocalizedError {
        case noSentences
        case invalidSentence(Int, String)
        case duplicateUnitID(String)
        case invalidFile(String)

        public var errorDescription: String? {
            switch self {
            case .noSentences:
                return "La transcripción local no devolvió frases."
            case .invalidSentence(let index, let reason):
                return "La frase \(index) de la transcripción local no es válida: \(reason)"
            case .duplicateUnitID(let id):
                return "ID de palabra duplicado en la transcripción local: \(id)"
            case .invalidFile(let detail):
                return "No se pudo leer la caché de transcripción local: \(detail)"
            }
        }
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case source
        case language
        case model
        case sentences
    }

    public static func load(from url: URL) throws -> LocalTranscriptionFile {
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        do {
            return try decoder.decode(LocalTranscriptionFile.self, from: data)
        } catch {
            throw ParseError.invalidFile(Self.describe(decodingError: error))
        }
    }

    private static func describe(decodingError error: Error) -> String {
        guard let decodingError = error as? DecodingError else {
            return error.localizedDescription
        }
        switch decodingError {
        case .keyNotFound(let key, let context):
            let path = context.codingPath.map(\.stringValue).joined(separator: ".")
            return "Falta el campo \(key.stringValue)\(path.isEmpty ? "" : " (\(path))")"
        case .typeMismatch(let type, let context):
            let path = context.codingPath.map(\.stringValue).joined(separator: ".")
            return "Tipo de campo no válido (\(path.isEmpty ? "raíz" : path)), se esperaba \(type)"
        case .valueNotFound(let type, let context):
            let path = context.codingPath.map(\.stringValue).joined(separator: ".")
            return "Falta el valor del campo (\(path.isEmpty ? "raíz" : path)), se esperaba \(type)"
        case .dataCorrupted(let context):
            let path = context.codingPath.map(\.stringValue).joined(separator: ".")
            return "Datos dañados\(path.isEmpty ? "" : " (\(path))")"
        @unknown default:
            return decodingError.localizedDescription
        }
    }

    public func makeSentences() throws -> [DictationSentence] {
        guard !sentences.isEmpty else { throw ParseError.noSentences }
        var seenScriptIDs = Set<String>()
        var seenUnitIDs = Set<String>()
        var result: [DictationSentence] = []
        result.reserveCapacity(sentences.count)

        for (offset, item) in sentences.enumerated() {
            let displayIndex = offset + 1
            guard !item.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ParseError.invalidSentence(displayIndex, "El texto está vacío")
            }
            guard item.start.isFinite, item.end.isFinite, item.end > item.start, item.start >= 0 else {
                throw ParseError.invalidSentence(displayIndex, "Intervalo de tiempo no válido")
            }
            guard seenScriptIDs.insert(item.scriptID).inserted else {
                throw ParseError.invalidSentence(displayIndex, "ID de frase duplicado")
            }
            var units: [AlignedUnit] = []
            for unit in item.units {
                guard !unit.id.isEmpty, seenUnitIDs.insert(unit.id).inserted else {
                    throw ParseError.duplicateUnitID(unit.id)
                }
                guard unit.start.isFinite, unit.end.isFinite, unit.end >= unit.start else {
                    throw ParseError.invalidSentence(displayIndex, "Marca de tiempo de palabra no válida")
                }
                units.append(AlignedUnit(
                    id: unit.id,
                    text: unit.text,
                    start: unit.start,
                    end: unit.end
                ))
            }
            result.append(DictationSentence(
                scriptID: item.scriptID,
                index: displayIndex,
                text: item.text,
                start: item.start,
                end: item.end,
                clipFile: nil,
                units: units
            ))
        }
        return result
    }
}
