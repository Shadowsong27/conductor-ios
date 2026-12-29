import Foundation

/// The colours of the native terminal for one theme: text, cursor, selection and 16 ANSI colours.
/// Ported from `paletteFromTokens` in the web's `terminal-palette.ts`.
public struct TerminalPalette: Sendable, Equatable {
    public let background: RGB
    public let foreground: RGB
    public let cursor: RGB
    public let cursorText: RGB
    public let selection: RGB
    /// Sixteen colours: 0-7 normal, 8-15 bright.
    public let ansi: [RGB]

    public init(tokens: TerminalTokens) {
        background = tokens.background
        foreground = tokens.foreground
        cursor = tokens.foreground
        cursorText = tokens.background
        selection = tokens.cyan.mixed(with: tokens.background, ratio: 0.3)

        func bright(_ colour: RGB) -> RGB {
            colour.mixed(with: tokens.foreground, ratio: 0.8)
        }

        ansi = [
            tokens.border,
            tokens.red,
            tokens.green,
            tokens.amber,
            tokens.blue,
            tokens.purple,
            tokens.cyan,
            tokens.foreground,
            tokens.muted,
            bright(tokens.red),
            bright(tokens.green),
            bright(tokens.amber),
            bright(tokens.blue),
            bright(tokens.purple),
            bright(tokens.cyan),
            tokens.foreground,
        ]
    }
}

/// The ten terminal tokens every palette is built from.
public struct TerminalTokens: Sendable, Equatable {
    public let background: RGB
    public let foreground: RGB
    public let muted: RGB
    public let border: RGB
    public let cyan: RGB
    public let green: RGB
    public let amber: RGB
    public let purple: RGB
    public let red: RGB
    public let blue: RGB

    public init(
        background: RGB, foreground: RGB, muted: RGB, border: RGB, cyan: RGB,
        green: RGB, amber: RGB, purple: RGB, red: RGB, blue: RGB
    ) {
        self.background = background
        self.foreground = foreground
        self.muted = muted
        self.border = border
        self.cyan = cyan
        self.green = green
        self.amber = amber
        self.purple = purple
        self.red = red
        self.blue = blue
    }

    /// Themes that carry explicit `--term-*` values in `index.css`.
    static let explicit: [ThemeID: TerminalTokens] = [
        .catppuccinFrappe: TerminalTokens(
            background: RGB(hex: "1e202d"), foreground: RGB(hex: "c6d0f5"),
            muted: RGB(hex: "838ba7"), border: RGB(hex: "3b4056"),
            cyan: RGB(hex: "81c8be"), green: RGB(hex: "a6d189"),
            amber: RGB(hex: "e5c890"), purple: RGB(hex: "ca9ee6"),
            red: RGB(hex: "e78284"), blue: RGB(hex: "8caaee")
        ),
        .tokyoNight: TerminalTokens(
            background: RGB(hex: "11121a"), foreground: RGB(hex: "c0caf5"),
            muted: RGB(hex: "787c99"), border: RGB(hex: "2c3048"),
            cyan: RGB(hex: "7dcfff"), green: RGB(hex: "9ece6a"),
            amber: RGB(hex: "e0af68"), purple: RGB(hex: "bb9af7"),
            red: RGB(hex: "f7768e"), blue: RGB(hex: "7aa2f7")
        ),
    ]

    /// The other themes derive their tokens from the theme palette (web rules in `index.css`).
    static func derived(from palette: ThemePalette) -> TerminalTokens {
        TerminalTokens(
            background: palette.sidebar.mixed(with: palette.border, ratio: 0.76),
            foreground: palette.foreground,
            muted: palette.mutedForeground,
            border: palette.border,
            cyan: palette.commentProcessing.mixed(with: palette.success, ratio: 0.55),
            green: palette.success,
            amber: palette.warning,
            purple: palette.primary.mixed(with: palette.destructive, ratio: 0.65),
            red: palette.destructive,
            blue: palette.commentProcessing
        )
    }
}

extension ThemePalette {
    /// The terminal colours for this theme.
    public var terminal: TerminalPalette {
        TerminalPalette(tokens: TerminalTokens.explicit[id] ?? TerminalTokens.derived(from: self))
    }
}
