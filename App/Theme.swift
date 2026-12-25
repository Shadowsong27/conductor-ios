import SwiftUI

enum Theme {
    static let background = Color(hex: 0x09090B)
    static let card = Color(hex: 0x18181B)
    static let elevated = Color(hex: 0x27272A)
    static let border = Color.white.opacity(0.10)
    static let foreground = Color(hex: 0xFAFAFA)
    static let mutedForeground = Color(hex: 0x9F9FA9)
    static let primary = Color(hex: 0xE4E4E7)
    static let needsYou = Color(hex: 0xE9B949)
    static let success = Color(hex: 0x4DAB9A)
    static let destructive = Color(hex: 0xFF6467)
    static let panelCornerRadius: CGFloat = 8
    static let controlCornerRadius: CGFloat = 6
}

extension Color {
    init(hex: UInt32) {
        let red = Double((hex >> 16) & 0xFF) / 255.0
        let green = Double((hex >> 8) & 0xFF) / 255.0
        let blue = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: 1.0)
    }
}
