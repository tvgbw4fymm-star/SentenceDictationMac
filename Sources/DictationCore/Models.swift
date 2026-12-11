import Foundation

// MARK: - Enumerations

public enum ProjectOrigin: String, Codable, Sendable {
    /// Audio imported inside the app. Its local copy lives in the app data directory.
    case importedAudio

    /// A pre-existing sentence export directory. The source directory is never written.
    case legacyReadOnly
}

public enum ProjectPhase: String, Codable, Sendable {
    case processing
    case ready
    case failed
    case cancelled
}

public enum CloudReviewPhase: String, Codable, Sendable {
    case notRequested
    case skippedDisabled
    case skippedNoKey
    case running
    case completed
    case failed
}

public enum AppAppearance: String, Codable, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    public var id: String { rawValue }
}

// MARK: - Sentence data

public struct AlignedUnit: Codable, Identifiable, Hashable, Sendable {
    /// Stable local ASR unit ID, for example `s012w003`.
    public let id: String
    public let text: String
    public let start: Double
    public let end: Double

    public init(id: String, text: String, start: Double, end: Double) {
        self.id = id
        self.text = text
        self.start = start
        self.end = end
    }
}

public struct SubmissionRecord: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let submittedAt: Date
    public let userText: String
    /// Snapshot of the reference used for this comparison.
    public let referenceText: String
    public let accuracy: Double
    public let isExact: Bool
    public let wordDistance: Int

    public init(
        id: UUID = UUID(),
        submittedAt: Date = Date(),
        userText: String,
        referenceText: String,
        accuracy: Double,
        isExact: Bool,
        wordDistance: Int
    ) {
        self.id = id
        self.submittedAt = submittedAt
        self.userText = userText
        self.referenceText = referenceText
        self.accuracy = accuracy
        self.isExact = isExact
        self.wordDistance = wordDistance
    }
}

public struct DictationSentence: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var scriptID: String
    /// One-based ordinal for display.
    public var index: Int
    public var text: String
    /// The untouched local ASR text. Cloud suggestions never replace this.
    public var originalText: String
    public var start: Double
    public var end: Double
    /// Relative filename inside a legacy sentence export, if any.
    public var clipFile: String?
    public var units: [AlignedUnit]
    public var draft: String
    public var submissions: [SubmissionRecord]

    public init(
        id: UUID = UUID(),
        scriptID: String,
        index: Int,
        text: String,
        originalText: String? = nil,
        start: Double,
        end: Double,
        clipFile: String? = nil,
        units: [AlignedUnit] = [],
        draft: String = "",
        submissions: [SubmissionRecord] = []
    ) {
        self.id = id
        self.scriptID = scriptID
        self.index = index
        self.text = text
        self.originalText = originalText ?? text
        self.start = start
        self.end = end
        self.clipFile = clipFile
        self.units = units
        self.draft = draft
        self.submissions = submissions
    }

    public var latestSubmission: SubmissionRecord? { submissions.last }
    public var isSubmitted: Bool { !submissions.isEmpty }

    public var hasUnsubmittedChanges: Bool {
        guard let latest = latestSubmission else { return !draft.isEmpty }
        return draft != latest.userText
    }
}

// MARK: - Cloud review data

public struct CloudSuggestion: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let sentenceScriptID: String
    public let correctedText: String?
    public let splitAfterUnitID: String?
    public let usedUnitIDs: [String]
    public let note: String?
    public let receivedAt: Date

    public init(
        id: UUID = UUID(),
        sentenceScriptID: String,
        correctedText: String?,
        splitAfterUnitID: String?,
        usedUnitIDs: [String],
        note: String?,
        receivedAt: Date = Date()
    ) {
        self.id = id
        self.sentenceScriptID = sentenceScriptID
        self.correctedText = correctedText
        self.splitAfterUnitID = splitAfterUnitID
        self.usedUnitIDs = usedUnitIDs
        self.note = note
        self.receivedAt = receivedAt
    }
}

