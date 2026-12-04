import SwiftUI
import UIKit

// MARK: - Palette

enum Theme {
    static let accent = Color(red: 0.38, green: 0.58, blue: 1.00)
    static let accentDeep = Color(red: 0.24, green: 0.36, blue: 0.95)
    static let mint = Color(red: 0.38, green: 0.90, blue: 0.82)
    static let amber = Color(red: 1.00, green: 0.78, blue: 0.38)
    static let danger = Color(red: 0.86, green: 0.26, blue: 0.30)

    /// A colour that resolves differently in light and dark appearance.
    static func adaptive(dark: Color, light: Color) -> Color {
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light)
        })
    }

    static let textPrimary = adaptive(
        dark: Color.white.opacity(0.96),
        light: Color(red: 0.09, green: 0.11, blue: 0.19)
    )
    static let textSecondary = adaptive(
        dark: Color.white.opacity(0.58),
        light: Color(red: 0.31, green: 0.35, blue: 0.46)
    )
    static let textTertiary = adaptive(
        dark: Color.white.opacity(0.36),
        light: Color(red: 0.47, green: 0.51, blue: 0.61)
    )
    static let cardFill = adaptive(
        dark: Color.white.opacity(0.055),
        light: Color.white.opacity(0.66)
    )
    static let cardStroke = adaptive(
        dark: Color.white.opacity(0.07),
        light: Color.black.opacity(0.05)
    )
    static let controlFill = adaptive(
        dark: Color.white.opacity(0.08),
        light: Color.black.opacity(0.05)
    )
    static let hairline = adaptive(
        dark: Color.white.opacity(0.12),
        light: Color.black.opacity(0.08)
    )
    static let chipSelectedFill = adaptive(
        dark: Color.white.opacity(0.92),
        light: Color(red: 0.11, green: 0.14, blue: 0.27)
    )
    static let chipSelectedText = adaptive(
        dark: Color.black.opacity(0.86),
        light: Color.white
    )
    /// Frosted chrome (section headers) that has to stay readable while content scrolls under it.
    static let chrome = adaptive(
        dark: Color(red: 0.035, green: 0.045, blue: 0.085).opacity(0.55),
        light: Color(red: 0.96, green: 0.97, blue: 1.0).opacity(0.72)
    )

    static var accentGradient: LinearGradient {
        LinearGradient(colors: [accent, accentDeep], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

// MARK: - Background

/// Soft "aurora" backdrop. Dark: deep navy with two blurred colour clouds.
/// Light: near-white with pastel clouds, so the glass surfaces above it read as frosted glass.
struct AuroraBackground: View {
    @Environment(\.colorScheme) private var scheme

    private var isDark: Bool { scheme == .dark }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                (isDark
                    ? Color(red: 0.035, green: 0.045, blue: 0.085)
                    : Color(red: 0.955, green: 0.965, blue: 1.0))

                Circle()
                    .fill(Theme.accent.opacity(isDark ? 0.55 : 0.30))
                    .frame(width: w * 1.05, height: w * 1.05)
                    .blur(radius: 140)
                    .offset(x: -w * 0.28, y: -h * 0.30)

                Circle()
                    .fill(Theme.mint.opacity(isDark ? 0.28 : 0.24))
                    .frame(width: w * 0.9, height: w * 0.9)
                    .blur(radius: 150)
                    .offset(x: w * 0.34, y: -h * 0.18)

                Circle()
                    .fill((isDark ? Theme.accentDeep : Theme.amber).opacity(isDark ? 0.45 : 0.18))
                    .frame(width: w * 0.85, height: w * 0.85)
                    .blur(radius: 160)
                    .offset(x: w * 0.10, y: h * 0.42)
            }
            .ignoresSafeArea()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

// MARK: - Glass

extension View {
    /// A rounded glass panel that falls back to ultra-thin material before iOS 26.
    @ViewBuilder
    func glassPanel(cornerRadius: CGFloat = 24, tint: Color? = nil) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(iOS 26.0, *) {
            if let tint {
                self.glassEffect(.regular.tint(tint), in: shape)
            } else {
                self.glassEffect(.regular, in: shape)
            }
        } else {
            self
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(Theme.hairline, lineWidth: 0.8))
        }
    }

    /// Frosted capsule/circle for tappable controls.
    ///
    /// Uses material rather than `glassEffect`: attaching the glass effect to a
    /// Button's label makes the glass layer swallow the tap, so icon buttons
    /// render but never fire. Material looks near-identical over the aurora and
    /// keeps hit testing intact.
    func glassControl(cornerRadius: CGFloat = 999) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return self
            .background(.ultraThinMaterial, in: shape)
            .overlay(shape.strokeBorder(Theme.cardStroke, lineWidth: 0.8))
    }

    /// Frosted card for content that hosts system menus / buttons.
    /// `glassEffect` is a compositing layer that does not survive the snapshot a
    /// `Menu` takes of its anchor, which made the row's icon and title vanish while
    /// the menu was open.
    func frostedPanel(cornerRadius: CGFloat = 24) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return self
            .background(.ultraThinMaterial, in: shape)
            .overlay(shape.strokeBorder(Theme.cardStroke, lineWidth: 0.8))
    }

    /// Frosted card for dialogs that contain buttons. Material instead of `glassEffect`:
    /// glass layers have been swallowing taps on this iOS build.
    func dialogPanel(cornerRadius: CGFloat = 24) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return self
            .background(.ultraThinMaterial, in: shape)
            .overlay(shape.strokeBorder(Theme.cardStroke, lineWidth: 0.8))
            .shadow(color: .black.opacity(0.28), radius: 30, y: 12)
    }

    func cardStroke(_ cornerRadius: CGFloat = 24) -> some View {
        overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Theme.cardStroke, lineWidth: 0.8)
        )
    }
}

