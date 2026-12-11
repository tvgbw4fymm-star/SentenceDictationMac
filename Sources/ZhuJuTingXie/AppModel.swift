import Foundation
import AppKit
import SwiftUI
import UniformTypeIdentifiers
import DictationCore

struct AppAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var library: LibraryData
    @Published private(set) var statisticsStartDate: Date
    @Published private(set) var liveProcessing: [UUID: PipelineStageUpdate] = [:]
    @Published private(set) var keychainHasKey = false
    @Published var showSettings = false
    @Published var mainTab: MainTab = .overview
    @Published var alert: AppAlert?

    let paths: AppPaths
    private let repository: LibraryRepository
    private let keychain: KeychainStore
    private let deepSeekClient: DeepSeekClient

    private var saveTask: Task<Void, Never>?
    private var processingTasks: [UUID: Task<Void, Never>] = [:]
    private var processingRunners: [UUID: LocalPipelineRunner] = [:]
    private var cloudTasks: [UUID: Task<Void, Never>] = [:]
    private var lastSaveFailure: String?

    private static let knownLegacyURL = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent("Documents/Codex/2026-12-10/new-chat/a08c0fe0_sentences_v2", isDirectory: true)
    private static let supportedExtensions = Set(["mp3", "m4a", "wav"])
    private static let cloudBatchSize = 24
    private static let statisticsStartDefaultsKey = "statisticsStartDate"

    init(
        paths: AppPaths = .applicationSupport,
        keychain: KeychainStore = KeychainStore(),
        deepSeekClient: DeepSeekClient = DeepSeekClient()
    ) {
        self.paths = paths
        self.repository = LibraryRepository(paths: paths)
        self.keychain = keychain
        self.deepSeekClient = deepSeekClient

        let defaults = UserDefaults.standard
        let statisticsStartDate: Date
        if let saved = defaults.object(forKey: Self.statisticsStartDefaultsKey) as? Date {
            statisticsStartDate = saved
        } else {
            statisticsStartDate = Date()
            defaults.set(statisticsStartDate, forKey: Self.statisticsStartDefaultsKey)
        }
        self.statisticsStartDate = statisticsStartDate

        var pendingAlert: AppAlert?
        var data = LibraryData()
        do {
            let result = try repository.loadRecoveringCorruption()
            if let loaded = result.data {
                data = loaded
            }
            if let corruptFile = result.quarantinedCorruptFile {
                pendingAlert = AppAlert(
                    title: "Los datos locales necesitan recuperación",
                    message: "El archivo de datos tiene un formato incorrecto. Se conservó como \(corruptFile.lastPathComponent) y se creó un registro vacío. Los archivos originales no se modificaron."
                )
            }
        } catch {
            pendingAlert = AppAlert(
                title: "No se pudieron leer los datos locales",
                message: error.localizedDescription
            )
        }

        data.markInterruptedProcessesAsFailed()

        if !data.hasBootstrappedLegacy,
           FileManager.default.fileExists(
               atPath: Self.knownLegacyURL.appendingPathComponent("sentences.json").path
           ) {
            let alreadyImported = data.projects.contains {
                $0.legacySourceRoot == Self.knownLegacyURL.path
            }
            if alreadyImported {
                data.hasBootstrappedLegacy = true
            } else {
                do {
                    var project = try LegacyResultImporter.makeProject(
                        root: Self.knownLegacyURL,
                        titleOverride: "Material español existente · solo lectura"
                    )
                    project.title = "Material español existente · \(project.sentences.count) frases"
                    data.projects.insert(project, at: 0)
                    data.selectedProjectID = project.id
                    data.hasBootstrappedLegacy = true
                } catch {
                    pendingAlert = AppAlert(
                        title: "No se pudo cargar el material existente",
                        message: "\(error.localizedDescription)\n\nLa carpeta original permanece en solo lectura y no se modificó."
                    )
                }
            }
        }

        if data.selectedProjectID == nil || data.project(id: data.selectedProjectID!) == nil {
            data.selectedProjectID = data.orderedProjects.first?.id
        }

        self.library = data
        // Metadata-only: do not decrypt the API key during launch.
        self.keychainHasKey = keychain.hasKey
        self.alert = pendingAlert

        // Persist interrupted-state cleanup and first-run bootstrap. This never
        // writes to the legacy source directory.
        if !data.projects.isEmpty || data.hasBootstrappedLegacy || pendingAlert != nil {
            try? repository.save(data)
        }
    }

    deinit {
        saveTask?.cancel()
    }

    // MARK: - Public snapshots

    var projects: [AudioProject] { library.orderedProjects }
    var selectedProject: AudioProject? { library.selectedProject }
    var selectedProjectID: UUID? { library.selectedProjectID }
    var cloudReviewEnabled: Bool { library.preferences.cloudReviewEnabled }
    var appearance: AppAppearance { library.preferences.appearance }
    var dataDirectory: URL { paths.root }

    func project(id: UUID) -> AudioProject? {
        library.project(id: id)
    }

    func liveStage(for projectID: UUID) -> PipelineStageUpdate? {
        liveProcessing[projectID]
    }

    func draftBinding(projectID: UUID, sentenceID: UUID) -> Binding<String> {
        Binding(
            get: { [weak self] in
                self?.project(id: projectID)?
                    .sentences.first(where: { $0.id == sentenceID })?.draft ?? ""
            },
            set: { [weak self] value in
                self?.updateDraft(projectID: projectID, sentenceID: sentenceID, text: value)
            }
        )
    }

    // MARK: - Persistence

    func flushSave() {
        saveTask?.cancel()
        saveTask = nil
        do {
            try repository.save(library)
            lastSaveFailure = nil
        } catch {
            reportSaveFailure(error)
        }
    }

    /// Called synchronously as the app terminates. Terminates local child
    /// processes so ASR cannot keep running orphaned after the window closes.
    func prepareForTermination() {
        for runner in processingRunners.values {
            runner.cancel()
        }
        for task in processingTasks.values {
            task.cancel()
        }
        for task in cloudTasks.values {
            task.cancel()
        }
        flushSave()
    }

    private func scheduleSave() {
        saveTask?.cancel()
        let snapshot = library
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 260_000_000)
            guard !Task.isCancelled, let self else { return }
            do {
                try self.repository.save(snapshot)
                self.lastSaveFailure = nil
            } catch {
                self.reportSaveFailure(error)
            }
        }
    }

    private func reportSaveFailure(_ error: Error) {
        let message = "No se pudo guardar el progreso local: \(error.localizedDescription)"
        guard lastSaveFailure != message else { return }
        lastSaveFailure = message
        alert = AppAlert(title: "Error al guardar en local", message: message)
    }

    private func persistNow() {
        saveTask?.cancel()
        saveTask = nil
        do {
            try repository.save(library)
            lastSaveFailure = nil
        } catch {
            reportSaveFailure(error)
        }
    }

    private func mutateProject(
        _ id: UUID,
        persist: Bool = false,
        _ body: (inout AudioProject) -> Void
    ) {
        guard let index = library.projects.firstIndex(where: { $0.id == id }) else { return }
        var project = library.projects[index]
        body(&project)
        library.projects[index] = project
        if persist {
            persistNow()
        } else {
            scheduleSave()
        }
    }

    // MARK: - Navigation and practice

    func selectProject(_ id: UUID) {
        guard library.project(id: id) != nil else { return }
        saveTask?.cancel()
        guard let index = library.projects.firstIndex(where: { $0.id == id }) else { return }
        library.projects[index].lastOpenedAt = Date()
        library.selectedProjectID = id
        mainTab = .dictation
        showSettings = false
        persistNow()
    }

    func openSettings() {
        saveTask?.cancel()
        persistNow()
        showSettings = true
    }

    func moveToPreviousSentence() {
        guard let project = selectedProject else { return }
        saveTask?.cancel()
        mutateProject(project.id, persist: true) {
            $0.moveToPreviousSentence()
            $0.lastOpenedAt = Date()
        }
    }

    func moveToNextSentence() {
        guard let project = selectedProject else { return }
        saveTask?.cancel()
        mutateProject(project.id, persist: true) {
            $0.moveToNextSentence()
            $0.lastOpenedAt = Date()
        }
    }

    func moveToProject(id: UUID) {
        selectProject(id)
    }

    func updateDraft(projectID: UUID, sentenceID: UUID, text: String) {
        guard let project = project(id: projectID),
              let sentence = project.sentences.first(where: { $0.id == sentenceID }),
              sentence.draft != text
        else { return }
        mutateProject(projectID) { project in
            project.updateDraft(text, sentenceID: sentenceID)
        }
    }

    /// Explicit user action after an ID-validated cloud suggestion. The local
    /// original ASR text remains available and can be restored.
    func adoptCloudTextSuggestion(projectID: UUID, suggestionID: UUID) {
        guard let project = project(id: projectID),
              let suggestion = project.cloudReview.suggestions.first(where: { $0.id == suggestionID }),
              suggestion.correctedText != nil,
              suggestion.splitAfterUnitID == nil
        else { return }
        mutateProject(projectID, persist: true) { project in
            project.adoptCloudTextSuggestion(suggestion)
        }
    }

    func restoreOriginalReference(projectID: UUID, sentenceID: UUID) {
        mutateProject(projectID, persist: true) { project in
            guard let index = project.sentences.firstIndex(where: { $0.id == sentenceID }) else { return }
            project.sentences[index].text = project.sentences[index].originalText
        }
    }

    @discardableResult
    func submitCurrentSentence(projectID: UUID) -> SubmissionRecord? {
        guard let project = project(id: projectID),
              project.phase == .ready,
              let sentence = project.currentSentence
        else { return nil }
        let userText = sentence.draft
        guard !userText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }

        var created: SubmissionRecord?
        mutateProject(projectID, persist: true) { project in
            created = project.submit(userText: userText, for: sentence.id)
            project.lastOpenedAt = Date()
        }
        return created
    }

    // MARK: - Project file management

    @discardableResult
    func renameProject(id: UUID, to newTitle: String) -> Bool {
        guard library.renameProject(id: id, to: newTitle) else {
            alert = AppAlert(
                title: "No se pudo renombrar",
                message: "El nombre no puede estar vacío ni superar los 120 caracteres. El archivo original no se mueve ni se renombra."
            )
            return false
        }
        persistNow()
        return true
    }

    /// Deletes only the app-owned record, audio copy and caches. Original files
    /// chosen by the user and external legacy directories are never removed.
    func deleteProject(id: UUID) {
        guard let project = project(id: id) else { return }
        guard project.phase != .processing else {
            alert = AppAlert(
                title: "Procesando; no se puede eliminar todavía",
                message: "Cancela el procesamiento local o espera a que termine antes de eliminar «\(project.title)»."
            )
            return
        }

        cloudTasks[id]?.cancel()
        cloudTasks[id] = nil
        processingTasks[id]?.cancel()
        processingTasks[id] = nil
        processingRunners[id]?.cancel()
        processingRunners[id] = nil
        liveProcessing[id] = nil

        guard library.removeProject(id: id) else { return }
        persistNow()

        // This directory is entirely app-owned. External source files and legacy
        // read-only clip directories live outside AppPaths and are not touched.
        let projectDirectory = paths.projectDirectory(for: id)
        if FileManager.default.fileExists(atPath: projectDirectory.path) {
            do {
                try FileManager.default.removeItem(at: projectDirectory)
            } catch {
                alert = AppAlert(
                    title: "Registro eliminado, pero la caché no se limpió del todo",
                    message: "El registro de dictado se eliminó de la app, pero no se pudo borrar la carpeta de caché local: \(projectDirectory.path)\n\nEl archivo de audio original no se eliminó."
                )
            }
        }
    }

    // MARK: - Import entry points

    func promptForAudioImport() {
        let panel = NSOpenPanel()
        panel.title = "Importar audio de dictado"
        panel.message = "Compatible con MP3, M4A y WAV. El audio se procesa solo en este Mac."
        panel.prompt = "Importar"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = ["mp3", "m4a", "wav"].compactMap {
            UTType(filenameExtension: $0)
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                self?.importAudio(from: url)
            }
        }
    }

    func promptForExistingResultsImport() {
        let panel = NSOpenPanel()
        panel.title = "Cargar carpeta de resultados existentes"
        panel.message = "Selecciona una carpeta con sentences.json y sentence_XXX.wav. La carpeta original es de solo lectura."
        panel.prompt = "Cargar en solo lectura"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                self?.importExistingResults(from: url)
            }
        }
    }

    func importAudio(from url: URL) {
        let ext = url.pathExtension.lowercased()
        guard Self.supportedExtensions.contains(ext) else {
            alert = AppAlert(title: "Formato de audio no compatible", message: "Elige un archivo MP3, M4A o WAV.")
            return
        }
        guard !url.hasDirectoryPath else {
            alert = AppAlert(title: "Selecciona un archivo de audio", message: "La ruta no es un archivo de audio.")
            return
        }

        let id = UUID()
        let projectDirectory = paths.projectDirectory(for: id)
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() }
        }

        do {
            try FileManager.default.createDirectory(at: projectDirectory, withIntermediateDirectories: true)
            let destination = projectDirectory.appendingPathComponent("source.\(ext)")
            try FileManager.default.copyItem(at: url, to: destination)
            let attributes = try FileManager.default.attributesOfItem(atPath: destination.path)
            if let size = attributes[.size] as? NSNumber, size.intValue == 0 {
                throw ImportError.emptyFile
            }

            let title = Self.displayTitle(for: url)
            let project = AudioProject(
                id: id,
                title: title,
                origin: .importedAudio,
                phase: .processing,
                sourceFileName: url.lastPathComponent,
                sourcePath: destination.path,
                language: "es",
                modelLabel: "Whisper small · local",
                sentences: [],
                currentSentenceIndex: 0,
                createdAt: Date(),
                lastOpenedAt: Date()
            )
            library.projects.insert(project, at: 0)
            library.selectedProjectID = id
            mainTab = .dictation
            showSettings = false
            liveProcessing[id] = PipelineStageUpdate(
                stage: "preparing",
                message: "Audio copiado al almacenamiento local. Preparando el procesamiento…",
                fraction: 0
            )
            persistNow()
            startProcessing(projectID: id)
        } catch {
            try? FileManager.default.removeItem(at: projectDirectory)
            alert = AppAlert(
                title: "Error al importar",
                message: "\(error.localizedDescription)\n\nEl archivo original no se modificó."
            )
        }
    }

    func importExistingResults(from url: URL) {
        let root = url.standardizedFileURL
        if let existing = library.projects.first(where: { $0.legacySourceRoot == root.path }) {
            selectProject(existing.id)
            return
        }
        do {
            var project = try LegacyResultImporter.makeProject(root: root)
            if project.title.hasPrefix("Material importado") {
                project.title = "Material importado · \(project.sentences.count) frases"
            }
            library.projects.insert(project, at: 0)
            library.selectedProjectID = project.id
            mainTab = .dictation
            showSettings = false
            persistNow()
        } catch {
            alert = AppAlert(
                title: "No se pudieron cargar los resultados existentes",
                message: "\(error.localizedDescription)\n\nLa carpeta original no se modificó."
            )
        }
    }

    // MARK: - Local processing

    func cancelProcessing(projectID: UUID) {
        guard let project = project(id: projectID), project.phase == .processing else { return }
        processingRunners[projectID]?.cancel()
        processingTasks[projectID]?.cancel()
        liveProcessing[projectID] = PipelineStageUpdate(
            stage: "cancelling",
            message: "Cancelando el procesamiento local…",
            fraction: nil
        )
    }

    func retryProcessing(projectID: UUID) {
        guard let project = project(id: projectID),
              project.phase == .failed || project.phase == .cancelled,
              let sourcePath = project.sourcePath,
              FileManager.default.fileExists(atPath: sourcePath)
        else {
            alert = AppAlert(title: "No se puede reintentar", message: "La copia de audio local no existe. Vuelve a importarlo.")
            return
        }
        mutateProject(projectID, persist: true) {
            $0.phase = .processing
            $0.errorMessage = nil
        }
        startProcessing(projectID: projectID)
    }

    private func startProcessing(projectID: UUID) {
        guard processingTasks[projectID] == nil,
              let project = project(id: projectID),
              let sourcePath = project.sourcePath
        else { return }
        let sourceURL = URL(fileURLWithPath: sourcePath)
        let transcriptURL = paths.transcriptFile(for: projectID)
        let runner = LocalPipelineRunner()
        processingRunners[projectID] = runner
        liveProcessing[projectID] = PipelineStageUpdate(
            stage: "preparing",
            message: "Preparando el reconocimiento de voz local y la alineación…",
            fraction: 0.01
        )

        let task = Task { [weak self] in
            guard let self else { return }
            await self.runProcessing(
                projectID: projectID,
                sourceURL: sourceURL,
                transcriptURL: transcriptURL,
                runner: runner
            )
        }
        processingTasks[projectID] = task
    }

    private func runProcessing(
        projectID: UUID,
        sourceURL: URL,
        transcriptURL: URL,
        runner: LocalPipelineRunner
    ) async {
        defer {
            processingTasks[projectID] = nil
            processingRunners[projectID] = nil
        }

        if FileManager.default.fileExists(atPath: transcriptURL.path) {
            do {
                try finishLocalProcessing(projectID: projectID, transcriptURL: transcriptURL)
                liveProcessing[projectID] = nil
                return
            } catch {
                // A corrupt/incomplete app-owned cache is safe to regenerate.
                try? FileManager.default.removeItem(at: transcriptURL)
            }
        }

        do {
            try await runner.run(audioURL: sourceURL, outputURL: transcriptURL) { [weak self] update in
                guard let self else { return }
                if self.project(id: projectID)?.phase == .processing {
                    self.liveProcessing[projectID] = update
                }
            }
            if Task.isCancelled { throw CancellationError() }
            try finishLocalProcessing(projectID: projectID, transcriptURL: transcriptURL)
            liveProcessing[projectID] = nil
        } catch is CancellationError {
            liveProcessing[projectID] = nil
            mutateProject(projectID, persist: true) {
                $0.phase = .cancelled
                $0.errorMessage = "Procesamiento cancelado. Puedes reintentar cuando quieras; se reutilizará la caché de transcripción."
            }
        } catch {
            liveProcessing[projectID] = nil
            mutateProject(projectID, persist: true) {
                $0.phase = .failed
                $0.errorMessage = error.localizedDescription
            }
        }
    }

    private func finishLocalProcessing(projectID: UUID, transcriptURL: URL) throws {
        let transcription = try LocalTranscriptionFile.load(from: transcriptURL)
        let sentences = try transcription.makeSentences()
        mutateProject(projectID, persist: true) { project in
            project.sentences = sentences
            project.language = transcription.language ?? "es"
            project.modelLabel = "Whisper \(transcription.model ?? "small") · local"
            project.currentSentenceIndex = 0
            project.phase = .ready
            project.errorMessage = nil
            project.processedAt = Date()
            project.lastOpenedAt = Date()
            project.cloudReview = CloudReviewState(phase: .notRequested)
        }
        startCloudReviewIfNeeded(projectID: projectID)
    }

    // MARK: - Optional cloud text review

    func setCloudReviewEnabled(_ enabled: Bool) {
        guard library.preferences.cloudReviewEnabled != enabled else { return }
        library.preferences.cloudReviewEnabled = enabled
        if !enabled {
            for (_, task) in cloudTasks {
                task.cancel()
            }
            cloudTasks.removeAll()
            for index in library.projects.indices where library.projects[index].cloudReview.phase == .running {
                library.projects[index].cloudReview.phase = .skippedDisabled
                library.projects[index].cloudReview.message = "La revisión de texto en la nube está desactivada."
            }
        }
        persistNow()
    }

    func setAppearance(_ appearance: AppAppearance) {
        library.preferences.appearance = appearance
        persistNow()
    }

    @discardableResult
    func saveAPIKey(_ rawKey: String) -> Bool {
        guard !rawKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        do {
            try keychain.save(rawKey)
            keychainHasKey = true
            return true
        } catch {
            alert = AppAlert(title: "No se pudo guardar la clave", message: error.localizedDescription)
            return false
        }
    }

    @discardableResult
    func deleteAPIKey() -> Bool {
        do {
            try keychain.delete()
            keychainHasKey = false
            return true
        } catch {
            alert = AppAlert(title: "No se pudo eliminar la clave", message: error.localizedDescription)
            return false
        }
    }

    private func startCloudReviewIfNeeded(projectID: UUID) {
        guard let project = project(id: projectID),
              project.phase == .ready,
              !project.sentences.isEmpty
        else { return }

        guard library.preferences.cloudReviewEnabled else {
            mutateProject(projectID, persist: true) {
                $0.cloudReview = CloudReviewState(phase: .skippedDisabled)
            }
            return
        }

        let key: String?
        do {
            key = try keychain.readKey()
        } catch {
            mutateProject(projectID, persist: true) {
                $0.cloudReview = CloudReviewState(
                    phase: .failed,
                    message: "No se pudo leer la clave del llavero local; el dictado local no se ve afectado."
                )
            }
            return
        }
        guard let key, !key.isEmpty else {
            mutateProject(projectID, persist: true) {
                $0.cloudReview = CloudReviewState(
                    phase: .skippedNoKey,
                    message: "No hay clave de DeepSeek configurada; se usa solo la transcripción local."
                )
            }
            return
        }

        let cloudSentences = project.sentences.compactMap { sentence -> CloudReviewSentence? in
            guard !sentence.units.isEmpty else { return nil }
            return CloudReviewSentence(id: sentence.scriptID, text: sentence.text, units: sentence.units)
        }
        guard !cloudSentences.isEmpty else {
            mutateProject(projectID, persist: true) {
                $0.cloudReview = CloudReviewState(
                    phase: .completed,
                    message: "No hay datos a nivel de palabra para anclar la revisión en la nube; se mantiene el resultado local."
                )
            }
            return
        }

        mutateProject(projectID, persist: true) {
            $0.cloudReview = CloudReviewState(
                phase: .running,
                message: "Revisando la transcripción local en segundo plano, sin subir el audio…"
            )
        }

        let task = Task { [weak self] in
            guard let self else { return }
            await self.runCloudReview(projectID: projectID, sentences: cloudSentences, key: key)
        }
        cloudTasks[projectID] = task
    }

    private func runCloudReview(
        projectID: UUID,
        sentences: [CloudReviewSentence],
        key: String
    ) async {
        defer { cloudTasks[projectID] = nil }
        var suggestions: [CloudSuggestion] = []
        var rejectedCount = 0
        var seenSentenceIDs = Set<String>()

        do {
            var start = 0
            var batchIndex = 0
            let batchCount = Int(ceil(Double(sentences.count) / Double(Self.cloudBatchSize)))
            while start < sentences.count {
                try Task.checkCancellation()
                let end = min(start + Self.cloudBatchSize, sentences.count)
                let batch = Array(sentences[start..<end])
                batchIndex += 1
                mutateProject(projectID) { project in
                    guard project.cloudReview.phase == .running else { return }
                    project.cloudReview.message = "Revisando el lote \(batchIndex)/\(batchCount) de la transcripción en segundo plano…"
                }
                let result = try await deepSeekClient.review(sentences: batch, apiKey: key)
                for suggestion in result.suggestions where seenSentenceIDs.insert(suggestion.sentenceScriptID).inserted {
                    suggestions.append(suggestion)
                }
                rejectedCount += result.rejectedCount
                start = end
            }

            let message: String
            if suggestions.isEmpty {
                message = rejectedCount > 0
                    ? "No se aceptaron sugerencias; se descartaron \(rejectedCount) por no superar la validación de ID."
                    : "Revisión en la nube completada; no se proponen cambios."
            } else {
                message = rejectedCount > 0
                    ? "Se validaron \(suggestions.count) sugerencias; \(rejectedCount) se rechazaron por la validación de ID. La transcripción local original no cambió."
                    : "Se validaron \(suggestions.count) sugerencias. La transcripción local original no cambió."
            }
            mutateProject(projectID, persist: true) { project in
                guard project.cloudReview.phase == .running else { return }
                project.cloudReview = CloudReviewState(
                    phase: .completed,
                    message: message,
                    suggestions: suggestions,
                    reviewedAt: Date()
                )
            }
        } catch is CancellationError {
            mutateProject(projectID, persist: true) { project in
                guard project.cloudReview.phase == .running else { return }
                project.cloudReview.phase = .skippedDisabled
                project.cloudReview.message = "Revisión en la nube cancelada; el dictado local no se ve afectado."
            }
        } catch {
            mutateProject(projectID, persist: true) { project in
                guard project.cloudReview.phase == .running else { return }
                project.cloudReview.phase = .failed
                project.cloudReview.message = "Falló la revisión en la nube; se conservó la transcripción local: \(error.localizedDescription)"
            }
        }
    }

    // MARK: - Helpers

    func revealDataDirectory() {
        NSApp.activate(ignoringOtherApps: true)
        NSWorkspace.shared.activateFileViewerSelecting([paths.root])
    }

    private static func displayTitle(for url: URL) -> String {
        let raw = url.deletingPathExtension().lastPathComponent
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let visible = raw.isEmpty ? "Audio sin título" : raw
        if visible.count > 72 {
            return String(visible.prefix(72))
        }
        return visible
    }

    private enum ImportError: LocalizedError {
        case emptyFile

        var errorDescription: String? {
            switch self {
            case .emptyFile: "El archivo de audio está vacío."
            }
        }
    }
}
