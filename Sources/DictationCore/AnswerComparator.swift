import Foundation

/// Result of comparing the learner's draft with the local reference.
/// Punctuation and case are ignored for scoring; Spanish accents remain meaningful.
public struct AnswerComparison: Equatable, Sendable {
    public let userTokens: [String]
    public let referenceTokens: [String]
    public let referenceMatched: [Bool]
    public let userMatched: [Bool]
    public let wordDistance: Int
    public let accuracy: Double
    public let isExact: Bool

    public var missingCount: Int { referenceMatched.filter { !$0 }.count }
    public var extraCount: Int { userMatched.filter { !$0 }.count }
}

public enum AnswerComparator {
    public static func tokenize(_ text: String) -> [String] {
        let pattern = #"[\p{L}\p{M}\p{N}]+(?:['’\-][\p{L}\p{M}\p{N}]+)*"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return text.split(whereSeparator: \.isWhitespace).map(String.init)
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        let locale = Locale(identifier: "es")
        return regex.matches(in: text, range: range).compactMap { match in
            guard let matchRange = Range(match.range, in: text) else { return nil }
            return String(text[matchRange]).lowercased(with: locale)
        }
    }

    public static func compare(user: String, reference: String) -> AnswerComparison {
        let userTokens = tokenize(user)
        let referenceTokens = tokenize(reference)
        let table = wordTable(user: userTokens, reference: referenceTokens)

        var userMatched = Array(repeating: false, count: userTokens.count)
        var referenceMatched = Array(repeating: false, count: referenceTokens.count)
        // Backtrack the LCS so the UI can explain which words were missing or extra.
        var i = userTokens.count
        var j = referenceTokens.count
        while i > 0, j > 0 {
            if userTokens[i - 1] == referenceTokens[j - 1] {
                userMatched[i - 1] = true
                referenceMatched[j - 1] = true
                i -= 1
                j -= 1
            } else if table[i - 1][j] <= table[i][j - 1] {
                i -= 1
            } else {
                j -= 1
            }
        }

        let denominator = max(referenceTokens.count, userTokens.count)
        let distance = table[userTokens.count][referenceTokens.count]
        let accuracy = denominator == 0
            ? 1
            : max(0, min(1, 1 - Double(distance) / Double(denominator)))
        return AnswerComparison(
            userTokens: userTokens,
            referenceTokens: referenceTokens,
            referenceMatched: referenceMatched,
            userMatched: userMatched,
            wordDistance: distance,
            accuracy: accuracy,
            isExact: userTokens == referenceTokens
        )
    }

    private static func wordTable(user: [String], reference: [String]) -> [[Int]] {
        guard !user.isEmpty else {
            return [Array(repeating: reference.count, count: reference.count + 1)]
        }
        guard !reference.isEmpty else {
            return (0...user.count).map { [$0] }
        }
        var table = Array(
            repeating: Array(repeating: 0, count: reference.count + 1),
            count: user.count + 1
        )
        for i in 0...user.count { table[i][0] = i }
        for j in 0...reference.count { table[0][j] = j }
        for i in 1...user.count {
            for j in 1...reference.count {
                if user[i - 1] == reference[j - 1] {
                    table[i][j] = table[i - 1][j - 1]
                } else {
                    table[i][j] = min(table[i - 1][j], table[i][j - 1], table[i - 1][j - 1]) + 1
                }
            }
        }
        return table
    }
}
