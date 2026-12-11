import Foundation

public struct DictationDailyStat: Identifiable, Equatable, Sendable {
    public let date: Date
    public let sentenceCount: Int
    public let submissionCount: Int
    /// Average of the latest submission for each sentence active that day.
    public let accuracy: Double?

    public var id: Date { date }

    init(date: Date, sentenceCount: Int, submissionCount: Int, accuracy: Double?) {
        self.date = date
        self.sentenceCount = sentenceCount
        self.submissionCount = submissionCount
        self.accuracy = accuracy
    }
}

public struct DictationStats: Equatable, Sendable {
    /// Number of distinct sentences with at least one submission, across all projects.
    public let cumulativeSentenceCount: Int
    public let cumulativeSubmissionCount: Int
    /// Average latest accuracy for every practiced sentence.
    public let overallAccuracy: Double?

    /// Distinct sentences submitted today.
    public let todaySentenceCount: Int
    public let todaySubmissionCount: Int
    /// Average of each sentence's latest submission today.
    public let todayAccuracy: Double?

    /// Ascending, including days with no submissions.
    public let daily: [DictationDailyStat]

    private struct SentenceKey: Hashable {
        let projectID: UUID
        let sentenceID: UUID
    }

    public init(
        projects: [AudioProject],
        now: Date = Date(),
        calendar: Calendar = .current,
        dayCount: Int = 14,
        startDate: Date? = nil
    ) {
        var submissionsBySentence: [SentenceKey: [SubmissionRecord]] = [:]

        for project in projects {
            for sentence in project.sentences where !sentence.submissions.isEmpty {
                let submissions = startDate.map { cutoff in
                    sentence.submissions.filter { $0.submittedAt >= cutoff }
                } ?? sentence.submissions
                guard !submissions.isEmpty else { continue }
                let key = SentenceKey(projectID: project.id, sentenceID: sentence.id)
                submissionsBySentence[key] = submissions
            }
        }

        var latestAccuracies: [Double] = []
        var todayLatestAccuracies: [Double] = []
        var allSubmissionCount = 0
        var todaySubmissionCount = 0
        var submissionsByDay: [Date: [SentenceKey: [SubmissionRecord]]] = [:]

        for (key, submissions) in submissionsBySentence {
            allSubmissionCount += submissions.count
            if let latest = Self.latest(submissions) {
                latestAccuracies.append(latest.accuracy)
            }

            for submission in submissions {
                let day = calendar.startOfDay(for: submission.submittedAt)
                submissionsByDay[day, default: [:]][key, default: []].append(submission)
            }
        }

        let today = calendar.startOfDay(for: now)
        let todayMap = submissionsByDay[today] ?? [:]
        for submissions in todayMap.values {
            todaySubmissionCount += submissions.count
            if let latest = Self.latest(submissions) {
                todayLatestAccuracies.append(latest.accuracy)
            }
        }

        let periodLength = max(1, dayCount)
        let rollingStart = calendar.date(
            byAdding: .day,
            value: -(periodLength - 1),
            to: today
        ) ?? today
        let periodStart: Date
        if let startDate {
            let baseline = calendar.startOfDay(for: startDate)
            periodStart = max(rollingStart, min(baseline, today))
        } else {
            periodStart = rollingStart
        }
        let effectiveDayCount = max(1, (calendar.dateComponents([.day], from: periodStart, to: today).day ?? 0) + 1)

        let daily = (0..<effectiveDayCount).compactMap { offset -> DictationDailyStat? in
            guard let date = calendar.date(byAdding: .day, value: offset, to: periodStart) else {
                return nil
            }
            let sentences = submissionsByDay[date] ?? [:]
            let accuracies = sentences.values.compactMap { Self.latest($0)?.accuracy }
            let submissionCount = sentences.values.reduce(0) { $0 + $1.count }
            return DictationDailyStat(
                date: date,
                sentenceCount: sentences.count,
                submissionCount: submissionCount,
                accuracy: Self.average(accuracies)
            )
        }

        self.cumulativeSentenceCount = submissionsBySentence.count
        self.cumulativeSubmissionCount = allSubmissionCount
        self.overallAccuracy = Self.average(latestAccuracies)
        self.todaySentenceCount = todayMap.count
        self.todaySubmissionCount = todaySubmissionCount
        self.todayAccuracy = Self.average(todayLatestAccuracies)
        self.daily = daily
    }

    private static func latest(_ submissions: [SubmissionRecord]) -> SubmissionRecord? {
        submissions.enumerated().max { lhs, rhs in
            if lhs.element.submittedAt != rhs.element.submittedAt {
                return lhs.element.submittedAt < rhs.element.submittedAt
            }
            return lhs.offset < rhs.offset
        }?.element
    }

    private static func average(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }
}
