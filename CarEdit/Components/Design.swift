import SwiftUI

// MARK: - Palette

enum Theme {
    static let accent = Color(red: 0.38, green: 0.58, blue: 1.00)
    static let accentDeep = Color(red: 0.24, green: 0.36, blue: 0.95)
    static let mint = Color(red: 0.38, green: 0.90, blue: 0.82)
    static let amber = Color(red: 1.00, green: 0.78, blue: 0.38)

    static let ink = Color(red: 0.04, green: 0.05, blue: 0.10)
    static let hairline = Color.white.opacity(0.10)

    static var accentGradient: LinearGradient {
        LinearGradient(colors: [accent, accentDeep], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

// MARK: - Background

/// Soft "aurora" backdrop: dark navy with two blurred colour clouds.
/// The glass surfaces above it are what make Liquid Glass read as glass.
struct AuroraBackground: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                Color(red: 0.035, green: 0.045, blue: 0.085)

                Circle()
                    .fill(Theme.accent.opacity(0.55))
                    .frame(width: w * 1.05, height: w * 1.05)
                    .blur(radius: 140)
                    .offset(x: -w * 0.28, y: -h * 0.30)

                Circle()
                    .fill(Theme.mint.opacity(0.28))
                    .frame(width: w * 0.9, height: w * 0.9)
                    .blur(radius: 150)
                    .offset(x: w * 0.34, y: -h * 0.18)

                Circle()
                    .fill(Theme.accentDeep.opacity(0.45))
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

    /// Glass capsule/circle for tappable controls.
    ///
    /// Deliberately *not* `.interactive()`: that variant installs its own touch
    /// handling and swallows the enclosing Button's action, so tapping a glass
    /// button does nothing. The non-interactive glass still renders identically.
    @ViewBuilder
    func glassControl(cornerRadius: CGFloat = 999) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(Theme.hairline, lineWidth: 0.8))
        }
    }

    func cardStroke(_ cornerRadius: CGFloat = 24) -> some View {
        overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 0.8)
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
            .foregroundStyle(.white)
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
        .foregroundStyle(isSelected ? Color.black : Color.white.opacity(0.86))
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background {
            if isSelected {
                Capsule().fill(Color.white.opacity(0.92))
            } else {
                Capsule().fill(Color.white.opacity(0.08))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.10), lineWidth: 0.6))
            }
        }
    }
}

struct MetaLabel: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .medium, design: .rounded))
            .foregroundStyle(.white.opacity(0.52))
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
                .foregroundStyle(.white.opacity(0.9))
            if let count {
                Text("\(count)")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.45))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.white.opacity(0.08)))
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
