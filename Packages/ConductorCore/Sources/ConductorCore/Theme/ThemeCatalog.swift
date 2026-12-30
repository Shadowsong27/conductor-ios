import Foundation

/// Whether a theme is a light or a dark theme.
public enum ThemeKind: String, Sendable, Equatable, CaseIterable {
    case light
    case dark
}

/// The user's appearance choice. `system` follows the phone.
public enum ThemeMode: String, Sendable, Equatable, CaseIterable {
    case system
    case light
    case dark
}

/// The 17 Conductor Web themes. Raw values are the web ids.
public enum ThemeID: String, Sendable, Equatable, CaseIterable {
    case notionLight = "notion-light"
    case obsidianLight = "obsidian-light"
    case solarizedLight = "solarized-light"
    case catppuccinLatte = "catppuccin-latte"
    case gruvboxLight = "gruvbox-light"
    case rosePineDawn = "rose-pine-dawn"
    case notionDark = "notion-dark"
    case obsidianDark = "obsidian-dark"
    case solarizedDark = "solarized-dark"
    case catppuccinFrappe = "catppuccin-frappe"
    case catppuccinMacchiato = "catppuccin-macchiato"
    case catppuccinMocha = "catppuccin-mocha"
    case gruvboxDark = "gruvbox-dark"
    case rosePine = "rose-pine"
    case nord
    case dracula
    case tokyoNight = "tokyo-night"

    public var palette: ThemePalette {
        ThemeCatalog.palette(for: self)
    }
}

/// An sRGB colour with 8-bit channels.
public struct RGB: Sendable, Equatable {
    public let red: UInt8
    public let green: UInt8
    public let blue: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// Builds a colour from six hex digits, with or without a leading `#`.
    public init(hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        let value = UInt32(digits, radix: 16) ?? 0
        self.init(
            red: UInt8((value >> 16) & 0xFF),
            green: UInt8((value >> 8) & 0xFF),
            blue: UInt8(value & 0xFF)
        )
    }

    /// Mixes two colours per channel on sRGB bytes. `ratio` is the share of `self`, from 0 to 1.
    public func mixed(with other: RGB, ratio: Double) -> RGB {
        func channel(_ mine: UInt8, _ theirs: UInt8) -> UInt8 {
            let value = Double(mine) * ratio + Double(theirs) * (1 - ratio)
            return UInt8(min(255, max(0, value.rounded())))
        }
        return RGB(
            red: channel(red, other.red),
            green: channel(green, other.green),
            blue: channel(blue, other.blue)
        )
    }
}

/// One Conductor Web theme: its name and the colour tokens from `index.css`.
public struct ThemePalette: Sendable, Equatable {
    public let id: ThemeID
    public let name: String
    public let kind: ThemeKind
    public let sidebar: RGB
    public let background: RGB
    public let card: RGB
    public let popover: RGB
    public let foreground: RGB
    public let mutedForeground: RGB
    public let border: RGB
    public let accent: RGB
    public let primary: RGB
    public let primaryForeground: RGB
    public let code: RGB
    public let success: RGB
    public let warning: RGB
    public let destructive: RGB
    public let commentProcessing: RGB

    /// `columns` holds 15 hex values, separated by spaces, in this order:
    /// sidebar, background, card, popover, foreground, muted-foreground, border,
    /// accent, primary, primary-foreground, code, success, warning, destructive,
    /// comment-processing.
    init(id: ThemeID, name: String, kind: ThemeKind, columns: String) {
        let values = columns.split(separator: " ").map { RGB(hex: String($0)) }
        precondition(values.count == 15, "Theme \(id.rawValue) needs 15 colour columns")
        self.id = id
        self.name = name
        self.kind = kind
        sidebar = values[0]
        background = values[1]
        card = values[2]
        popover = values[3]
        foreground = values[4]
        mutedForeground = values[5]
        border = values[6]
        accent = values[7]
        primary = values[8]
        primaryForeground = values[9]
        code = values[10]
        success = values[11]
        warning = values[12]
        destructive = values[13]
        commentProcessing = values[14]
    }
}

/// The selected light theme, dark theme and mode. The rules follow the web's `state.ts`.
public struct ThemeSelection: Sendable, Equatable {
    public var mode: ThemeMode
    public var light: ThemeID
    public var dark: ThemeID

    /// The default for a new install: follow the phone, Notion Light by day and Catppuccin Frappé at night.
    public static let `default` = ThemeSelection(
        mode: .system,
        light: .notionLight,
        dark: .catppuccinFrappe
    )

    public init(mode: ThemeMode, light: ThemeID, dark: ThemeID) {
        self.mode = mode
        self.light = light
        self.dark = dark
    }

    /// The theme to paint. System follows `systemIsDark`; Light and Dark ignore it.
    public func resolve(systemIsDark: Bool) -> ThemeID {
        switch mode {
        case .light:
            return light
        case .dark:
            return dark
        case .system:
            return systemIsDark ? dark : light
        }
    }

    /// Chooses a theme for its own slot. In Light or Dark mode the mode follows the theme's kind.
    /// In System mode the mode stays System.
    public func select(_ id: ThemeID) -> ThemeSelection {
        var next = self
        switch id.palette.kind {
        case .light:
            next.light = id
            if mode != .system { next.mode = .light }
        case .dark:
            next.dark = id
            if mode != .system { next.mode = .dark }
        }
        return next
    }
}

