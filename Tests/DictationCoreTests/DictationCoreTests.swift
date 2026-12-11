import XCTest
import Foundation
@testable import DictationCore

final class AnswerComparatorTests: XCTestCase {
    func testCaseAndPunctuationAreIgnoredButAccentsMatter() {
        let punctuationOnly = AnswerComparator.compare(
            user: "hola mundo",
            reference: "¡Hola, mundo!"
        )
        XCTAssertTrue(punctuationOnly.isExact)
        XCTAssertEqual(punctuationOnly.accuracy, 1)
        XCTAssertEqual(punctuationOnly.wordDistance, 0)

        let accent = AnswerComparator.compare(
            user: "esta bien",
            reference: "está bien"
        )
        XCTAssertFalse(accent.isExact)
        XCTAssertEqual(accent.wordDistance, 1)
        XCTAssertEqual(accent.accuracy, 0.5, accuracy: 0.0001)
        XCTAssertEqual(accent.referenceMatched, [false, true])
    }

    func testMissingAndExtraWordsAreMarkedForDisplay() {
        let result = AnswerComparator.compare(
            user: "hola mundo nuevo",
            reference: "hola mundo"
        )
        XCTAssertFalse(result.isExact)
        XCTAssertEqual(result.extraCount, 1)
        XCTAssertEqual(result.missingCount, 0)
        XCTAssertEqual(result.wordDistance, 1)
        XCTAssertEqual(result.accuracy, 2.0 / 3.0, accuracy: 0.0001)
        XCTAssertEqual(result.userMatched, [true, true, false])
    }

    func testEmptyInputScoresZero() {
        let result = AnswerComparator.compare(user: "", reference: "Una frase.")
        XCTAssertEqual(result.accuracy, 0)
        XCTAssertFalse(result.isExact)
        XCTAssertEqual(result.missingCount, 2)
    }
}

final class PlaybackWindowTests: XCTestCase {
    func testSeekingIsClampedToTheCurrentSentence() throws {
        let window = try XCTUnwrap(PlaybackWindow(start: 10, end: 16))
        XCTAssertEqual(window.duration, 6)
        XCTAssertEqual(window.seek(from: 10, by: -3), 10)
        XCTAssertEqual(window.seek(from: 15.5, by: 3), 16)
        XCTAssertEqual(window.seek(from: 12, by: 3), 15)
        XCTAssertEqual(window.seek(from: 13, by: -3), 10)
        XCTAssertTrue(window.isAtStart(10))
        XCTAssertTrue(window.isAtEnd(16))
        XCTAssertEqual(window.elapsed(for: 12.5), 2.5)
    }

    func testInvalidWindowsAreRejected() {
        XCTAssertNil(PlaybackWindow(start: 3, end: 3))
        XCTAssertNil(PlaybackWindow(start: 4, end: 2))
        XCTAssertNil(PlaybackWindow(start: -1, end: 2))
        XCTAssertNil(PlaybackWindow(start: .nan, end: 2))
    }

    func testNonFiniteSeekFallsBackToAValidSentencePosition() throws {
        let window = try XCTUnwrap(PlaybackWindow(start: 2, end: 5))
        XCTAssertEqual(window.seek(from: 3, by: .nan), 3)
        XCTAssertEqual(window.clamped(.infinity), 5)
        XCTAssertEqual(window.clamped(-.infinity), 2)
    }
}

final class ProjectStateTests: XCTestCase {
    func testNavigationClampsAndPreservesEachDraft() {
        var project = makeProject(sentenceCount: 3)
        project.sentences[0].draft = "primera"
        project.sentences[1].draft = "segunda"
        project.sentences[2].draft = "tercera"

        project.moveToNextSentence()
        XCTAssertEqual(project.currentSentenceIndex, 1)
        project.moveToNextSentence()
        project.moveToNextSentence()
        XCTAssertEqual(project.currentSentenceIndex, 2)
        project.moveToPreviousSentence()
        XCTAssertEqual(project.currentSentenceIndex, 1)
        XCTAssertEqual(project.sentences[0].draft, "primera")
        XCTAssertEqual(project.sentences[1].draft, "segunda")
        XCTAssertEqual(project.sentences[2].draft, "tercera")
    }

