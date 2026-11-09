import SwiftUI

/// Colors from the design canvas (light / dark).
enum Palette {
    static let chrome = Color(light: 0xF7F7F9, dark: 0x242427)
    static let border = Color(light: 0xE8E8ED, dark: 0x34343A)
    static let text = Color(light: 0x1D1D1F, dark: 0xECECEF)
    static let sub = Color(light: 0x636368, dark: 0xA3A3AA)
    static let track = Color(light: 0xECECF1, dark: 0x3A3A40)
    static let kindIcon = Color(light: 0x3A3A3F, dark: 0xECECEF)
    static let green = Color(light: 0x1B7A36, dark: 0x4CC46E)
    static let red = Color(light: 0xC0291B, dark: 0xFF7262)
    static let gray = Color(light: 0x8E8E93, dark: 0x8E8E95)
    static let amberRing = Color(light: 0xD18A00, dark: 0xE9A23B)
    static let amberText = Color(light: 0x8A5A00, dark: 0xF5B940)
    static let dropZone = Color(light: 0xC7C7CC, dark: 0x48484D)
    static let orange = Color(hex: 0xD9641E)
    static let purple = Color(hex: 0x7357E8)
}

extension TorrentItem.Status {
    /// Ring and label color. Status is always repeated in words (PRD: "Цвет = смысл").
    func color(accent: Color) -> Color {
        switch self {
        case .metadata, .downloading: accent
        case .checking: Palette.amberRing
        case .paused: Palette.gray
        case .seeding, .done: Palette.green
        case .error: Palette.red
        }
    }

    func labelColor(accent: Color) -> Color {
        switch self {
        case .checking: Palette.amberText
        case .paused: Palette.sub
        default: color(accent: accent)
        }
    }
}

extension TorrentItem.Kind {
    var symbol: String {
        switch self {
        case .disc: "opticaldisc"
        case .video: "play.rectangle"
        case .archive: "archivebox"
        }
    }

    var tint: Color {
        switch self {
        case .disc: Palette.purple
        case .video: Palette.orange
        case .archive: Palette.purple
        }
    }
}