public struct CloudReviewState: Codable, Equatable, Sendable {
    public var phase: CloudReviewPhase
    public var message: String?
    public var suggestions: [CloudSuggestion]
    public var reviewedAt: Date?

    public init(
        phase: CloudReviewPhase = .notRequested,
        message: String? = nil,
        suggestions: [CloudSuggestion] = [],
        reviewedAt: Date? = nil
    ) {
        self.phase = phase
        self.message = message
        self.suggestions = suggestions
        self.reviewedAt = reviewedAt
    }

    public func suggestion(forSentenceScriptID id: String) -> CloudSuggestion? {
        suggestions.first { $0.sentenceScriptID == id }
    }
}

// MARK: - Project

public struct AudioProject: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public var origin: ProjectOrigin
    public var phase: ProjectPhase
    public var sourceFileName: String
    /// Imported audio is copied into the app data directory; this is that local copy.
    public var sourcePath: String?
    /// For legacy exports: the read-only directory containing sentence WAVs.
    public var clipBasePath: String?
    /// For legacy exports: the exact imported directory, used for de-duplication.
    public var legacySourceRoot: String?
    public var language: String
    public var modelLabel: String
    public var sentences: [DictationSentence]
    /// Zero-based index of the sentence currently being practised.
    public var currentSentenceIndex: Int
    public var createdAt: Date
    public var lastOpenedAt: Date
    public var processedAt: Date?
    public var errorMessage: String?
    public var cloudReview: CloudReviewState

    public init(
        id: UUID = UUID(),
        title: String,
        origin: ProjectOrigin,
        phase: ProjectPhase,
        sourceFileName: String,
        sourcePath: String? = nil,
        clipBasePath: String? = nil,
        legacySourceRoot: String? = nil,
        language: String = "es",
        modelLabel: String = "whisper-small",
        sentences: [DictationSentence] = [],
        currentSentenceIndex: Int = 0,
        createdAt: Date = Date(),
        lastOpenedAt: Date = Date(),
        processedAt: Date? = nil,
        errorMessage: String? = nil,
        cloudReview: CloudReviewState = CloudReviewState()
    ) {
        self.id = id
        self.title = title
        self.origin = origin
        self.phase = phase
        self.sourceFileName = sourceFileName
        self.sourcePath = sourcePath
        self.clipBasePath = clipBasePath
        self.legacySourceRoot = legacySourceRoot
        self.language = language
        self.modelLabel = modelLabel
        self.sentences = sentences
        self.currentSentenceIndex = currentSentenceIndex
        self.createdAt = createdAt
        self.lastOpenedAt = lastOpenedAt
        self.processedAt = processedAt
        self.errorMessage = errorMessage
        self.cloudReview = cloudReview
    }

    public var submittedCount: Int {
        sentences.reduce(into: 0) { result, sentence in
            if sentence.isSubmitted { result += 1 }
        }
    }

    public var progress: Double {
        guard !sentences.isEmpty else { return 0 }
        return Double(submittedCount) / Double(sentences.count)
    }

    public var currentSentence: DictationSentence? {
        guard sentences.indices.contains(currentSentenceIndex) else { return nil }
        return sentences[currentSentenceIndex]
    }

    public var isPracticeReady: Bool {
        phase == .ready && !sentences.isEmpty
    }

    public var originBadge: String {
        switch origin {
        case .legacyReadOnly: "Referencia local"
        case .importedAudio: "Importado en este Mac"
        }
    }

    public mutating func clampCurrentSentenceIndex() {
        guard !sentences.isEmpty else {
            currentSentenceIndex = 0
            return
        }
        currentSentenceIndex = min(max(0, currentSentenceIndex), sentences.count - 1)
    }

    /// Moves one sentence and leaves the previous sentence's draft intact.
    public mutating func moveToPreviousSentence() {
        guard !sentences.isEmpty else { return }
        currentSentenceIndex = max(0, currentSentenceIndex - 1)
    }

    public mutating func moveToNextSentence() {
        guard !sentences.isEmpty else { return }
        currentSentenceIndex = min(sentences.count - 1, currentSentenceIndex + 1)
    }

    public mutating func selectSentence(at index: Int) {
        guard sentences.indices.contains(index) else { return }
        currentSentenceIndex = index
    }

    public mutating func updateDraft(_ text: String, sentenceID: UUID) {
        guard let index = sentences.firstIndex(where: { $0.id == sentenceID }) else { return }
        sentences[index].draft = text
    }

    @discardableResult
    public mutating func submit(
        userText: String,
        for sentenceID: UUID,
        at date: Date = Date()
    ) -> SubmissionRecord? {
        guard let index = sentences.firstIndex(where: { $0.id == sentenceID }) else { return nil }
        let reference = sentences[index].text
        let comparison = AnswerComparator.compare(user: userText, reference: reference)
        let record = SubmissionRecord(
            submittedAt: date,
            userText: userText,
            referenceText: reference,
            accuracy: comparison.accuracy,
            isExact: comparison.isExact,
            wordDistance: comparison.wordDistance
        )
        sentences[index].submissions.append(record)
        return record
    }

    public mutating func adoptCloudTextSuggestion(_ suggestion: CloudSuggestion) {
        guard suggestion.splitAfterUnitID == nil,
              let corrected = suggestion.correctedText,
              let index = sentences.firstIndex(where: { $0.scriptID == suggestion.sentenceScriptID })
        else { return }
        sentences[index].text = corrected
    }
}

