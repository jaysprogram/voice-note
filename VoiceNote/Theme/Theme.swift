import AppKit
import SwiftUI

/// Clean white + green palette with neutral grays, laid out like chatgpt.com / claude.ai.
enum Theme {
    static let background = Color(light: 0xFFFFFF, dark: 0x212121)
    static let sidebar = Color(light: 0xF9F9F9, dark: 0x171717)
    static let surface = Color(light: 0xFFFFFF, dark: 0x2F2F2F)
    static let border = Color(light: 0xE5E5E5, dark: 0x3A3A3A)
    static let hover = Color(light: 0xEFEFEF, dark: 0x2A2A2A)
    static let selected = Color(light: 0xE8E8E8, dark: 0x303030)
    static let bubble = Color(light: 0xF2F2F2, dark: 0x323232)

    static let textPrimary = Color(light: 0x0D0D0D, dark: 0xECECEC)
    static let textSecondary = Color(light: 0x5D5D5D, dark: 0xB4B4B4)
    // Meets 4.5:1 contrast on the background in both appearances (dates, timestamps, hints).
    static let textTertiary = Color(light: 0x767676, dark: 0x949494)

    static let accent = Color(light: 0x10A37F, dark: 0x19C37D)
    static let recording = Color(light: 0xE5484D, dark: 0xFF6369)

    static let speakerColors: [Color] = [
        Color(light: 0x3E7BD6, dark: 0x6AA0F0),
        Color(light: 0xD08A1E, dark: 0xF0B24A),
        Color(light: 0x9A5BD3, dark: 0xB98AEA),
        Color(light: 0x5F6B7A, dark: 0x9AA6B5),
        Color(light: 0xC2477B, dark: 0xE87AA6),
        Color(light: 0x2B9AA8, dark: 0x4FC4D2),
    ]

    static func speakerColor(_ index: Int) -> Color {
        speakerColors[abs(index) % speakerColors.count]
    }

    /// Serif display font (New York), used for headings like claude.ai.
    static func serif(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light)
        })
    }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

/// Hover-aware rounded row background used throughout the sidebar and menus.
struct HoverBackground: ViewModifier {
    var isSelected = false
    var cornerRadius: CGFloat = 8
    @State private var isHovering = false

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(isSelected ? Theme.selected : isHovering ? Theme.hover : .clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .onHover { isHovering = $0 }
    }
}

extension View {
    func hoverBackground(isSelected: Bool = false, cornerRadius: CGFloat = 8) -> some View {
        modifier(HoverBackground(isSelected: isSelected, cornerRadius: cornerRadius))
    }

    /// Rounded "composer" card: white surface, hairline border, soft shadow.
    func composerCard(cornerRadius: CGFloat = 22, shadow: Bool = true) -> some View {
        background(Theme.surface, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(Theme.border))
            .shadow(color: .black.opacity(shadow ? 0.06 : 0), radius: 14, y: 4)
    }
}

extension TimeInterval {
    /// "4:05" or "1:02:09".
    var clockString: String {
        let total = Int(self.rounded(.down))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// "42 min" / "1 hr 5 min".
    var durationString: String {
        let minutes = Int((self / 60).rounded())
        if minutes < 1 { return "<1 min" }
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) hr" : "\(minutes / 60) hr \(minutes % 60) min"
    }
}
