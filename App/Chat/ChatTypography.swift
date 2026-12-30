import SwiftUI

/// The one chat type scale shared by Coding, Epic and Conductor Chat.
enum ChatTextStyle {
    case h1
    case h2
    case h3
    case body
    case control
    case code
    case meta
    case badge
}

extension ChatTextStyle {
    var size: CGFloat {
        switch self {
        case .h1: return 19
        case .h2: return 17
        case .h3: return 15.5
        case .body: return 15
        case .control, .code: return 13
        case .meta: return 12
        case .badge: return 11
        }
    }

    var defaultWeight: Font.Weight {
        switch self {
        case .h1, .h2, .h3: return .semibold
        case .body, .code, .meta, .badge: return .regular
        case .control: return .medium
        }
    }

    var isMono: Bool {
        switch self {
        case .code, .badge:
            return true
        default:
            return false
        }
    }

    var relativeTextStyle: Font.TextStyle {
        switch self {
        case .h1: return .title
        case .h2: return .title2
        case .h3: return .title3
        case .body: return .body
        case .control: return .subheadline
        case .code: return .footnote
        case .meta: return .caption
        case .badge: return .caption2
        }
    }
}

@MainActor
private struct ChatFontModifier: ViewModifier {
    let style: ChatTextStyle
    let weight: Font.Weight
    let mono: Bool
    @ScaledMetric private var size: CGFloat

    init(style: ChatTextStyle, weight: Font.Weight?, mono: Bool) {
        self.style = style
        self.weight = weight ?? style.defaultWeight
        self.mono = mono || style.isMono
        _size = ScaledMetric(wrappedValue: style.size, relativeTo: style.relativeTextStyle)
    }

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: weight, design: mono ? .monospaced : .default))
    }
}

extension View {
    @MainActor
    func chatFont(
        _ style: ChatTextStyle,
        weight: Font.Weight? = nil,
        mono: Bool = false
    ) -> some View {
        modifier(ChatFontModifier(style: style, weight: weight, mono: mono))
    }
}
