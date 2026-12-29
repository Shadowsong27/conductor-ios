import SwiftUI
import UIKit
import SwiftTerm
import ConductorCore

final class ConductorTerminalView: TerminalView {
    var onContentOffsetChanged: (() -> Void)?
    private var hasFinishedInit = false

    override init(frame: CGRect, font: UIFont?) {
        super.init(frame: frame, font: font)
        hasFinishedInit = true
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        hasFinishedInit = true
    }

    override var contentOffset: CGPoint {
        didSet {
            guard hasFinishedInit else {
                return
            }
            onContentOffsetChanged?()
        }
    }

    override func send(source: Terminal, data: ArraySlice<UInt8>) {
        // The emulator's own replies are dropped because tmux already answers queries.
    }
}

final class TerminalContainerView: UIView {
    var onLayout: (() -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }
}

@MainActor
final class TerminalHostController: NSObject, @preconcurrency TerminalViewDelegate {
    let container: TerminalContainerView
    let panScrollView: UIScrollView
    let view: ConductorTerminalView

    var onInput: ((Data) -> Void)?
    var onSizeChanged: (() -> Void)?
    var onScrolled: ((Bool) -> Void)?
    var onContainerSizeChanged: ((CGSize) -> Void)?

    private var mode: TerminalMode
    private var paneSize: TerminalSize?
    private var lastContainerSize: CGSize = .zero
    private var lastReportedScrolledUp = false

    init(fontSize: CGFloat, mode: TerminalMode = .fit, palette: TerminalPalette) {
        let container = TerminalContainerView(frame: .zero)
        let panScrollView = UIScrollView(frame: .zero)
        let font = UIFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        let terminalView = ConductorTerminalView(frame: .zero, font: font)
        self.container = container
        self.panScrollView = panScrollView
        self.view = terminalView
        self.mode = mode
        super.init()

        container.clipsToBounds = true
        container.onLayout = { [weak self] in
            self?.handleContainerLayout()
        }

        panScrollView.contentInsetAdjustmentBehavior = .never
        panScrollView.showsHorizontalScrollIndicator = true
        panScrollView.showsVerticalScrollIndicator = true
        container.addSubview(panScrollView)
        panScrollView.addSubview(terminalView)

        view.terminalDelegate = self
        view.onContentOffsetChanged = { [weak self] in
            self?.refreshScrollState()
        }
        view.allowMouseReporting = false
        view.inputAccessoryView = nil
        view.changeScrollback(2000)
        apply(palette: palette)
    }

    /// Paints the terminal in a theme's colours. Call it again when the theme changes; the session keeps running.
    /// The 256-colour table reads the background and text, so `installColors` runs last.
    func apply(palette: TerminalPalette) {
        let background = UIColor(palette.background)
        container.backgroundColor = background
        panScrollView.backgroundColor = background
        view.nativeBackgroundColor = background
        view.nativeForegroundColor = UIColor(palette.foreground)
        view.caretColor = UIColor(palette.cursor)
        view.caretTextColor = UIColor(palette.cursorText)
        view.selectedTextBackgroundColor = UIColor(palette.selection)
        view.selectedTextForegroundColor = UIColor(palette.foreground)
        view.installColors(palette.ansi.map {
            // SwiftTerm takes 16-bit channels; 8-bit * 257 maps each value exactly.
            SwiftTerm.Color(
                red: UInt16($0.red) * 257,
                green: UInt16($0.green) * 257,
                blue: UInt16($0.blue) * 257
            )
        })
        view.setNeedsDisplay()
    }

    var applicationCursorKeys: Bool {
        view.getTerminal().applicationCursor
    }

    var bracketedPasteMode: Bool {
        view.getTerminal().bracketedPasteMode
    }

    func cellSize() -> CGSize? {
        let dims = view.getTerminal().getDims()
        guard dims.cols > 0, dims.rows > 0 else {
            return nil
        }
        let optimal = view.getOptimalFrameSize()
        let width = optimal.width / CGFloat(dims.cols)
        let height = optimal.height / CGFloat(dims.rows)
        guard width.isFinite, height.isFinite, width > 0, height > 0 else {
            return nil
        }
        return CGSize(width: width, height: height)
    }

    func applyFontSize(_ size: CGFloat) {
        let terminal = view.getTerminal()
        let applicationCursor = terminal.applicationCursor
        view.font = UIFont.monospacedSystemFont(ofSize: size, weight: .regular)
        view.getTerminal().applicationCursor = applicationCursor
        layoutContents()
        view.layoutIfNeeded()
    }

    func updateMode(_ newMode: TerminalMode) {
        mode = newMode
        layoutContents()
        view.layoutIfNeeded()
    }

    func hydrate(data: Data, paneSize: TerminalSize, mode: TerminalMode) {
        self.mode = mode
        self.paneSize = paneSize.clampedForPeek
        let terminal = view.getTerminal()
        terminal.resetToInitialState()
        layoutContents()
        view.layoutIfNeeded()
        if !data.isEmpty {
            view.feed(byteArray: [UInt8](data)[...])
        }
        view.setNeedsDisplay()
        refreshScrollState()
    }

    func feed(data: Data) {
        guard !data.isEmpty else {
            return
        }
        view.feed(byteArray: [UInt8](data)[...])
    }

    func scrollToBottom() {
        view.scroll(toPosition: 1.0)
        refreshScrollState()
    }

    private func handleContainerLayout() {
        let size = container.bounds.size
        if size.width > 0, size.height > 0, size != lastContainerSize {
            lastContainerSize = size
            onContainerSizeChanged?(size)
        }
        layoutContents()
    }

    private func layoutContents() {
        let bounds = container.bounds
        guard bounds.width > 0, bounds.height > 0 else {
            return
        }
        panScrollView.frame = bounds
        switch mode {
        case .fit:
            panScrollView.isScrollEnabled = false
            panScrollView.contentSize = bounds.size
            panScrollView.setContentOffset(.zero, animated: false)
            view.frame = CGRect(origin: .zero, size: bounds.size)
        case .peek:
            panScrollView.isScrollEnabled = true
            let target = peekFrameSize() ?? bounds.size
            view.frame = CGRect(origin: .zero, size: target)
            panScrollView.contentSize = target
        }
    }

    private func peekFrameSize() -> CGSize? {
        guard let paneSize, let cell = cellSize() else {
            return nil
        }
        return CGSize(
            width: cell.width * CGFloat(paneSize.cols) + 0.5,
            height: cell.height * CGFloat(paneSize.rows) + 0.5
        )
    }

    private func refreshScrollState() {
        let isUp = view.canScroll && view.scrollPosition < 0.999
        guard isUp != lastReportedScrolledUp else {
            return
        }
        lastReportedScrolledUp = isUp
        DispatchQueue.main.async { [weak self] in
            self?.onScrolled?(isUp)
        }
    }

    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
        onSizeChanged?()
    }

    func setTerminalTitle(source: TerminalView, title: String) {}

    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

    func send(source: TerminalView, data: ArraySlice<UInt8>) {
        onInput?(Data(data))
    }

    func scrolled(source: TerminalView, position: Double) {
        refreshScrollState()
    }

    func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
        guard let url = URL(string: link),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return
        }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }

    func clipboardRead(source: TerminalView) -> Data? {
        nil
    }

    func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
}

@MainActor
struct TerminalHostView: UIViewRepresentable {
    let controller: TerminalHostController

    func makeUIView(context: Context) -> TerminalContainerView {
        controller.container
    }

    func updateUIView(_ uiView: TerminalContainerView, context: Context) {}
}