/// The 17 palettes in the web's order: the 6 light themes first, then the 11 dark ones.
public enum ThemeCatalog {
    public static let palettes: [ThemePalette] = [
        // Light
        ThemePalette(id: .notionLight, name: "Notion Light", kind: .light,
            columns: "f2f2ef fafaf9 ffffff ffffff 37352f 6b6964 e6e6e3 efefed 2383e2 ffffff f7f6f3 0f7b6c d9730d d44c47 2383e2"),
        ThemePalette(id: .obsidianLight, name: "Obsidian Light", kind: .light,
            columns: "efefef f8f8f8 ffffff ffffff 222222 5c5c5c dfdfdf ebebeb 7c4ddb ffffff f5f5f5 448361 d9730d e93147 086ddd"),
        ThemePalette(id: .solarizedLight, name: "Solarized Light", kind: .light,
            columns: "e9e2ce f5eed9 fdf6e3 fffcf2 4b6067 586568 dfd7be e6dfca 268bd2 fdf6e3 eee8d5 859900 cb4b16 dc322f 268bd2"),
        ThemePalette(id: .catppuccinLatte, name: "Catppuccin Latte", kind: .light,
            columns: "dce0e8 e6e9ef eff1f5 f8f9fc 4c4f69 5c5f77 ccd0da dce0e8 8839ef eff1f5 e6e9ef 40a02b fe640b d20f39 1e66f5"),
        ThemePalette(id: .gruvboxLight, name: "Gruvbox Light", kind: .light,
            columns: "eadbb2 f4e8c4 fbf1c7 fff8dc 3c3836 665c54 d9c79a ebdbb2 af3a03 fbf1c7 f2e5bc 79740e d65d0e cc241d 076678"),
        ThemePalette(id: .rosePineDawn, name: "Rosé Pine Dawn", kind: .light,
            columns: "efe6dc f5eee6 faf4ed fffaf3 575279 65607e e5dacd f2e9e1 907aa9 faf4ed f2e9e1 286983 d7827e b4637a 56949f"),
        // Dark
        ThemePalette(id: .notionDark, name: "Notion Dark", kind: .dark,
            columns: "141414 191919 212121 2a2a2a e0e0e0 a6a6a6 303030 2c2c2c 529cca 191919 252525 4dab9a ffa344 ff7369 529cca"),
        ThemePalette(id: .obsidianDark, name: "Obsidian Dark", kind: .dark,
            columns: "161616 1d1d1d 252525 2e2e2e e0e0e0 a8a8a8 363636 303030 a88bfa 1e1e1e 262626 6dbb8a e9973f fb464c 4a9eff"),
        ThemePalette(id: .solarizedDark, name: "Solarized Dark", kind: .dark,
            columns: "00212b 002b36 073642 0f424f a3b2b2 97aab0 164e5c 0b404d 2aa2e6 002b36 073642 859900 cb4b16 dc322f 268bd2"),
        ThemePalette(id: .catppuccinFrappe, name: "Catppuccin Frappé", kind: .dark,
            columns: "232634 292c3c 303446 3a3f54 c6d0f5 b5bfe2 454a60 414559 ca9ee6 303446 232634 a6d189 ef9f76 e78284 8caaee"),
        ThemePalette(id: .catppuccinMacchiato, name: "Catppuccin Macchiato", kind: .dark,
            columns: "181926 1e2030 24273a 2e324a cad3f5 b8c0e0 3b405a 363a4f c6a0f6 24273a 1e2030 a6da95 f5a97f ed8796 8aadf4"),
        ThemePalette(id: .catppuccinMocha, name: "Catppuccin Mocha", kind: .dark,
            columns: "11111b 181825 1e1e2e 292a3d cdd6f4 bac2de 36384d 313244 cba6f7 1e1e2e 181825 a6e3a1 fab387 f38ba8 89b4fa"),
        ThemePalette(id: .gruvboxDark, name: "Gruvbox Dark", kind: .dark,
            columns: "1d2021 242424 2c2c2c 373533 ebdbb2 bdae93 45403d 3c3836 fe8019 282828 1d2021 b8bb26 fe8019 fb4934 83a598"),
        ThemePalette(id: .rosePine, name: "Rosé Pine", kind: .dark,
            columns: "14121e 191724 211f30 2b283f e0def4 a9a5c2 35314a 26233a c4a7e7 191724 1f1d2e 9ccfd8 ea9a97 eb6f92 3e8fb0"),
        ThemePalette(id: .nord, name: "Nord", kind: .dark,
            columns: "242933 2b303b 333947 3d4455 eceff4 b4bccd 464e61 3b4252 88c0d0 2e3440 3b4252 a3be8c d08770 bf616a 81a1c1"),
        ThemePalette(id: .dracula, name: "Dracula", kind: .dark,
            columns: "1c1d26 232530 2b2d3b 353849 f8f8f2 b8bbd4 44475a 343746 bd93f9 282a36 21222c 50fa7b ffb86c ff5555 8be9fd"),
        ThemePalette(id: .tokyoNight, name: "Tokyo Night", kind: .dark,
            columns: "13141c 1a1b26 222433 2b2e42 c0caf5 a9b1d6 363b54 292e42 7aa2f7 1a1b26 16161e 9ece6a ff9e64 f7768e 7aa2f7"),
    ]

    public static func palette(for id: ThemeID) -> ThemePalette {
        // Every ThemeID has a row above; the catalogue test checks it.
        palettes.first { $0.id == id } ?? palettes[0]
    }
}