    func testSubmissionIsSavedAndCountsProgressOnce() {
        var project = makeProject(sentenceCount: 2)
        let sentenceID = project.sentences[0].id
        project.sentences[0].draft = "Hola mundo"
        let record = project.submit(userText: "Hola mundo", for: sentenceID)

        XCTAssertNotNil(record)
        XCTAssertEqual(project.submittedCount, 1)
        XCTAssertEqual(project.progress, 0.5, accuracy: 0.0001)
        XCTAssertEqual(project.sentences[0].submissions.count, 1)
        XCTAssertEqual(project.sentences[0].latestSubmission?.userText, "Hola mundo")
        XCTAssertTrue(project.sentences[0].isSubmitted)

        project.submit(userText: "Hola, mundo.", for: sentenceID)
        XCTAssertEqual(project.sentences[0].submissions.count, 2)
        XCTAssertEqual(project.submittedCount, 1)
    }

    func testSubmissionSnapshotsReferenceAndCorrectlyScores() throws {
        var project = makeProject(sentenceCount: 1)
        let record = try XCTUnwrap(
            project.submit(userText: "no entendí nada", for: project.sentences[0].id)
        )
        XCTAssertEqual(record.referenceText, "Esta es la frase 1.")
        XCTAssertLessThan(record.accuracy, 1)
        XCTAssertFalse(record.isExact)
        XCTAssertGreaterThan(record.wordDistance, 0)
    }

    func testProjectPlaybackWindowsUseLocalTimestamps() throws {
        let project = makeProject(sentenceCount: 2)
        let window = try XCTUnwrap(
            PlaybackWindow(
                start: project.sentences[0].start,
                end: project.sentences[0].end
            )
        )
        XCTAssertEqual(window.start, 0)
        XCTAssertEqual(window.end, 2.5)
        XCTAssertEqual(window.seek(from: 0.4, by: -3), 0)
        XCTAssertEqual(window.seek(from: 2.0, by: 3), 2.5)
    }


    func testRenameProjectKeepsPracticeDataAndRejectsEmptyName() {
        var project = makeProject(sentenceCount: 2)
        project.sentences[0].draft = "un borrador"
        var library = LibraryData(projects: [project], selectedProjectID: project.id)
        XCTAssertTrue(library.renameProject(id: project.id, to: "  Entrevista nueva  "))
        XCTAssertEqual(library.projects[0].title, "Entrevista nueva")
        XCTAssertEqual(library.projects[0].sentences[0].draft, "un borrador")
        XCTAssertFalse(library.renameProject(id: project.id, to: "   "))
        XCTAssertFalse(library.renameProject(id: UUID(), to: "Otro"))
    }

    func testDeletingSelectedProjectPicksMostRecentRemaining() {
        let older = Date(timeIntervalSince1970: 1_765_000_000)
        var first = makeProject(sentenceCount: 1)
        first.lastOpenedAt = older
        var second = makeProject(sentenceCount: 1)
        second.lastOpenedAt = older.addingTimeInterval(60)
        var library = LibraryData(projects: [first, second], selectedProjectID: first.id)
        XCTAssertTrue(library.removeProject(id: first.id))
        XCTAssertEqual(library.projects.count, 1)
        XCTAssertEqual(library.selectedProjectID, second.id)
        XCTAssertTrue(library.removeProject(id: second.id))
        XCTAssertTrue(library.projects.isEmpty)
        XCTAssertNil(library.selectedProjectID)
        XCTAssertFalse(library.removeProject(id: UUID()))
    }

    private func makeProject(sentenceCount: Int) -> AudioProject {
        let sentences = (1...sentenceCount).map { index in
            DictationSentence(
                scriptID: String(format: "s%03d", index),
                index: index,
                text: "Esta es la frase \(index).",
                start: Double(index - 1) * 3,
                end: Double(index - 1) * 3 + 2.5
            )
        }
        return AudioProject(
            title: "测试音频",
            origin: .importedAudio,
            phase: .ready,
            sourceFileName: "test.m4a",
            sourcePath: "/tmp/test.m4a",
            sentences: sentences
        )
    }
}


final class DictationStatsTests: XCTestCase {
    private var calendar: Calendar!
    private var now: Date!

    override func setUpWithError() throws {
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Mexico_City"))
        now = try XCTUnwrap(calendar.date(from: DateComponents(
            year: 2026, month: 12, day: 10, hour: 18
        )))
    }

