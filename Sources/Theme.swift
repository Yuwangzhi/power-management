import SwiftUI

enum AppTheme {
    static let brandCyan = Color(red: 0.03, green: 0.56, blue: 0.68)
    static let brandCyanDark = Color(red: 0.14, green: 0.78, blue: 0.90)

    static let normalIndigo = Color(red: 0.31, green: 0.35, blue: 0.75)
    static let normalIndigoDark = Color(red: 0.53, green: 0.58, blue: 0.98)

    static let warningAmber = Color(red: 0.85, green: 0.47, blue: 0.02)
    static let warningAmberDark = Color(red: 0.98, green: 0.68, blue: 0.18)

    static let dangerRed = Color(red: 0.82, green: 0.18, blue: 0.22)
    static let dangerRedDark = Color(red: 0.96, green: 0.36, blue: 0.38)

    static let healthyGreen = Color(red: 0.08, green: 0.62, blue: 0.35)
    static let healthyGreenDark = Color(red: 0.22, green: 0.82, blue: 0.52)

    static func accent(for scheme: ColorScheme) -> Color {
        scheme == .dark ? brandCyanDark : brandCyan
    }

    static func color(for mode: PowerMode, scheme: ColorScheme) -> Color {
        switch mode {
        case .keepAwake:
            return scheme == .dark ? brandCyanDark : brandCyan
        case .normal:
            return scheme == .dark ? normalIndigoDark : normalIndigo
        case .partial:
            return scheme == .dark ? warningAmberDark : warningAmber
        case .unavailable:
            return scheme == .dark ? dangerRedDark : dangerRed
        }
    }

    static func healthy(for scheme: ColorScheme) -> Color {
        scheme == .dark ? healthyGreenDark : healthyGreen
    }

    static func warning(for scheme: ColorScheme) -> Color {
        scheme == .dark ? warningAmberDark : warningAmber
    }

    static func danger(for scheme: ColorScheme) -> Color {
        scheme == .dark ? dangerRedDark : dangerRed
    }

    static func windowBackground(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.09, green: 0.10, blue: 0.12)
            : Color(red: 0.955, green: 0.963, blue: 0.976)
    }

    static func cardSurface(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.135, green: 0.148, blue: 0.175)
            : Color.white
    }

    static func cardBorder(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.085)
            : Color.black.opacity(0.065)
    }

    static func subtleFill(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.055)
            : Color.black.opacity(0.038)
    }

    static func batterySymbol(percent: Int?, isCharging: Bool) -> String {
        if isCharging { return "battery.100percent.bolt" }
        guard let p = percent else { return "battery.0percent" }
        switch p {
        case 88...: return "battery.100percent"
        case 63..<88: return "battery.75percent"
        case 38..<63: return "battery.50percent"
        case 13..<38: return "battery.25percent"
        default: return "battery.0percent"
        }
    }

    static func batteryColor(percent: Int?, isCharging: Bool, scheme: ColorScheme) -> Color {
        if isCharging { return healthy(for: scheme) }
        guard let p = percent else { return .secondary }
        if p <= 15 { return danger(for: scheme) }
        if p <= 30 { return warning(for: scheme) }
        return healthy(for: scheme)
    }
}

struct SurfaceCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    var cornerRadius: CGFloat = 14
    var borderTint: Color? = nil

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(AppTheme.cardSurface(for: scheme))
                    .shadow(color: Color.black.opacity(scheme == .dark ? 0.24 : 0.045),
                            radius: scheme == .dark ? 10 : 8, x: 0, y: 2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(borderTint ?? AppTheme.cardBorder(for: scheme), lineWidth: 1)
            )
    }
}

extension View {
    func surfaceCard(cornerRadius: CGFloat = 14, borderTint: Color? = nil) -> some View {
        modifier(SurfaceCardModifier(cornerRadius: cornerRadius, borderTint: borderTint))
    }
}

struct StatusPill: View {
    let text: String
    let icon: String?
    let color: Color

    init(_ text: String, icon: String? = nil, color: Color) {
        self.text = text
        self.icon = icon
        self.color = color
    }

    var body: some View {
        HStack(spacing: 5) {
            if let icon = icon {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
            }
            Text(text)
                .font(.system(size: 11.5, weight: .medium))
                .lineLimit(1)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(color.opacity(0.12), in: Capsule())
        .overlay(Capsule().strokeBorder(color.opacity(0.22), lineWidth: 0.75))
    }
}

struct PrimaryActionButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var scheme
    var tintColor: Color? = nil
    var compact: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        let base = tintColor ?? AppTheme.accent(for: scheme)
        let fill: AnyShapeStyle = isEnabled
            ? AnyShapeStyle(
                LinearGradient(
                    colors: [
                        base.opacity(configuration.isPressed ? 0.85 : 1.0),
                        base.opacity(configuration.isPressed ? 0.72 : 0.86)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            : AnyShapeStyle(AppTheme.subtleFill(for: scheme))

        configuration.label
            .font(.system(size: compact ? 12.5 : 13, weight: .semibold))
            .foregroundStyle(isEnabled ? Color.white : Color.secondary.opacity(0.65))
            .padding(.horizontal, compact ? 12 : 16)
            .padding(.vertical, compact ? 7 : 9)
            .background(fill, in: RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous)
                    .strokeBorder(
                        isEnabled ? Color.white.opacity(0.18) : AppTheme.cardBorder(for: scheme),
                        lineWidth: 0.75
                    )
            )
            .shadow(color: isEnabled ? base.opacity(scheme == .dark ? 0.28 : 0.22) : .clear,
                    radius: configuration.isPressed ? 2 : 6, x: 0, y: configuration.isPressed ? 1 : 2)
            .scaleEffect(configuration.isPressed && isEnabled ? 0.985 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct SecondaryActionButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var scheme
    var compact: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        let bg = configuration.isPressed
            ? AppTheme.subtleFill(for: scheme)
            : (scheme == .dark ? Color.white.opacity(isEnabled ? 0.08 : 0.035) : Color.white.opacity(isEnabled ? 0.95 : 0.55))

        configuration.label
            .font(.system(size: compact ? 12.5 : 13, weight: .medium))
            .foregroundStyle(isEnabled ? Color.primary : Color.secondary.opacity(0.55))
            .padding(.horizontal, compact ? 12 : 16)
            .padding(.vertical, compact ? 7 : 9)
            .background(bg, in: RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous)
                    .strokeBorder(
                        isEnabled ? (scheme == .dark ? Color.white.opacity(0.16) : Color.black.opacity(0.14))
                                  : AppTheme.cardBorder(for: scheme),
                        lineWidth: 0.9
                    )
            )
            .shadow(color: isEnabled && scheme == .light ? Color.black.opacity(0.04) : .clear,
                    radius: 3, x: 0, y: 1)
            .scaleEffect(configuration.isPressed && isEnabled ? 0.985 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