// MARK: - Buttons

struct PrimaryActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .frame(height: 50)
            .background(Theme.accentGradient, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 0.8))
            .shadow(color: Theme.accentDeep.opacity(0.45), radius: 18, y: 8)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.8), value: configuration.isPressed)
    }
}

struct GlassIconButtonStyle: ButtonStyle {
    var size: CGFloat = 40
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Theme.textPrimary)
            .frame(width: size, height: size)
            .glassControl(cornerRadius: size / 2)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: configuration.isPressed)
    }
}

// MARK: - Small pieces

struct ChipLabel: View {
    let text: String
    var systemImage: String? = nil
    var isSelected: Bool = false

    var body: some View {
        HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage).font(.system(size: 11, weight: .semibold))
            }
            Text(text).font(.system(size: 13, weight: .medium))
        }
        .foregroundStyle(isSelected ? Theme.chipSelectedText : Theme.textSecondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background {
            if isSelected {
                Capsule().fill(Theme.chipSelectedFill)
            } else {
                Capsule().fill(Theme.controlFill)
                    .overlay(Capsule().strokeBorder(Theme.cardStroke, lineWidth: 0.6))
            }
        }
    }
}

struct MetaLabel: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .medium, design: .rounded))
            .foregroundStyle(Theme.textTertiary)
    }
}

struct SectionTitleRow: View {
    let title: String
    var count: Int? = nil
    var systemImage: String? = nil

    var body: some View {
        HStack(spacing: 8) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.accent)
            }
            Text(title)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
            if let count {
                Text("\(count)")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Theme.controlFill))
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Formatting

enum Format {
    static let byteFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowedUnits = [.useKB, .useMB, .useGB]
        return f
    }()

    static func bytes(_ count: Int) -> String {
        byteFormatter.string(fromByteCount: Int64(count))
    }

    static func bytes(_ count: Int64) -> String {
        byteFormatter.string(fromByteCount: count)
    }

    static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f
    }()

    static func date(_ date: Date) -> String {
        relative.localizedString(for: date, relativeTo: Date())
    }

    static func size(_ size: CGSize) -> String {
        "\(Int(size.width.rounded())) × \(Int(size.height.rounded()))"
    }
}
