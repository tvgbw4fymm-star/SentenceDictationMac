import SwiftUI
import AppKit

// MARK: - Tokens

enum AppScale {
    /// Global reading/UI scale. Change this single value to resize the app.
    static let factor: CGFloat = 1.1
    static func s(_ value: CGFloat) -> CGFloat { value * factor }
}

enum ZSpace {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
    static let xxxl: CGFloat = 48
}

enum ZRadius {
    static let control: CGFloat = 11
    static let card: CGFloat = 20
    static let panel: CGFloat = 28
}

enum ZColor {
    static func adaptive(_ light: UInt32, _ dark: UInt32,
                         lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                           green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255,
                           alpha: isDark ? darkAlpha : lightAlpha)
        })
    }

    /// Keep text crisp over bright translucent glass while staying gentle on the eye.
    static let textPrimary = adaptive(0x141D30, 0xF5F7FC,
                                      lightAlpha: 0.90, darkAlpha: 0.92)
    static let textSecondary = adaptive(0x3B4962, 0xCAD2E2,
                                        lightAlpha: 0.78, darkAlpha: 0.78)
    static let textTertiary = adaptive(0x58667D, 0xA2AEC2,
                                       lightAlpha: 0.64, darkAlpha: 0.64)
    static let accent = adaptive(0x2F5EE0, 0x8EB2FF)
    static let onAccent = adaptive(0xFFFFFF, 0x0B1428)
    static let playFill = adaptive(0x30343B, 0xE6E2DB)
    static let onPlayFill = adaptive(0xF9F6EF, 0x171A20)
    static let accentSoft = adaptive(0x345FC8, 0xA6C2FF, lightAlpha: 0.13, darkAlpha: 0.20)
    static let success = adaptive(0x1E7B54, 0x74D4A2)
    static let successSoft = adaptive(0x2E8A64, 0x74D4A2, lightAlpha: 0.13, darkAlpha: 0.18)
    static let warning = adaptive(0x9A6118, 0xF2C079)
    static let warningSoft = adaptive(0xB77A2B, 0xF2C079, lightAlpha: 0.14, darkAlpha: 0.18)
    static let error = adaptive(0xA83A41, 0xF0A0A5)
    static let errorSoft = adaptive(0xC04B52, 0xF0A0A5, lightAlpha: 0.13, darkAlpha: 0.18)
    static let cardWash = adaptive(0xFFFFFF, 0x18202E, lightAlpha: 0.54, darkAlpha: 0.42)
    static let tabBarWash = adaptive(0xFFFFFF, 0x1A2232, lightAlpha: 0.44, darkAlpha: 0.42)
    static let tabSelectionWash = adaptive(0xFFFFFF, 0xFFFFFF, lightAlpha: 0.86, darkAlpha: 0.16)
    static let fieldWash = adaptive(0xFFFFFF, 0x0F141E, lightAlpha: 0.80, darkAlpha: 0.72)
    static let border = adaptive(0xFFFFFF, 0xFFFFFF, lightAlpha: 0.78, darkAlpha: 0.16)
    static let subtleBorder = adaptive(0x1E2D47, 0xFFFFFF, lightAlpha: 0.11, darkAlpha: 0.13)
    static let shadow = adaptive(0x1B2B4A, 0x000000, lightAlpha: 0.11, darkAlpha: 0.42)
    static let sidebarWash = adaptive(0xFFFFFF, 0x0B101A, lightAlpha: 0.26, darkAlpha: 0.34)
    static let windowVeilTop = adaptive(0xFFFFFF, 0x111724, lightAlpha: 0.34, darkAlpha: 0.24)
    static let windowVeilBottom = adaptive(0xEEF4FF, 0x0A0E17, lightAlpha: 0.24, darkAlpha: 0.30)
    static let selectionWash = adaptive(0x345FC8, 0xFFFFFF, lightAlpha: 0.11, darkAlpha: 0.11)
    static let hoverWash = adaptive(0xFFFFFF, 0xFFFFFF, lightAlpha: 0.42, darkAlpha: 0.08)

    static let auroraBlue = adaptive(0xB9D1F6, 0x1E3154)
    static let auroraPink = adaptive(0xF3C4D1, 0x4B2134)
    static let auroraLavender = adaptive(0xDDD0F0, 0x30274B)
    static let auroraPeach = adaptive(0xF7D8BD, 0x4B3824)
}

enum ZFont {
    static let family = "LXGW WenKai Light"

