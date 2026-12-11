import Foundation

public struct LegacySentenceManifest: Codable, Sendable {
    public let index: Int?
    public let text: String
    public let start: Double
    public let end: Double
    public let audio: String
}

public struct LegacyManifest: Codable, Sendable {
    public let source: String
    public let language: String?
    public let sentences: [LegacySentenceManifest]
}

public enum LegacyImportError: LocalizedError, Equatable {
    case missingManifest(URL)
    case unreadableManifest(String)
    case emptyManifest
    case missingClip(String)
    case invalidSentence(index: Int, reason: String)

    public var errorDescription: String? {
        switch self {
        case .missingManifest(let url):
            return "No hay sentences.json en esta carpeta: \(url.lastPathComponent)"
        case .unreadableManifest(let message):
            return "No se pudo leer sentences.json: \(message)"
        case .emptyManifest:
            return "sentences.json no contiene frases."
        case .missingClip(let name):
            return "Falta el audio de la frase: \(name)"
        case .invalidSentence(let index, let reason):
            return "Datos no válidos en la frase \(index): \(reason)"
        }
    }
}

/// Imports an existing sentence export read-only. No file is created or modified
/// inside `root`; the resulting project points at its WAV files.
public enum LegacyResultImporter {
    public static func makeProject(
        root: URL,
        titleOverride: String? = nil,
        now: Date = Date()
    ) throws -> AudioProject {
        let directory = root.standardizedFileURL
        let manifestURL = directory.appendingPathComponent("sentences.json")
        guard FileManager.default.fileExists(atPath: manifestURL.path) else {
            throw LegacyImportError.missingManifest(directory)
        }

        let manifest: LegacyManifest
        do {
            let data = try Data(contentsOf: manifestURL)
            manifest = try JSONDecoder().decode(LegacyManifest.self, from: data)
        } catch {
            throw LegacyImportError.unreadableManifest(error.localizedDescription)
        }
        guard !manifest.sentences.isEmpty else { throw LegacyImportError.emptyManifest }

        var sentences: [DictationSentence] = []
        sentences.reserveCapacity(manifest.sentences.count)
        for (offset, item) in manifest.sentences.enumerated() {
            let ordinal = item.index ?? offset + 1
            guard item.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
                throw LegacyImportError.invalidSentence(index: ordinal, reason: "El texto está vacío")
            }
            guard item.start.isFinite, item.end.isFinite, item.end > item.start, item.start >= 0 else {
                throw LegacyImportError.invalidSentence(index: ordinal, reason: "Intervalo de tiempo no válido")
            }
            let safeName = (item.audio as NSString).lastPathComponent
            guard safeName == item.audio, safeName.hasSuffix(".wav") else {
                throw LegacyImportError.invalidSentence(index: ordinal, reason: "Nombre de audio no seguro")
            }
            let clipURL = directory.appendingPathComponent(safeName)
            guard FileManager.default.fileExists(atPath: clipURL.path) else {
                throw LegacyImportError.missingClip(safeName)
            }
            sentences.append(DictationSentence(
                scriptID: String(format: "s%03d", ordinal),
                index: sentences.count + 1,
                text: item.text,
                start: item.start,
                end: item.end,
                clipFile: safeName
            ))
        }

        let sourceStem = (manifest.source as NSString).deletingPathExtension
        let genericTitle = looksLikeOpaqueIdentifier(sourceStem)
            ? "Material importado · \(sentences.count) frases"
            : "\(sourceStem) · \(sentences.count) frases"
        return AudioProject(
            title: titleOverride ?? genericTitle,
            origin: .legacyReadOnly,
            phase: .ready,
            sourceFileName: manifest.source,
            clipBasePath: directory.path,
            legacySourceRoot: directory.path,
            language: manifest.language ?? "es",
            modelLabel: "Resultados de Whisper existentes",
            sentences: sentences,
            currentSentenceIndex: 0,
            createdAt: now,
            lastOpenedAt: now,
            processedAt: now
        )
    }

    private static func looksLikeOpaqueIdentifier(_ value: String) -> Bool {
        if value.count > 32 { return true }
        return value.range(of: #"^[0-9a-fA-F-]{20,}$"#, options: .regularExpression) != nil
    }
}
