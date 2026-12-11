import SwiftUI
import Charts
import DictationCore

struct OverviewView: View {
    let projects: [AudioProject]
    let statisticsStartDate: Date

    private var stats: DictationStats {
        DictationStats(
            projects: projects,
            now: Date(),
            dayCount: 14,
            startDate: statisticsStartDate
        )
    }

    var body: some View {
        let currentStats = stats
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                statCards(currentStats)
                progressCard(currentStats)
            }
            .frame(maxWidth: 920)
            .padding(.horizontal, 34)
            .padding(.top, 14)
            .padding(.bottom, 34)
            .frame(maxWidth: .infinity)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Resumen")
                .font(ZFont.pageTitle)
                .foregroundStyle(ZColor.textPrimary)
            Spacer()
            Text(Self.headerDate(Date()))
                .font(ZFont.caption)
                .foregroundStyle(ZColor.textTertiary)
        }
    }

    private func statCards(_ stats: DictationStats) -> some View {
        HStack(spacing: 14) {
            OverviewStatCard(
                illustration: .battery,
                tint: ZColor.accent,
                title: "Dictado total",
                value: "\(stats.cumulativeSentenceCount)",
                unit: "frases",
                footnote: "\(stats.cumulativeSubmissionCount) envíos"
            )
            OverviewStatCard(
                illustration: .today,
                tint: ZColor.success,
                title: "Hoy",
                value: "\(stats.todaySentenceCount)",
                unit: "frases",
                footnote: "\(stats.todaySubmissionCount) envíos"
            )
            OverviewStatCard(
                illustration: .verified,
                tint: ZColor.warning,
                title: "Precisión",
                value: Self.percent(stats.overallAccuracy),
                unit: "",
                footnote: "Hoy \(Self.percent(stats.todayAccuracy))"
            )
        }
    }

    private func progressCard(_ stats: DictationStats) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text("Progreso diario")
                    .font(ZFont.cardTitle)
                    .foregroundStyle(ZColor.textPrimary)
                Spacer()
                Text(statisticsPeriodLabel)
                    .font(ZFont.caption)
                    .foregroundStyle(ZColor.textTertiary)
            }

            if stats.daily.contains(where: { $0.submissionCount > 0 }) {
                dailyChart(stats.daily)
            } else {
                emptyChart(stats)
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: ZRadius.card, padding: 0)
    }

    private func dailyChart(_ days: [DictationDailyStat]) -> some View {
        let maxCount = max(1, days.map(\.sentenceCount).max() ?? 1)
        let yStep = max(1, Int(ceil(Double(maxCount) / 4.0)))
        let domainMax = Double(maxCount + yStep)

        return Chart(days) { day in
            BarMark(
                x: .value("Fecha", day.date, unit: .day),
                y: .value("Frases", day.sentenceCount),
                width: .fixed(10)
            )
            .foregroundStyle(
                LinearGradient(
                    colors: [ZColor.accent.opacity(0.82), ZColor.accent.opacity(0.35)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .cornerRadius(2)
            .annotation(position: .top, spacing: 3) {
                if let accuracy = day.accuracy, day.sentenceCount > 0 {
                    Text(Self.percent(accuracy))
                        .font(ZFont.ui(9, weight: .medium))
                        .foregroundStyle(ZColor.textSecondary)
                }
            }
        }
        .chartXScale(domain: (days.first?.date ?? Date()).addingTimeInterval(-43_200)...(days.last?.date ?? Date()).addingTimeInterval(43_200))
        .chartYScale(domain: 0...domainMax)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 7)) { value in
                AxisTick()
                    .foregroundStyle(ZColor.textTertiary.opacity(0.5))
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(Self.shortDate(date))
                            .font(ZFont.ui(9))
                            .foregroundStyle(ZColor.textSecondary)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .stride(by: Double(yStep))) { value in
                AxisGridLine()
                    .foregroundStyle(ZColor.subtleBorder.opacity(0.65))
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text("\(Int(number.rounded()))")
                            .font(ZFont.ui(9))
                            .foregroundStyle(ZColor.textSecondary)
                    }
                }
            }
        }
        .chartPlotStyle { plotArea in
            plotArea.background(Color.clear)
        }
        .frame(height: 218)
        .padding(.top, 8)
    }

    private func emptyChart(_ stats: DictationStats) -> some View {
        VStack(spacing: 9) {
            IllustrationIcon(name: .barChart, fallbackSize: 22)
                .frame(width: 76, height: 60)
            Text(stats.cumulativeSubmissionCount == 0 ? "Aún no hay actividad" : "Sin actividad en los últimos 14 días")
                .font(ZFont.callout)
                .foregroundStyle(ZColor.textSecondary)
        }
        .frame(maxWidth: .infinity, minHeight: 218)
    }

    private static func percent(_ value: Double?) -> String {
        guard let value else { return "—" }
        return ZFormat.percent(value)
    }

    private static func headerDate(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.month, .day, .weekday], from: date)
        let weekdays = ["", "dom", "lun", "mar", "mié", "jue", "vie", "sáb"]
        let weekday = parts.weekday.map { weekdays[$0] } ?? ""
        return "\(parts.day ?? 0)/\(parts.month ?? 0) · \(weekday)"
    }

    private var statisticsPeriodLabel: String {
        if Calendar.current.isDateInToday(statisticsStartDate) {
            return "Desde hoy"
        }
        return "Desde \(Self.shortDate(statisticsStartDate))"
    }

    private static func shortDate(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.month, .day], from: date)
        return "\(parts.month ?? 0)/\(parts.day ?? 0)"
    }
}

private struct OverviewStatCard: View {
    let illustration: AppIllustration
    let tint: Color
    let title: String
    let value: String
    let unit: String
    let footnote: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(tint.opacity(0.14))
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(tint.opacity(0.18), lineWidth: 0.8)
                    IllustrationIcon(name: illustration, fallbackSize: 15)
                        .frame(width: 36, height: 27)
                }
                .frame(width: 44, height: 32)
                Text(title)
                    .font(ZFont.callout.weight(.medium))
                    .foregroundStyle(ZColor.textSecondary)
                Spacer(minLength: 0)
            }

            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(value)
                    .font(ZFont.ui(34, weight: .regular))
                    .monospacedDigit()
                    .foregroundStyle(ZColor.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if !unit.isEmpty {
                    Text(unit)
                        .font(ZFont.caption)
                        .foregroundStyle(ZColor.textTertiary)
                }
            }

            Text(footnote)
                .font(ZFont.ui(10, weight: .regular))
                .foregroundStyle(ZColor.textTertiary)
        }
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
        .glassCard(radius: ZRadius.card, padding: 18)
    }
}
