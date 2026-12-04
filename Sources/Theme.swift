import AppKit
import SwiftUI

enum Palette {
    static let bg = Color(.sRGB, red: 0.075, green: 0.071, blue: 0.063, opacity: 1)
    static let sidebar = Color(.sRGB, red: 0.102, green: 0.094, blue: 0.084, opacity: 1)
    static let ink = Color(.sRGB, red: 0.96, green: 0.94, blue: 0.90, opacity: 1)
    static let mute = Color(.sRGB, red: 0.64, green: 0.60, blue: 0.54, opacity: 1)
    static let faint = Color.white.opacity(0.06)
    static let line = Color.white.opacity(0.08)
    static let brass = Color(.sRGB, red: 0.91, green: 0.66, blue: 0.38, opacity: 1)
    static let nsBg = NSColor(srgbRed: 0.075, green: 0.071, blue: 0.063, alpha: 1)
}

struct Mark: View {
    var size: CGFloat = 28

    var body: some View {
        ZStack {
            Circle()
                .stroke(Palette.brass.opacity(0.9), lineWidth: max(1, size * 0.045))
            RoundedRectangle(cornerRadius: size * 0.04, style: .continuous)
                .fill(Palette.brass)
                .frame(width: size * 0.055, height: size * 0.42)
                .shadow(color: Palette.brass.opacity(0.85), radius: size * 0.12)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct SectionLabel: View {
    var text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Palette.mute)
    }
}

struct BrassButton: View {
    var title: String
    var systemImage: String?
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage)
                }
                Text(title)
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color.black.opacity(0.88))
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Palette.brass, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Palette.ink)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(Palette.faint, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .opacity(configuration.isPressed ? 0.62 : 1)
    }
}

struct ChipButtonStyle: ButtonStyle {
    var on: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .monospacedDigit()
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .foregroundStyle(on ? Color.black.opacity(0.88) : Palette.ink)
            .background(on ? Palette.brass : Palette.faint, in: Capsule())
            .opacity(configuration.isPressed ? 0.72 : 1)
    }
}

struct KeyCap: View {
    var text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Palette.faint, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .stroke(Palette.line, lineWidth: 1)
            )
    }
}