    func testCountsUniqueSentencesAndUsesLatestAccuracyPerSentence() throws {
        var project = makeProject(sentenceCount: 4)
        project.sentences[0].submissions = [
            submission(at: day(-1, hour: 12), accuracy: 0.5),
            submission(at: day(0, hour: 9), accuracy: 0.3),
            submission(at: day(0, hour: 10), accuracy: 0.8)
        ]
        project.sentences[1].submissions = [
            submission(at: day(0, hour: 11), accuracy: 1.0)
        ]
        project.sentences[2].submissions = [
            submission(at: day(-20, hour: 12), accuracy: 0.6)
        ]

        let stats = DictationStats(
            projects: [project],
            now: now,
            calendar: calendar,
            dayCount: 14
        )

        XCTAssertEqual(stats.cumulativeSentenceCount, 3)
        XCTAssertEqual(stats.cumulativeSubmissionCount, 5)
        XCTAssertEqual(try XCTUnwrap(stats.overallAccuracy), 0.8, accuracy: 0.0001)
        XCTAssertEqual(stats.todaySentenceCount, 2)
        XCTAssertEqual(stats.todaySubmissionCount, 3)
        XCTAssertEqual(try XCTUnwrap(stats.todayAccuracy), 0.9, accuracy: 0.0001)

        XCTAssertEqual(stats.daily.count, 14)
        XCTAssertTrue(calendar.isDate(stats.daily.last!.date, inSameDayAs: now))
        XCTAssertEqual(stats.daily.last!.sentenceCount, 2)
        XCTAssertEqual(stats.daily.last!.submissionCount, 3)
        XCTAssertEqual(try XCTUnwrap(stats.daily.last!.accuracy), 0.9, accuracy: 0.0001)

        let yesterday = stats.daily[stats.daily.count - 2]
        XCTAssertEqual(yesterday.sentenceCount, 1)
        XCTAssertEqual(yesterday.submissionCount, 1)
        XCTAssertEqual(try XCTUnwrap(yesterday.accuracy), 0.5, accuracy: 0.0001)
        XCTAssertEqual(stats.daily.reduce(0) { $0 + $1.submissionCount }, 4)
    }

    func testSameSentenceOnDifferentDaysCountsOnceOverallAndOncePerDay() throws {
        var project = makeProject(sentenceCount: 1)
        project.sentences[0].submissions = [
            submission(at: day(-1, hour: 12), accuracy: 0.4),
            submission(at: day(0, hour: 12), accuracy: 0.9)
        ]

        let stats = DictationStats(
            projects: [project],
            now: now,
            calendar: calendar,
            dayCount: 14
        )

        XCTAssertEqual(stats.cumulativeSentenceCount, 1)
        XCTAssertEqual(stats.cumulativeSubmissionCount, 2)
        XCTAssertEqual(try XCTUnwrap(stats.overallAccuracy), 0.9, accuracy: 0.0001)
        XCTAssertEqual(stats.todaySentenceCount, 1)
        XCTAssertEqual(stats.todaySubmissionCount, 1)
        XCTAssertEqual(try XCTUnwrap(stats.todayAccuracy), 0.9, accuracy: 0.0001)
        XCTAssertEqual(stats.daily.suffix(2).map(\.sentenceCount), [1, 1])
    }

    func testEmptyLibraryProducesZeroFillAndNoAccuracy() {
        let stats = DictationStats(
            projects: [],
            now: now,
            calendar: calendar,
            dayCount: 14
        )

        XCTAssertEqual(stats.cumulativeSentenceCount, 0)
        XCTAssertEqual(stats.cumulativeSubmissionCount, 0)
        XCTAssertNil(stats.overallAccuracy)
        XCTAssertEqual(stats.todaySentenceCount, 0)
        XCTAssertEqual(stats.todaySubmissionCount, 0)
        XCTAssertNil(stats.todayAccuracy)
        XCTAssertEqual(stats.daily.count, 14)
        XCTAssertTrue(stats.daily.allSatisfy {
            $0.sentenceCount == 0 && $0.submissionCount == 0 && $0.accuracy == nil
        })
        XCTAssertTrue(calendar.isDate(
            stats.daily.first!.date,
            inSameDayAs: calendar.date(byAdding: .day, value: -13, to: calendar.startOfDay(for: now))!
        ))
    }

