import SwiftUI
import CoreText

/// Ukur's language: black, off-white, grey, hairlines, one blue accent.
/// Blue shows "busy now" or "changed", mostly as small squares. Nothing turns red or green.
enum Theme {
    static let bg = Color.black
    static let text = Color(hex: 0xF2F2F2)
    static let textDim = Color(hex: 0x8B8B8B)
    static let accent = Color(hex: 0x7C7CFF)
    /// Hairlines between sections, and the outline of secondary pills.
    static let line = Color.white.opacity(0.14)
    /// Something empty: a frame not previewed yet, a dot not reached.
    static let faint = Color.white.opacity(0.14)

    /// Words you can choose but haven't, and a setting at 0.
    static let off = Color(hex: 0x6E6E6E)

    static func registerFonts() {
        guard let dir = Bundle.main.url(forResource: "Fonts", withExtension: nil),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        else { return }
        CTFontManagerRegisterFontURLs(files as CFArray, .process, true, nil)
    }
}

extension Font {
    static func geist(_ size: CGFloat) -> Font { .custom("Geist-Regular", size: size) }
    static func pixel(_ size: CGFloat) -> Font { .custom("GeistPixel-Regular", size: size) }
    static let s = Font.geist(12)
    static let m = Font.geist(16)
    static let l = Font.geist(24)
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