    private static func uiFontName(for weight: Font.Weight) -> String {
        switch weight {
        case .ultraLight, .thin, .light, .regular:
            return "Inter-Regular"
        case .medium:
            return "Inter-Medium"
        case .semibold:
            return "Inter-SemiBold"
        case .bold, .heavy, .black:
            return "Inter-Bold"
        default:
            return "Inter-Regular"
        }
    }

    static func ui(_ size: CGFloat, weight: Font.Weight = .regular,
                   design: Font.Design = .default) -> Font {
        .custom(uiFontName(for: weight), size: AppScale.s(size))
    }

    static func spanish(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .custom(uiFontName(for: weight), size: AppScale.s(size))
    }

    static func editorMono(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .custom("JetBrains Mono", size: AppScale.s(size)).weight(weight)
    }

    static let pageTitle = ui(28, weight: .semibold)
    static let pageSubtitle = ui(13)
    static let sectionTitle = ui(19, weight: .semibold)
    static let cardTitle = ui(16, weight: .semibold)
    static let body = ui(14)
    static let callout = ui(13)
    static let caption = ui(12)
    static let eyebrow = ui(11, weight: .medium)
}

// MARK: - Background

/// Quiet, blurred aurora used only as environmental light. The practice surface
/// itself remains high-contrast and mostly opaque.
struct AuroraBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            LinearGradient(
                colors: colorScheme == .dark
                    ? [Color(red: 0.050, green: 0.064, blue: 0.099),
                       Color(red: 0.071, green: 0.082, blue: 0.132)]
                    : [Color(red: 0.948, green: 0.963, blue: 0.994),
                       Color(red: 0.902, green: 0.925, blue: 0.971)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                ZStack {
                    blob(ZColor.auroraBlue.opacity(colorScheme == .dark ? 0.90 : 0.76),
                         size: w * 0.82)
                        .offset(x: -w * 0.32, y: -h * 0.38)
                    blob(ZColor.auroraPink.opacity(colorScheme == .dark ? 0.62 : 0.58),
                         size: w * 0.68)
                        .offset(x: w * 0.37, y: -h * 0.15)
                    blob(ZColor.auroraLavender.opacity(colorScheme == .dark ? 0.64 : 0.66),
                         size: w * 0.72)
                        .offset(x: -w * 0.25, y: h * 0.48)
                    blob(ZColor.auroraPeach.opacity(colorScheme == .dark ? 0.44 : 0.48),
                         size: w * 0.60)
                        .offset(x: w * 0.35, y: h * 0.44)
                }
                .frame(width: w, height: h)
            }

            LinearGradient(
                colors: [
                    Color.white.opacity(colorScheme == .dark ? 0.01 : 0.12),
                    Color.clear,
                    Color.black.opacity(colorScheme == .dark ? 0.13 : 0.015)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func blob(_ color: Color, size: CGFloat) -> some View {
        Circle()
            .fill(RadialGradient(colors: [color, color.opacity(0)],
                                 center: .center,
                                 startRadius: 0,
                                 endRadius: size * 0.5))
            .frame(width: size, height: size)
            .blur(radius: 64)
    }
}

// MARK: - Surfaces and controls

struct GlassCard: ViewModifier {
    var radius: CGFloat = ZRadius.card
    var padding: CGFloat = ZSpace.xl
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(.thinMaterial)
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(ZColor.cardWash)
            }
            .glassEffect(.clear, in: .rect(cornerRadius: radius))
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                ZColor.border,
                                ZColor.border.opacity(colorScheme == .dark ? 0.45 : 0.52),
                                ZColor.subtleBorder
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            }
            .shadow(color: ZColor.shadow, radius: 20, x: 0, y: 8)
    }
}

extension View {
    func glassCard(radius: CGFloat = ZRadius.card, padding: CGFloat = ZSpace.xl) -> some View {
        modifier(GlassCard(radius: radius, padding: padding))
    }
}

struct AppPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(ZFont.ui(13, weight: .semibold))
            .foregroundStyle(ZColor.onAccent)
            .padding(.horizontal, 16)
            .frame(minHeight: 34)
            .background(ZColor.accent, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.26), lineWidth: 1))
            .glassEffect(.regular.tint(ZColor.accent.opacity(0.32)).interactive(), in: .capsule)
            .opacity(isEnabled ? 1 : 0.42)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

