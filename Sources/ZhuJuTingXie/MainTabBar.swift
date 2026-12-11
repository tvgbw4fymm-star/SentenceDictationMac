import SwiftUI

enum MainTab: String, CaseIterable, Identifiable {
    case overview
    case dictation
    case history

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: "Resumen"
        case .dictation: "Dictado"
        case .history: "Historial"
        }
    }

    var icon: String {
        switch self {
        case .overview: "chart.bar.xaxis"
        case .dictation: "waveform.and.mic"
        case .history: "clock.arrow.circlepath"
        }
    }

    var illustration: AppIllustration {
        switch self {
        case .overview: .barChart
        case .dictation: .writing
        case .history: .music
        }
    }

    var help: String {
        switch self {
        case .overview: "Resumen de dictado"
        case .dictation: "Dictado actual"
        case .history: "Historial de dictados"
        }
    }
}

struct MainTabBar: View {
    @Binding var selection: MainTab
    let historyCount: Int
    @Namespace private var selectionNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 3) {
            ForEach(MainTab.allCases) { tab in
                let isSelected = selection == tab
                Button {
                    guard !isSelected else { return }
                    if reduceMotion {
                        selection = tab
                    } else {
                        withAnimation(.easeOut(duration: 0.18)) {
                            selection = tab
                        }
                    }
                } label: {
                    HStack(spacing: 7) {
                        IllustrationIcon(name: tab.illustration, fallbackSize: 11)
                            .frame(width: AppScale.s(20), height: AppScale.s(20))
                            .opacity(isSelected ? 1 : 0.90)
                        Text(tab.title)
                            .font(ZFont.ui(13, weight: .semibold))
                        if tab == .history, historyCount > 0 {
                            Text("\(historyCount)")
                                .font(ZFont.ui(9, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(isSelected ? ZColor.accent : ZColor.textSecondary)
                                .padding(.horizontal, AppScale.s(6))
                                .frame(minWidth: AppScale.s(18), minHeight: AppScale.s(17))
                                .background(
                                    isSelected ? ZColor.accentSoft : ZColor.textPrimary.opacity(0.08),
                                    in: Capsule()
                                )
                        }
                    }
                    .foregroundStyle(isSelected ? ZColor.textPrimary : ZColor.textSecondary)
                    .padding(.horizontal, AppScale.s(14))
                    .frame(height: AppScale.s(32))
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(ZColor.tabSelectionWash)
                                .shadow(color: ZColor.shadow.opacity(0.75), radius: 6, x: 0, y: 2)
                                .matchedGeometryEffect(id: "main-tab-selection", in: selectionNamespace)
                        }
                    }
                    .overlay {
                        if isSelected {
                            Capsule()
                                .strokeBorder(ZColor.border, lineWidth: 1)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
                .help(tab.help)
            }
        }
        .padding(AppScale.s(4))
        .background {
            Capsule().fill(.thinMaterial)
            Capsule().fill(ZColor.tabBarWash)
        }
        .overlay {
            Capsule().strokeBorder(ZColor.border, lineWidth: 1)
        }
        .glassEffect(.clear.interactive(), in: .capsule)
        .shadow(color: ZColor.shadow, radius: 14, x: 0, y: 5)
        .fixedSize()
    }
}
