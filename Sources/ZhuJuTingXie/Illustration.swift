import SwiftUI
import AppKit

enum AppIllustration: String, CaseIterable {
    case barChart = "bar-chart"
    case battery
    case marketing
    case music
    case today
    case verified
    case writing

    var fallbackSymbol: String {
        switch self {
        case .barChart: "chart.bar.xaxis"
        case .battery: "battery.75percent"
        case .marketing: "megaphone"
        case .music: "music.note"
        case .today: "sun.max"
        case .verified: "checkmark.seal"
        case .writing: "pencil.line"
        }
    }
}

struct IllustrationIcon: View {
    let name: AppIllustration
    var fallbackSize: CGFloat = 14

    var body: some View {
        if let image {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .brightness(0.03)
                .saturation(1.08)
                .accessibilityHidden(true)
        } else {
            Image(systemName: name.fallbackSymbol)
                .font(.system(size: fallbackSize, weight: .medium))
                .accessibilityHidden(true)
        }
    }

    private var image: NSImage? {
        guard let url = Bundle.main.url(
            forResource: name.rawValue,
            withExtension: "png",
            subdirectory: "Icons"
        ) else { return nil }
        return NSImage(contentsOf: url)
    }
}