    private func makeProject(sentenceCount: Int) -> AudioProject {
        let sentences = (1...sentenceCount).map { index in
            DictationSentence(
                scriptID: String(format: "s%03d", index),
                index: index,
                text: "Frase \\(index).",
                start: Double(index - 1) * 3,
                end: Double(index - 1) * 3 + 2
            )
        }
        return AudioProject(
            title: "Progreso",
            origin: .importedAudio,
            phase: .ready,
            sourceFileName: "progress.m4a",
            sourcePath: "/tmp/progress.m4a",
            sentences: sentences
        )
    }

    private func day(_ offset: Int, hour: Int) -> Date {
        let base = calendar.date(byAdding: .day, value: offset, to: now)!
        return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: base)!
    }

    private func submission(at date: Date, accuracy: Double) -> SubmissionRecord {
        SubmissionRecord(
            submittedAt: date,
            userText: "texto",
            referenceText: "texto",
            accuracy: accuracy,
            isExact: accuracy >= 1,
            wordDistance: accuracy >= 1 ? 0 : 1
        )
    }
}

final class PersistenceTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ZJT-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testFullLibraryRoundTripSurvivesRelaunch() throws {
        let paths = AppPaths(root: root)
        let repository = LibraryRepository(paths: paths)
        let timestamp = Date(timeIntervalSince1970: 1_765_000_000)

        var firstProject = AudioProject(
            title: "音频 A",
            origin: .importedAudio,
            phase: .ready,
            sourceFileName: "a.m4a",
            sourcePath: "/tmp/a.m4a",
            sentences: [
                DictationSentence(
                    scriptID: "s001",
                    index: 1,
                    text: "Hola, mundo.",
                    start: 0,
                    end: 2,
                    draft: "hola mundo",
                    submissions: [
                        SubmissionRecord(
                            submittedAt: timestamp,
                            userText: "hola mundo",
                            referenceText: "Hola, mundo.",
                            accuracy: 1,
                            isExact: true,
                            wordDistance: 0
                        )
                    ]
                )
            ],
            currentSentenceIndex: 0,
            createdAt: timestamp,
            lastOpenedAt: timestamp,
            processedAt: timestamp
        )
        firstProject.title = "音频 A"
        let secondProject = AudioProject(
            title: "音频 B",
            origin: .importedAudio,
            phase: .ready,
            sourceFileName: "b.m4a",
            sourcePath: "/tmp/b.m4a",
            sentences: [
                DictationSentence(
                    scriptID: "s001",
                    index: 1,
                    text: "Buenas.",
                    start: 0,
                    end: 1,
                    draft: "otro borrador"
                )
            ],
            currentSentenceIndex: 0,
            createdAt: timestamp,
            lastOpenedAt: timestamp.addingTimeInterval(1),
            processedAt: timestamp
        )
        let library = LibraryData(
            projects: [firstProject, secondProject],
            selectedProjectID: firstProject.id,
            preferences: AppPreferences(cloudReviewEnabled: true, appearance: .dark)
        )

        try repository.save(library)
        let loaded = try XCTUnwrap(try repository.loadRecoveringCorruption().data)

        XCTAssertEqual(loaded.projects.count, 2)
        XCTAssertEqual(loaded.selectedProjectID, firstProject.id)
        XCTAssertEqual(loaded.preferences.appearance, .dark)
        XCTAssertEqual(loaded.projects[0].currentSentenceIndex, 0)
        XCTAssertEqual(loaded.projects[1].currentSentenceIndex, 0)
        XCTAssertEqual(loaded.projects[0].sentences[0].draft, "hola mundo")
        XCTAssertEqual(loaded.projects[1].sentences[0].draft, "otro borrador")
        XCTAssertEqual(loaded.projects[0].sentences[0].submissions.first?.userText, "hola mundo")
        XCTAssertEqual(loaded.projects[0].submittedCount, 1)
        XCTAssertEqual(loaded.projects[1].submittedCount, 0)
    }

    func testCorruptFileIsQuarantinedRatherThanOverwritten() throws {
        let paths = AppPaths(root: root)
        try paths.createDirectories()
        let badData = Data("{ not valid json".utf8)
        try badData.write(to: paths.libraryFile)
        let repository = LibraryRepository(paths: paths)

        let result = try repository.loadRecoveringCorruption(
            now: Date(timeIntervalSince1970: 1_765_000_000)
        )
        XCTAssertNil(result.data)
        let quarantine = try XCTUnwrap(result.quarantinedCorruptFile)
        XCTAssertTrue(FileManager.default.fileExists(atPath: quarantine.path))
        XCTAssertEqual(try Data(contentsOf: quarantine), badData)
        XCTAssertFalse(FileManager.default.fileExists(atPath: paths.libraryFile.path))
    }

    func testInterruptedProcessingIsMarkedFailedOnLoad() {
        let project = AudioProject(
            title: "处理中",
            origin: .importedAudio,
            phase: .processing,
            sourceFileName: "source.mp3",
            sourcePath: "/tmp/source.mp3",
            cloudReview: CloudReviewState(phase: .running)
        )
        var library = LibraryData(projects: [project])
        library.markInterruptedProcessesAsFailed()
        XCTAssertEqual(library.projects[0].phase, .failed)
        XCTAssertNotNil(library.projects[0].errorMessage)
        XCTAssertEqual(library.projects[0].cloudReview.phase, .failed)
    }
}