struct AppQuietButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(ZFont.ui(13, weight: .medium))
            .foregroundStyle(ZColor.textPrimary)
            .padding(.horizontal, 13)
            .frame(minHeight: 34)
            .background(ZColor.cardWash, in: Capsule())
            .overlay(Capsule().strokeBorder(ZColor.subtleBorder, lineWidth: 1))
            .glassEffect(.clear.interactive(), in: .capsule)
            .opacity(isEnabled ? 1 : 0.38)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

struct AppIconButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var size: CGFloat = 36
    var selected = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(selected ? ZColor.accent : ZColor.textSecondary)
            .frame(width: size, height: size)
            .background(ZColor.cardWash, in: Circle())
            .overlay(Circle().strokeBorder(selected ? ZColor.accent.opacity(0.3) : ZColor.subtleBorder,
                                           lineWidth: 1))
            .glassEffect(.clear.interactive(), in: .circle)
            .opacity(isEnabled ? 1 : 0.36)
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Circle())
    }
}

struct TonePill: View {
    enum Tone { case neutral, accent, success, warning, error }

    let text: String
    var icon: String? = nil
    var tone: Tone = .neutral

    private var foreground: Color {
        switch tone {
        case .neutral: ZColor.textSecondary
        case .accent: ZColor.accent
        case .success: ZColor.success
        case .warning: ZColor.warning
        case .error: ZColor.error
        }
    }

    private var background: Color {
        switch tone {
        case .neutral: ZColor.textPrimary.opacity(0.06)
        case .accent: ZColor.accentSoft
        case .success: ZColor.successSoft
        case .warning: ZColor.warningSoft
        case .error: ZColor.errorSoft
        }
    }

    var body: some View {
        HStack(spacing: 5) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
            }
            Text(text)
                .font(ZFont.caption.weight(.medium))
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(background, in: Capsule())
        .overlay(Capsule().strokeBorder(foreground.opacity(0.16), lineWidth: 0.8))
    }
}

struct ThinProgressBar: View {
    let value: Double
    var tint: Color = ZColor.accent
    var height: CGFloat = 5

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(ZColor.textPrimary.opacity(0.09))
                Capsule()
                    .fill(tint)
                    .frame(width: max(height, geo.size.width * min(max(value, 0), 1)))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

struct EmptyArtwork: View {
    var symbol: String = "waveform.and.mic"

    var body: some View {
        ZStack {
            Circle()
                .fill(ZColor.accentSoft)
                .frame(width: 92, height: 92)
            Circle()
                .strokeBorder(ZColor.accent.opacity(0.18), lineWidth: 1)
                .frame(width: 116, height: 116)
            IllustrationIcon(name: .writing, fallbackSize: 32)
                .frame(width: 80, height: 80)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Native window glass

/// The whole-window frosted glass. Transparency is kept low (~10% raw alpha
/// bleed, half of the previous 20%) so desktop colors glow through smoothly
/// without sharp background text bleeding through.
struct FrostedGlassBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        view.state = .active
        view.isEmphasized = false
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.clear.cgColor
        view.alphaValue = 0.90
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = .underWindowBackground
        nsView.blendingMode = .behindWindow
        nsView.state = .active
        nsView.isEmphasized = false
        nsView.alphaValue = 0.90
    }
}

/// Native Liquid Glass layer under the quiet aurora, matching the prototype's
/// hierarchy without copying its dashboard content.
struct WindowGlassBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSGlassEffectView {
        let glass = NSGlassEffectView()
        glass.style = .clear
        glass.tintColor = .clear
        if #available(macOS 27.0, *) {
            glass.effectIsInteractive = false
        }
        glass.cornerRadius = 0
        return glass
    }

    func updateNSView(_ nsView: NSGlassEffectView, context: Context) {
        nsView.style = .clear
        nsView.tintColor = .clear
    }
}

struct WindowChromeConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async {
            configure(window: view.window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            configure(window: nsView.window)
        }
    }

    private func configure(window: NSWindow?) {
        guard let window else { return }
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.styleMask.insert(.fullSizeContentView)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.minSize = NSSize(width: 980, height: 680)
        window.title = "Dictado"
        window.contentView?.wantsLayer = true
    }
}

// MARK: - Formatting

enum ZFormat {
    static func time(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "0:00" }
        let total = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    static func percent(_ value: Double) -> String {
        "\(Int((min(max(value, 0), 1) * 100).rounded()))%"
    }

    static func dateTime(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }
}
