import Foundation
import DictationCore

struct PipelineStageUpdate: Equatable {
    let stage: String
    let message: String
    let fraction: Double?
}

enum LocalEnvironment {
    static func pythonURL() -> URL? {
        if let override = ProcessInfo.processInfo.environment["ZJT_PYTHON"] {
            let url = URL(fileURLWithPath: override)
            if FileManager.default.isExecutableFile(atPath: url.path) { return url }
        }
        let candidates = [
            "/opt/anaconda3/bin/python",
            "/opt/homebrew/bin/python3",
            "/usr/local/bin/python3"
        ]
        return candidates
            .map { URL(fileURLWithPath: $0) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    static func ffmpegURL() -> URL? {
        if let override = ProcessInfo.processInfo.environment["ZJT_FFMPEG"] {
            let url = URL(fileURLWithPath: override)
            if FileManager.default.isExecutableFile(atPath: url.path) { return url }
        }
        let candidates = [
            "/opt/homebrew/bin/ffmpeg",
            "/usr/local/bin/ffmpeg",
            "/usr/bin/ffmpeg"
        ]
        return candidates
            .map { URL(fileURLWithPath: $0) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    static func scriptsDirectory() -> URL? {
        if let override = ProcessInfo.processInfo.environment["ZJT_SCRIPTS"] {
            let url = URL(fileURLWithPath: override, isDirectory: true)
            if FileManager.default.fileExists(atPath: url.appendingPathComponent("dictation_pipeline.py").path) {
                return url
            }
        }
        if let resources = Bundle.main.resourceURL {
            let bundled = resources.appendingPathComponent("Scripts", isDirectory: true)
            if FileManager.default.fileExists(atPath: bundled.appendingPathComponent("dictation_pipeline.py").path) {
                return bundled
            }
        }
        // Development fallback for `swift run`.
        var sourceDirectory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        sourceDirectory.deleteLastPathComponent()
        sourceDirectory.deleteLastPathComponent()
        let development = sourceDirectory.appendingPathComponent("Scripts", isDirectory: true)
        if FileManager.default.fileExists(atPath: development.appendingPathComponent("dictation_pipeline.py").path) {
            return development
        }
        return nil
    }
}

enum LocalPipelineError: LocalizedError {
    case missingPython
    case missingFFmpeg
    case missingScripts
    case launchFailed(String)
    case failed(exitCode: Int32, message: String)
    case missingOutput

    var errorDescription: String? {
        switch self {
        case .missingPython:
            return "No se encontró el entorno local de Python (se necesita /opt/anaconda3/bin/python con openai-whisper)."
        case .missingFFmpeg:
            return "No se encontró FFmpeg. Instálalo y vuelve a intentarlo."
        case .missingScripts:
            return "Faltan los scripts de transcripción local en la app. Recompila la App."
        case .launchFailed(let message):
            return "No se pudo iniciar el proceso de transcripción local: \(message)"
        case .failed(_, let message):
            return message
        case .missingOutput:
            return "El proceso de transcripción terminó sin generar caché."
        }
    }
}

@MainActor
final class LocalPipelineRunner {
    private var process: Process?
    private var cancelRequested = false

    func cancel() {
        cancelRequested = true
        if process?.isRunning == true {
            process?.terminate()
        }
    }

    func run(
        audioURL: URL,
        outputURL: URL,
        onUpdate: @escaping (PipelineStageUpdate) -> Void
    ) async throws {
        guard let python = LocalEnvironment.pythonURL() else {
            throw LocalPipelineError.missingPython
        }
        guard let ffmpeg = LocalEnvironment.ffmpegURL() else {
            throw LocalPipelineError.missingFFmpeg
        }
        guard let scripts = LocalEnvironment.scriptsDirectory() else {
            throw LocalPipelineError.missingScripts
        }
        let script = scripts.appendingPathComponent("dictation_pipeline.py")
        guard FileManager.default.fileExists(atPath: script.path) else {
            throw LocalPipelineError.missingScripts
        }

        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ZJT-asr-\(UUID().uuidString)", isDirectory: true)
        let stdoutURL = tempDirectory.appendingPathComponent("stdout.log")
        let stderrURL = tempDirectory.appendingPathComponent("stderr.log")
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        FileManager.default.createFile(atPath: stdoutURL.path, contents: nil)
        FileManager.default.createFile(atPath: stderrURL.path, contents: nil)

        let stdoutWriter = try FileHandle(forWritingTo: stdoutURL)
        let stderrWriter = try FileHandle(forWritingTo: stderrURL)

        let process = Process()
        process.executableURL = python
        process.arguments = [
            "-B",
            script.path,
            "--audio", audioURL.path,
            "--output", outputURL.path,
            "--model", "small",
            "--language", "es",
            "--device", "cpu"
        ]
        process.currentDirectoryURL = scripts
        var environment = ProcessInfo.processInfo.environment
        environment["PYTHONUNBUFFERED"] = "1"
        environment["PYTHONIOENCODING"] = "utf-8"
        // The scripts live inside the signed app bundle. Never let Python
        // create __pycache__ there, which would modify sealed resources.
        environment["PYTHONDONTWRITEBYTECODE"] = "1"
        environment["PYTHONPYCACHEPREFIX"] = tempDirectory
            .appendingPathComponent("pycache", isDirectory: true).path
        let pathParts = [
            ffmpeg.deletingLastPathComponent().path,
            python.deletingLastPathComponent().path,
            "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"
        ]
        environment["PATH"] = Array(NSOrderedSet(array: pathParts)).compactMap { $0 as? String }.joined(separator: ":")
        process.environment = environment
        process.standardOutput = stdoutWriter
        process.standardError = stderrWriter
        process.standardInput = FileHandle.nullDevice
        self.process = process

        do {
            try process.run()
        } catch {
            try? stdoutWriter.close()
            try? stderrWriter.close()
            self.process = nil
            throw LocalPipelineError.launchFailed(error.localizedDescription)
        }
        try? stdoutWriter.close()
        try? stderrWriter.close()

        var outputTail = FileTail(url: stdoutURL)
        var errorTail = FileTail(url: stderrURL)
        var lastError: String?

        while process.isRunning {
            if Task.isCancelled {
                cancelRequested = true
                process.terminate()
            }
            for line in outputTail.readNewLines() {
                guard let data = line.data(using: .utf8),
                      let event = try? JSONDecoder().decode(PipelineEvent.self, from: data)
                else { continue }
                if event.stage == "error" {
                    lastError = event.message
                }
                onUpdate(PipelineStageUpdate(
                    stage: event.stage,
                    message: event.message,
                    fraction: event.progress
                ))
            }
            _ = errorTail.readNewLines()
            try? await Task.sleep(nanoseconds: 140_000_000)
        }

        process.waitUntilExit()
        for line in outputTail.readNewLines() {
            guard let data = line.data(using: .utf8),
                  let event = try? JSONDecoder().decode(PipelineEvent.self, from: data)
            else { continue }
            if event.stage == "error" { lastError = event.message }
            onUpdate(PipelineStageUpdate(
                stage: event.stage,
                message: event.message,
                fraction: event.progress
            ))
        }
        _ = errorTail.readNewLines()
        let stderrText = errorTail.readAll()
        self.process = nil

        if Task.isCancelled || cancelRequested {
            throw CancellationError()
        }
        guard process.terminationStatus == 0 else {
            let message = lastError
                ?? Self.significantErrorMessage(from: stderrText)
                ?? "El proceso local terminó (\(process.terminationStatus))."
            throw LocalPipelineError.failed(exitCode: process.terminationStatus, message: message)
        }
        guard FileManager.default.fileExists(atPath: outputURL.path) else {
            throw LocalPipelineError.missingOutput
        }
    }

    private static func significantErrorMessage(from stderr: String) -> String? {
        let lines = stderr
            .split(whereSeparator: \.isNewline)
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard let last = lines.last else { return nil }
        return String(last.prefix(600))
    }

    private struct PipelineEvent: Decodable {
        let stage: String
        let message: String
        let progress: Double?
    }
}

private struct FileTail {
    private let url: URL
    private var offset: UInt64 = 0
    private var lineBuffer = ""
    private var allText = ""

    init(url: URL) {
        self.url = url
    }

    mutating func readNewLines() -> [String] {
        let chunk = readNewData()
        guard !chunk.isEmpty else { return [] }
        lineBuffer += chunk
        var lines: [String] = []
        while let newline = lineBuffer.firstIndex(of: "\n") {
            let line = String(lineBuffer[..<newline])
            lineBuffer.removeSubrange(...newline)
            if !line.isEmpty { lines.append(line) }
        }
        return lines
    }

    mutating func readAll() -> String {
        // `readNewData()` already appends newly read text to `allText`.
        _ = readNewData()
        return allText
    }

    private mutating func readNewData() -> String {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? handle.close() }
        do {
            try handle.seek(toOffset: offset)
            guard let data = try handle.readToEnd() else { return "" }
            offset += UInt64(data.count)
            guard !data.isEmpty else { return "" }
            let text = String(decoding: data, as: UTF8.self)
            allText += text
            if allText.count > 24_000 {
                allText = String(allText.suffix(24_000))
            }
            return text
        } catch {
            return ""
        }
    }
}
