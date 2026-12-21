import AppKit
import MathCore

/// Sends palette picks to the equation view.
@MainActor
public enum PaletteRouter {
    /// Runs the action. Returns true if the equation changed or the command ran.
    /// `.pending` items (templates the editor does not have yet) do nothing.
    @discardableResult
    public static func perform(_ action: PaletteAction, on view: EquationView) -> Bool {
        switch action {
        case .insert(let scalar, let style):
            // The item's own style (e.g. ℝ is Extra Math), not the automatic one (#36).
            return view.perform(EditCommand.insertChar(Char(scalar, style: style)))
        case .command(let command):
            return view.perform(command)
        case .expression(let id):
            guard let items = BarExpressions.items(for: id) else { return false }
            return view.insert(items: items)
        case .pending:
            return false
        }
    }
}

/// The color area of the status bar: "Color:" and a swatch (black, the default).
@MainActor
final class StatusColorView: NSView {
    var color: NSColor = .black { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        let s = NSAttributedString(string: "Color:", attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.secondaryLabelColor,
        ])
        let sz = s.size()
        s.draw(at: NSPoint(x: 0, y: (bounds.height - sz.height) / 2))
        let sw = NSRect(x: sz.width + 4, y: (bounds.height - 10) / 2, width: 14, height: 10)
        color.setFill()
        sw.fill()
        NSColor.gray.setStroke()
        NSBezierPath(rect: sw.insetBy(dx: 0.5, dy: 0.5)).stroke()
    }

    override func accessibilityLabel() -> String? { "Color" }
}

public extension EditorWindowController {
    /// Adds the MathType toolbar and the ruler (#40) above the equation view and
    /// the Color area to the status bar, and routes palette picks to the equation view.
    func installPalettes() {
        guard let window, let content = window.contentView,
              !content.subviews.contains(where: { $0 is PaletteToolbarView }) else { return }
        let b = content.bounds
        let toolbar = PaletteToolbarView(width: b.width)
        toolbar.parts = settings.workspace.parts
        // The tab in front last time (#172).
        toolbar.selectTab(settings.selectedTab)
        toolbar.onSelectTab = { [weak self] in self?.settings.setSelectedTab($0) }
        toolbar.autoresizingMask = [.width, .minYMargin]
        let ruler = RulerView(frame: NSRect(x: 0, y: 0, width: b.width, height: RulerView.height))
        ruler.autoresizingMask = [.width, .minYMargin]
        ruler.zoom = equationView.zoom
        ruler.originX = equationView.margin.x
        content.addSubview(toolbar)
        content.addSubview(ruler)
        // The window grows by the toolbar and the ruler; the equation area keeps its height.
        var frame = window.frame
        let h = chromeHeight
        frame.size.width = max(frame.width, PaletteToolbarView.minimumWidth)
        frame.size.height += h
        frame.origin.y -= h
        window.setFrame(frame, display: false)
        layoutChrome()
        // The ruler's 0 follows the equation when it scrolls sideways.
        NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification,
                                               object: equationScrollView.contentView, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.syncRulerOrigin() }
        }

        let colorView = StatusColorView(frame: NSRect(x: b.width - 70, y: 3, width: 62, height: statusLabel.frame.height))
        colorView.autoresizingMask = [.minXMargin]
        content.addSubview(colorView)
        statusLabel.frame.size.width = colorView.frame.minX - statusLabel.frame.minX - 4

        toolbar.onPick = { [weak self] item in
            guard let self else { return }
            self.window?.makeFirstResponder(self.equationView)
            PaletteRouter.perform(item.action, on: self.equationView)
        }
        toolbar.onHover = { [weak self, weak colorView] item in
            guard let self else { return }
            if let item {
                // MathType shows the item name and its shortcut in place of the status areas.
                self.statusLabel.stringValue = PaletteShortcuts.label(for: item)
                colorView?.isHidden = true
            } else {
                colorView?.isHidden = false
                self.equationView.onChange?(self.equationView)
            }
        }
    }

    /// Height of the toolbar and the ruler that show.
    var chromeHeight: CGFloat {
        let w = settings.workspace
        let toolbar = w.toolbar ? PaletteToolbarView.height(for: w.parts) : 0
        return toolbar + (w.ruler && ruler != nil ? RulerView.height : 0)
    }

    /// Lays out, top down, the toolbar and the ruler that View shows and the equation area
    /// above the status bar. The window keeps its size (it grows if it is below the new minimum).
    func layoutChrome() {
        guard let window, let content = window.contentView else { return }
        let w = settings.workspace
        let toolbarShown = w.toolbar && !w.parts.isEmpty
        let minWidth = toolbarShown ? PaletteToolbarView.minimumWidth : 320
        let minHeight = 160 + chromeHeight
        window.minSize = NSSize(width: minWidth, height: minHeight)
        var frame = window.frame
        if frame.height < minHeight || frame.width < minWidth {
            let dh = max(0, minHeight - frame.height)
            frame.size.height += dh
            frame.origin.y -= dh
            frame.size.width = max(frame.width, minWidth)
            window.setFrame(frame, display: false)
        }
        let b = content.bounds
        var top = b.height
        if let toolbar = paletteToolbar {
            toolbar.parts = w.parts
            toolbar.isHidden = !toolbarShown
            let th = toolbar.preferredHeight
            toolbar.frame = NSRect(x: 0, y: top - (toolbarShown ? th : 0), width: b.width, height: th)
            if toolbarShown { top -= th }
        }
        if let ruler {
            ruler.isHidden = !w.ruler
            ruler.frame = NSRect(x: 0, y: top - (w.ruler ? RulerView.height : 0), width: b.width, height: RulerView.height)
            if w.ruler { top -= RulerView.height }
        }
        let h = Self.statusHeight
        equationScrollView.frame = NSRect(x: 0, y: h, width: b.width, height: max(0, top - h))
    }

    /// The ruler's 0 at the equation's left margin, as scrolled.
    func syncRulerOrigin() {
        ruler?.originX = equationView.margin.x - equationScrollView.contentView.bounds.minX
    }

    /// The ruler, once installed.
    var ruler: RulerView? {
        window?.contentView?.subviews.lazy.compactMap { $0 as? RulerView }.first
    }

    /// The toolbar, once installed.
    var paletteToolbar: PaletteToolbarView? {
        window?.contentView?.subviews.lazy.compactMap { $0 as? PaletteToolbarView }.first
    }
}