final class LegacyImporterTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ZJT-legacy-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testReadOnlyImportBuildsProjectAndDoesNotModifySource() throws {
        let manifest = LegacyManifest(
            source: "sample.mp3",
            language: "es",
            sentences: [
                LegacySentenceManifest(index: 1, text: "Hola.", start: 0, end: 1, audio: "sentence_001.wav"),
                LegacySentenceManifest(index: 2, text: "Buenas.", start: 1.2, end: 2, audio: "sentence_002.wav")
            ]
        )
        let data = try JSONEncoder().encode(manifest)
        let manifestURL = root.appendingPathComponent("sentences.json")
        try data.write(to: manifestURL)
        let clip1 = root.appendingPathComponent("sentence_001.wav")
        let clip2 = root.appendingPathComponent("sentence_002.wav")
        try Data(repeating: 0x11, count: 2048).write(to: clip1)
        try Data(repeating: 0x22, count: 2048).write(to: clip2)
        let beforeFiles = try Set(FileManager.default.contentsOfDirectory(atPath: root.path))
        let beforeManifest = try Data(contentsOf: manifestURL)
        let beforeClip = try Data(contentsOf: clip1)

        let project = try LegacyResultImporter.makeProject(
            root: root,
            titleOverride: "只读素材",
            now: Date(timeIntervalSince1970: 1_765_000_000)
        )

        XCTAssertEqual(project.sentences.count, 2)
        XCTAssertEqual(project.origin, .legacyReadOnly)
        XCTAssertEqual(project.phase, .ready)
        XCTAssertEqual(project.title, "只读素材")
        XCTAssertEqual(project.sentences[0].clipFile, "sentence_001.wav")
        XCTAssertEqual(project.clipBasePath, root.standardizedFileURL.path)
        XCTAssertEqual(try Set(FileManager.default.contentsOfDirectory(atPath: root.path)), beforeFiles)
        XCTAssertEqual(try Data(contentsOf: manifestURL), beforeManifest)
        XCTAssertEqual(try Data(contentsOf: clip1), beforeClip)
    }

    func testMissingClipIsRejected() throws {
        let manifest = LegacyManifest(
            source: "sample.mp3",
            language: "es",
            sentences: [
                LegacySentenceManifest(index: 1, text: "Hola.", start: 0, end: 1, audio: "missing.wav")
            ]
        )
        try JSONEncoder().encode(manifest).write(to: root.appendingPathComponent("sentences.json"))
        XCTAssertThrowsError(try LegacyResultImporter.makeProject(root: root)) { error in
            XCTAssertEqual(error as? LegacyImportError, .missingClip("missing.wav"))
        }
    }

    func testPathTraversalNameIsRejected() throws {
        let manifest = LegacyManifest(
            source: "sample.mp3",
            language: "es",
            sentences: [
                LegacySentenceManifest(index: 1, text: "Hola.", start: 0, end: 1, audio: "../escape.wav")
            ]
        )
        try JSONEncoder().encode(manifest).write(to: root.appendingPathComponent("sentences.json"))
        XCTAssertThrowsError(try LegacyResultImporter.makeProject(root: root))
    }
}