// MARK: - Library

public struct AppPreferences: Codable, Equatable, Sendable {
    public var cloudReviewEnabled: Bool
    public var appearance: AppAppearance

    public init(cloudReviewEnabled: Bool = false, appearance: AppAppearance = .system) {
        self.cloudReviewEnabled = cloudReviewEnabled
        self.appearance = appearance
    }
}

public struct LibraryData: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var projects: [AudioProject]
    public var selectedProjectID: UUID?
    public var hasBootstrappedLegacy: Bool
    public var preferences: AppPreferences

    public init(
        schemaVersion: Int = 1,
        projects: [AudioProject] = [],
        selectedProjectID: UUID? = nil,
        hasBootstrappedLegacy: Bool = false,
        preferences: AppPreferences = AppPreferences()
    ) {
        self.schemaVersion = schemaVersion
        self.projects = projects
        self.selectedProjectID = selectedProjectID
        self.hasBootstrappedLegacy = hasBootstrappedLegacy
        self.preferences = preferences
    }

    public var selectedProject: AudioProject? {
        guard let selectedProjectID else { return nil }
        return project(id: selectedProjectID)
    }

    public func project(id: UUID) -> AudioProject? {
        projects.first { $0.id == id }
    }

    public var orderedProjects: [AudioProject] {
        projects.sorted { $0.lastOpenedAt > $1.lastOpenedAt }
    }

    /// Renames only the app-visible project record. The original audio file and
    /// the app-local media copy are deliberately left untouched.
    @discardableResult
    public mutating func renameProject(id: UUID, to rawTitle: String) -> Bool {
        let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 120,
              let index = projects.firstIndex(where: { $0.id == id })
        else { return false }
        projects[index].title = trimmed
        return true
    }

    /// Removes a project record only. The caller is responsible for deleting the
    /// app-owned cache directory; original imported files and legacy directories
    /// must never be removed here.
    @discardableResult
    public mutating func removeProject(id: UUID) -> Bool {
        guard let index = projects.firstIndex(where: { $0.id == id }) else { return false }
        projects.remove(at: index)
        if selectedProjectID == id {
            selectedProjectID = orderedProjects.first?.id
        }
        return true
    }

    public mutating func markInterruptedProcessesAsFailed() {
        for index in projects.indices where projects[index].phase == .processing {
            projects[index].phase = .failed
            projects[index].errorMessage = "El procesamiento anterior se interrumpió al cerrar. Puedes reintentar; no se perderá lo ya completado."
        }
        for index in projects.indices where projects[index].cloudReview.phase == .running {
            projects[index].cloudReview.phase = .failed
            projects[index].cloudReview.message = "La revisión en la nube anterior se interrumpió; el dictado local no se ve afectado."
        }
    }
}
