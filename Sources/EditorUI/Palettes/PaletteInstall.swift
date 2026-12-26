// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Diagnostics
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
            return view.insert(items: items, inTypingColor: true)
        case .pending:
            return false
        }
    }
}

public extension EditorWindowController {
    /// Adds the MathType toolbar and the ruler (#40) above the equation view, and routes palette
    /// picks to the equation view.
    func installPalettes() {
        guard let window, let content = window.contentView,
              !content.subviews.contains(where: { $0 is PaletteToolbarView }) else { return }
        let b = content.bounds
        let toolbar = PaletteToolbarView(width: b.width)
        toolbar.scale = settings.workspacePreferences.toolbarSize.scale
        toolbar.parts = settings.workspace.parts
        // The tab in front last time (#172).
        toolbar.selectTab(settings.selectedTab)
        toolbar.onSelectTab = { [weak self] in self?.settings.setSelectedTab($0) }
        toolbar.autoresizingMask = [.width, .minYMargin]
        let ruler = RulerView(frame: NSRect(x: 0, y: 0, width: b.width, height: RulerView.height))
        ruler.autoresizingMask = [.width, .minYMargin]
        ruler.zoom = equationView.zoom
        ruler.units = settings.workspacePreferences.rulerUnits
        ruler.originX = equationView.margin.x
        content.addSubview(toolbar)
        content.addSubview(ruler)
        // The window grows by the toolbar and the ruler; the equation area keeps its height.
        var frame = window.frame
        let h = chromeHeight
        frame.size.height += h
        frame.origin.y -= h
        window.setFrame(frame, display: false)
        layoutChrome()
        // The ruler's 0 follows the equation when it scrolls sideways.
        scrollObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification, object: equationScrollView.contentView, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.syncRulerOrigin() }
        }

        // The Color area is part of the status text ("Color: ■ <name>", #224); no second swatch (#237).

        // Picks counted per palette for this window (#322); unknown IDs are dropped.
        toolbar.onPickSource = { [weak self] id in
            if let source = TelemetryAttribute.palettePicks(for: id) { self?.usage.pick(source) }
        }
        toolbar.onPanel = { [weak self] in self?.speed.panelOpens() }
        toolbar.shortcuts = settings.keyTable
        toolbar.onPick = { [weak self] item in
            guard let self else { return }
            self.speed.began(.pick, event: EditorSpeed.click)
            self.window?.makeFirstResponder(self.equationView)
            PaletteRouter.perform(item.action, on: self.equationView)
        }
        // The keyboard route to the toolbar (#354): Cmd+F5..F9 and Cmd+F10, n.
        equationView.onToolbarCommand = { [weak toolbar] command in
            guard let toolbar else { return false }
            switch command {
            case .focusToolbar(let part):
                return toolbar.beginKeyboardFocus(part)
            case .bringTabToFront(let i):
                guard toolbar.tabs.indices.contains(i) else { return false }
                toolbar.selectTab(i)
                return true
            default:
                return false
            }
        }
        toolbar.onKeyFromToolbar = { [weak self] event, keyEquivalent in
            self?.equationView.handleKeyFromToolbar(event, keyEquivalent: keyEquivalent) ?? false
        }
        toolbar.onEndKeyboardFocus = { [weak self] in
            guard let self else { return }
            self.window?.makeFirstResponder(self.equationView)
        }
        toolbar.onHover = { [weak self] item in
            guard let self else { return }
            if let item {
                // MathType shows the item name and its shortcut in place of the status areas.
                self.statusLabel.stringValue = PaletteShortcuts.label(for: item, table: self.settings.keyTable)
            } else {
                self.equationView.onChange?(self.equationView)
            }
        }
    }

    /// Workspace Preferences > Toolbar size (#249).
    var toolbarScale: CGFloat { settings.workspacePreferences.toolbarSize.scale }

    /// Width the toolbar rows need at the toolbar size.
    var toolbarMinimumWidth: CGFloat { PaletteToolbarView.minimumWidth * toolbarScale }

    /// Height of the toolbar and the ruler that show.
    var chromeHeight: CGFloat {
        let w = settings.workspace
        let toolbar = w.toolbar ? PaletteToolbarView.height(for: w.parts) * toolbarScale : 0
        return toolbar + (w.ruler && ruler != nil ? RulerView.height : 0)
    }

    /// Lays out, top down, the toolbar and the ruler that View shows and the equation area
    /// above the status bar. The window keeps its size (it grows if it is below the new minimum). With another toolbar
    /// size it gets the width of a new editor (`isNew`), or that of the user. When its size changes, all of it goes on
    /// its screen (#636).
    func layoutChrome(isNew: Bool = false) {
        guard let window, let content = window.contentView else { return }
        let w = settings.workspace
        let toolbarShown = w.toolbar && !w.parts.isEmpty
        let old = window.frame, screen = Self.screen(of: old)?.size ?? NSSize(width: CGFloat.infinity, height: .infinity)
        let minWidth = min(toolbarShown ? toolbarMinimumWidth : 320, screen.width)
        let minHeight = min(160 + chromeHeight, screen.height)
        window.minSize = NSSize(width: minWidth, height: minHeight)
        if let chromeWidth, abs(old.width - chromeWidth) > 0.5 { userWidth = old.width }
        var frame = old
        if isNew || paletteToolbar?.scale != toolbarScale {
            frame.size.width = userWidth ?? max(Self.defaultWidth, toolbarMinimumWidth)
        }
        frame.size.width = max(frame.width, minWidth)
        frame.size.height = max(frame.height, minHeight)
        frame.origin.y = old.maxY - frame.height
        if isNew || frame.size != old.size { frame = Self.onScreen(frame, where: old) }
        if frame != old { window.setFrame(frame, display: false) }
        if NSPoint(x: frame.minX, y: frame.maxY) != NSPoint(x: old.minX, y: old.maxY) { savePosition() }
        chromeWidth = window.frame.width
        let b = content.bounds
        var top = b.height
        if let toolbar = paletteToolbar {
            toolbar.scale = toolbarScale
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

    /// The ruler's 0 at the start of the equation, as scrolled.
    func syncRulerOrigin() {
        ruler?.originX = equationView.baselineOrigin.x - equationScrollView.contentView.bounds.minX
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