final class CloudReviewValidationTests: XCTestCase {
    private let units = [
        AlignedUnit(id: "s001w001", text: " Hola", start: 0, end: 0.4),
        AlignedUnit(id: "s001w002", text: " mundo", start: 0.5, end: 1.0)
    ]

    private var localSentence: CloudReviewSentence {
        CloudReviewSentence(id: "s001", text: "Hola mundo.", units: units)
    }

    func testPromptUsesWordIDsAndDoesNotIncludeTimestamps() {
        let prompt = CloudReviewValidator.prompt(for: [localSentence])
        XCTAssertTrue(prompt.contains("s001w001"))
        XCTAssertTrue(prompt.contains("s001w002"))
        XCTAssertTrue(prompt.contains("No devuelvas ninguna marca de tiempo"))
        XCTAssertFalse(prompt.contains("\"start\""))
    }

    func testValidCorrectionIsAcceptedAndModelTimestampsAreIgnored() throws {
        let content = """
        ```json
        {"suggestions":[{"sentence_id":"s001","used_word_ids":["s001w001","s001w002"],"corrected_text":"Hola, mundo.","split_after_word_id":null,"note":"添加逗号","start":999,"end":1000}]}
        ```
        """
        let result = try CloudReviewValidator.parseAndValidate(
            responseContent: content,
            localSentences: [localSentence],
            receivedAt: Date(timeIntervalSince1970: 1_765_000_000)
        )
        XCTAssertEqual(result.rejectedCount, 0)
        XCTAssertEqual(result.suggestions.count, 1)
        XCTAssertEqual(result.suggestions[0].correctedText, "Hola, mundo.")
        XCTAssertEqual(result.suggestions[0].usedUnitIDs, ["s001w001", "s001w002"])
        XCTAssertEqual(result.suggestions[0].sentenceScriptID, "s001")
        XCTAssertEqual(localSentence.units[0].start, 0)
    }

    func testUnknownSentenceIDIsRejected() throws {
        let content = #"{"suggestions":[{"sentence_id":"s999","used_word_ids":["s001w001"],"corrected_text":"Hola."}]}"#
        let result = try CloudReviewValidator.parseAndValidate(
            responseContent: content,
            localSentences: [localSentence]
        )
        XCTAssertTrue(result.suggestions.isEmpty)
        XCTAssertEqual(result.rejectedCount, 1)
    }

    func testUnknownWordIDIsRejected() throws {
        let content = #"{"suggestions":[{"sentence_id":"s001","used_word_ids":["s001w001","fake"],"corrected_text":"Hola."}]}"#
        let result = try CloudReviewValidator.parseAndValidate(
            responseContent: content,
            localSentences: [localSentence]
        )
        XCTAssertTrue(result.suggestions.isEmpty)
        XCTAssertEqual(result.rejectedCount, 1)
    }

    func testSplitAnchorMustBelongToSentenceAndNotBeLast() throws {
        let valid = #"{"suggestions":[{"sentence_id":"s001","used_word_ids":["s001w001","s001w002"],"split_after_word_id":"s001w001"}]}"#
        let validResult = try CloudReviewValidator.parseAndValidate(
            responseContent: valid,
            localSentences: [localSentence]
        )
        XCTAssertEqual(validResult.suggestions.first?.splitAfterUnitID, "s001w001")

        let invalid = #"{"suggestions":[{"sentence_id":"s001","split_after_word_id":"s001w999"}]}"#
        let invalidResult = try CloudReviewValidator.parseAndValidate(
            responseContent: invalid,
            localSentences: [localSentence]
        )
        XCTAssertTrue(invalidResult.suggestions.isEmpty)
        XCTAssertEqual(invalidResult.rejectedCount, 1)

        let last = #"{"suggestions":[{"sentence_id":"s001","split_after_word_id":"s001w002"}]}"#
        let lastResult = try CloudReviewValidator.parseAndValidate(
            responseContent: last,
            localSentences: [localSentence]
        )
        XCTAssertTrue(lastResult.suggestions.isEmpty)
        XCTAssertEqual(lastResult.rejectedCount, 1)
    }

    func testNoOpCorrectionIsIgnored() throws {
        let content = #"{"suggestions":[{"sentence_id":"s001","used_word_ids":["s001w001","s001w002"],"corrected_text":"Hola mundo."}]}"#
        let result = try CloudReviewValidator.parseAndValidate(
            responseContent: content,
            localSentences: [localSentence]
        )
        XCTAssertTrue(result.suggestions.isEmpty)
        XCTAssertEqual(result.rejectedCount, 0)
    }

