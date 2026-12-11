import Foundation

public struct AppPaths: Sendable {
    public let root: URL
    public let libraryFile: URL
    public let projectsDirectory: URL

    public init(root: URL) {
        self.root = root.standardizedFileURL
        self.libraryFile = root.standardizedFileURL.appendingPathComponent("library.json")
        self.projectsDirectory = root.standardizedFileURL.appendingPathComponent("Projects", isDirectory: true)
    }

    public static var applicationSupport: AppPaths {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return AppPaths(root: base.appendingPathComponent("com.kda.ZhuJuTingXie", isDirectory: true))
    }

    public func projectDirectory(for id: UUID) -> URL {
        projectsDirectory.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    public func transcriptFile(for id: UUID) -> URL {
        projectDirectory(for: id).appendingPathComponent("transcription.json")
    }

    public func createDirectories() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: projectsDirectory, withIntermediateDirectories: true)
    }
}

public struct LibraryLoadResult {
    public let data: LibraryData?
    public let quarantinedCorruptFile: URL?

    public init(data: LibraryData?, quarantinedCorruptFile: URL? = nil) {
        self.data = data
        self.quarantinedCorruptFile = quarantinedCorruptFile
    }
}

public final class LibraryRepository {
    public let paths: AppPaths
    private let fileManager: FileManager
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(paths: AppPaths, fileManager: FileManager = .default) {
        self.paths = paths
        self.fileManager = fileManager
        self.encoder = JSONEncoder()
        self.encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.encoder.dateEncodingStrategy = .iso8601
        self.decoder = JSONDecoder()
        self.decoder.dateDecodingStrategy = .iso8601
    }

    /// Loads local data. A malformed file is preserved under a timestamped name
    /// rather than silently overwritten, so it can be inspected or recovered.
    public func loadRecoveringCorruption(now: Date = Date()) throws -> LibraryLoadResult {
        try paths.createDirectories()
        guard fileManager.fileExists(atPath: paths.libraryFile.path) else {
            return LibraryLoadResult(data: nil)
        }
        do {
            let data = try Data(contentsOf: paths.libraryFile)
            return LibraryLoadResult(data: try decoder.decode(LibraryData.self, from: data))
        } catch {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withDashSeparatorInDate, .withColonSeparatorInTime]
            let stamp = formatter.string(from: now).replacingOccurrences(of: ":", with: "-")
            let quarantine = paths.root.appendingPathComponent("library.corrupt-\(stamp).json")
            if fileManager.fileExists(atPath: quarantine.path) {
                try? fileManager.removeItem(at: quarantine)
            }
            try? fileManager.moveItem(at: paths.libraryFile, to: quarantine)
            return LibraryLoadResult(data: nil, quarantinedCorruptFile: quarantine)
        }
    }

    public func save(_ library: LibraryData) throws {
        try paths.createDirectories()
        let data = try encoder.encode(library)
        try data.write(to: paths.libraryFile, options: .atomic)
    }
}
