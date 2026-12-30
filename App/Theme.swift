import ConductorCore
import SwiftUI

/// Colour tokens for the active Conductor Web theme. Views read these; they never use literal colours.
/// Each property reads `ThemeStore.shared`, so a view repaints when the theme changes.
@MainActor
enum Theme {
    private static var palette: ThemePalette { ThemeStore.shared.palette }

    static var sidebar: Color { Color(palette.sidebar) }
    static var background: Color { Color(palette.background) }
    static var card: Color { Color(palette.card) }
    static var popover: Color { Color(palette.popover) }
    static var accent: Color { Color(palette.accent) }
    static var code: Color { Color(palette.code) }
    static var border: Color { Color(palette.border) }
    static var foreground: Color { Color(palette.foreground) }
    static var mutedForeground: Color { Color(palette.mutedForeground) }
    static var primary: Color { Color(palette.primary) }
    static var primaryForeground: Color { Color(palette.primaryForeground) }
    static var needsYou: Color { Color(palette.warning) }
    static var success: Color { Color(palette.success) }
    static var destructive: Color { Color(palette.destructive) }

    /// User message bubble: 16% primary over card, with a 28% primary border over the normal border.
    static var userBubbleBackground: Color {
        Color(palette.primary.mixed(with: palette.card, ratio: 0.16))
    }

    static var userBubbleBorder: Color {
        Color(palette.primary.mixed(with: palette.border, ratio: 0.28))
    }

    /// Tinted row for the active theme in the Settings picker.
    static var selectedRowBackground: Color {
        Color(palette.primary.mixed(with: palette.card, ratio: 0.10))
    }

    /// Herdr workspace sub-list: 65% page background mixed with card.
    static var subListBackground: Color {
        Color(palette.background.mixed(with: palette.card, ratio: 0.65))
    }

    /// Active filter pill: primary 16% over card, with a 45% primary border.
    static var pillActiveBackground: Color {
        Color(palette.primary.mixed(with: palette.card, ratio: 0.16))
    }

    static var pillActiveBorder: Color {
        Color(palette.primary.mixed(with: palette.border, ratio: 0.45))
    }

    static var herdrBadgeBackground: Color {
        Color(palette.primary.mixed(with: palette.card, ratio: 0.14))
    }

    static var herdrBadgeBorder: Color {
        Color(palette.primary.mixed(with: palette.border, ratio: 0.35))
    }

    static var tmuxBadgeBackground: Color {
        Color(palette.success.mixed(with: palette.card, ratio: 0.14))
    }

    static var tmuxBadgeBorder: Color {
        Color(palette.success.mixed(with: palette.border, ratio: 0.35))
    }

    static var liveBadgeBackground: Color {
        Color(palette.warning.mixed(with: palette.card, ratio: 0.14))
    }

    static var liveBadgeBorder: Color {
        Color(palette.warning.mixed(with: palette.border, ratio: 0.35))
    }

    /// Selected row in the Existing-session picker: primary 12% over card.
    static var pickRowSelectedBackground: Color {
        Color(palette.primary.mixed(with: palette.card, ratio: 0.12))
    }

    /// Soft shadow under the composer card on the page background.
    static var cardShadow: Color {
        Color.black.opacity(0.12)
    }

    static let panelCornerRadius: CGFloat = 8
    static let controlCornerRadius: CGFloat = 6
}

extension Color {
    init(_ rgb: RGB) {
        self.init(
            .sRGB,
            red: Double(rgb.red) / 255.0,
            green: Double(rgb.green) / 255.0,
            blue: Double(rgb.blue) / 255.0,
            opacity: 1.0
        )
    }
}

extension UIColor {
    convenience init(_ rgb: RGB) {
        self.init(
            red: CGFloat(rgb.red) / 255.0,
            green: CGFloat(rgb.green) / 255.0,
            blue: CGFloat(rgb.blue) / 255.0,
            alpha: 1.0
        )
    }
}