    func testMalformedResponseThrows() {
        XCTAssertThrowsError(
            try CloudReviewValidator.parseAndValidate(
                responseContent: "not json at all",
                localSentences: [localSentence]
            )
        )
        XCTAssertThrowsError(
            try CloudReviewValidator.parseAndValidate(
                responseContent: "",
                localSentences: [localSentence]
            )
        )
    }

    func testAdoptingSuggestionKeepsOriginalTranscript() {
        var project = AudioProject(
            title: "测试",
            origin: .importedAudio,
            phase: .ready,
            sourceFileName: "x.m4a",
            sourcePath: "/tmp/x.m4a",
            sentences: [
                DictationSentence(
                    scriptID: "s001",
                    index: 1,
                    text: "Hola mundo.",
                    start: 0,
                    end: 1,
                    units: units
                )
            ]
        )
        let suggestion = CloudSuggestion(
            sentenceScriptID: "s001",
            correctedText: "Hola, mundo.",
            splitAfterUnitID: nil,
            usedUnitIDs: units.map(\.id),
            note: "添加逗号"
        )
        project.adoptCloudTextSuggestion(suggestion)
        XCTAssertEqual(project.sentences[0].text, "Hola, mundo.")
        XCTAssertEqual(project.sentences[0].originalText, "Hola mundo.")
    }
}

final class TranscriptionFileTests: XCTestCase {
    private var tempURL: URL!

    override func setUpWithError() throws {
        tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("ZJT-transcription-\(UUID().uuidString).json")
    }

    override func tearDownWithError() throws {
        if let tempURL { try? FileManager.default.removeItem(at: tempURL) }
    }

    func testPipelineJSONSnakeCaseKeysDecodeIntoLocalSentences() throws {
        let json = """
        {
          "schema_version": 2,
          "source": "source.m4a",
          "language": "es",
          "model": "small",
          "sentences": [
            {
              "index": 1,
              "script_id": "s001",
              "text": "Hola, mundo.",
              "start": 0.1,
              "end": 1.9,
              "units": [
                {"id": "s001w001", "text": " Hola,", "start": 0.1, "end": 0.7},
                {"id": "s001w002", "text": " mundo.", "start": 0.8, "end": 1.9}
              ]
            }
          ]
        }
        """
        try Data(json.utf8).write(to: tempURL)
        let file = try LocalTranscriptionFile.load(from: tempURL)
        XCTAssertEqual(file.schemaVersion, 2)
        XCTAssertEqual(file.sentences.count, 1)
        XCTAssertEqual(file.sentences[0].scriptID, "s001")
        let sentences = try file.makeSentences()
        XCTAssertEqual(sentences.count, 1)
        XCTAssertEqual(sentences[0].text, "Hola, mundo.")
        XCTAssertEqual(sentences[0].units.map(\.id), ["s001w001", "s001w002"])
        XCTAssertEqual(sentences[0].start, 0.1)
        XCTAssertEqual(sentences[0].end, 1.9)
    }

    func testMissingScriptIDReportsReadableCacheError() throws {
        let json = """
        {"schema_version":2,"source":"x.m4a","language":"es","sentences":[
          {"index":1,"text":"Hola.","start":0,"end":1,"units":[]}
        ]}
        """
        try Data(json.utf8).write(to: tempURL)
        XCTAssertThrowsError(try LocalTranscriptionFile.load(from: tempURL)) { error in
            let message = error.localizedDescription
            XCTAssertTrue(message.contains("script_id"), message)
        }
    }

    func testDuplicateWordIDsAreRejected() throws {
        let json = """
        {"schema_version":2,"source":"x.m4a","language":"es","sentences":[
          {"index":1,"script_id":"s001","text":"Hola, mundo.","start":0,"end":1,"units":[
            {"id":"s001w001","text":"Hola,","start":0,"end":0.4},
            {"id":"s001w001","text":"mundo.","start":0.5,"end":1.0}
          ]}
        ]}
        """
        try Data(json.utf8).write(to: tempURL)
        let file = try LocalTranscriptionFile.load(from: tempURL)
        XCTAssertThrowsError(try file.makeSentences())
    }
}
