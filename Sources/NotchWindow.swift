import SwiftUI
import Combine

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    // Without this macOS pushes the window down below the menu bar.
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }
}

final class NotchHost: NSHostingView<RootView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Notices the pointer arriving. Kept apart from the SwiftUI view, which clears tracking areas it doesn't own.
final class HoverView: NSView {
    var onEnter: () -> Void = {}
    private(set) var area: NSTrackingArea?
    var isWatching: Bool { area.map(trackingAreas.contains) ?? false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if isWatching { return }                 // .inVisibleRect follows resizing by itself
        let a = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(a)
        area = a
    }
    override func mouseEntered(with event: NSEvent) { onEnter() }
}

@MainActor final class NotchController {
    let model: AppModel
    let panel: NotchPanel
    let hover = HoverView()
    /// Where the pointer is, and whether a button is down. The self-test swaps these out.
    var dragging: () -> Bool = { NSEvent.pressedMouseButtons != 0 }
    var pointer: () -> NSPoint = { NSEvent.mouseLocation }
    private var watcher: Timer?
    private var shrink: DispatchWorkItem?
    private var shrinkTarget: NSRect?
    private var outsideSince: Date?
    private(set) var holdUntil = Date.distantPast
    private var bag = Set<AnyCancellable>()

    init(model: AppModel) {
        self.model = model
        panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        let host = NotchHost(rootView: RootView(model: model))
        host.sizingOptions = []
        host.safeAreaRegions = []
        panel.contentView = hover
        host.frame = hover.bounds
        host.autoresizingMask = [.width, .height]
        hover.addSubview(host)
        hover.updateTrackingAreas()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.level = .init(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        hover.onEnter = { [weak self] in self?.expand() }
        model.onReminder = { [weak self] in self?.expand(hold: 8) }
        // Let the change land first, then fit the window to it.
        model.objectWillChange.receive(on: RunLoop.main).sink { [weak self] in self?.fit() }.store(in: &bag)
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.measure() }
        }
        measure()
        panel.orderFrontRegardless()
    }

    private var screen: NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens.first
    }
    private func measure() {
        guard let s = screen else { return }
        var size = CGSize(width: 185, height: max(24, s.frame.maxY - s.visibleFrame.maxY))
        if s.safeAreaInsets.top > 0, let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea {
            size = CGSize(width: r.minX - l.maxX, height: s.safeAreaInsets.top)
        }
        size.width += 10   // room for the flared corners
        if model.notch != size { model.notch = size }
        fit()
    }

    func expand(hold: TimeInterval = 0) {
        holdUntil = max(holdUntil, Date().addingTimeInterval(hold))
        outsideSince = nil
        guard !model.expanded else { return }
        model.expanded = true
        fit()
        model.music.refresh()
        model.output.refresh()
        model.dnd.recheck()
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkMouse() }
        }
        RunLoop.main.add(t, forMode: .common)
        watcher = t
    }
    private func checkMouse() {
        let inside = panel.frame.insetBy(dx: -6, dy: -6).contains(pointer())
        if inside || dragging() || Date() < holdUntil { outsideSince = nil; return }
        let since = outsideSince ?? Date()
        outsideSince = since
        if Date().timeIntervalSince(since) > 0.25 { collapse() }
    }
    private func collapse() {
        watcher?.invalidate()
        watcher = nil
        model.expanded = false
        model.showSettings = false
        model.music.picking = false
        fit()
    }

    /// Grows the window at once so the animation has room, and shrinks it afterwards
    /// so it never blocks clicks on whatever is underneath.
    private func fit() {
        guard let s = screen else { return }
        let size = model.expanded ? AppModel.expandedSize : model.collapsedSize
        let target = NSRect(x: (s.frame.midX - size.width / 2).rounded(), y: s.frame.maxY - size.height,
                            width: size.width, height: size.height)
        // Timer ticks land here too. Restarting the wait on each one could put off shrinking for good.
        if shrink != nil, shrinkTarget == target { return }
        shrink?.cancel()
        shrink = nil
        guard panel.frame != target else { return }
        if panel.frame.width <= target.width && panel.frame.height <= target.height {
            panel.setFrame(target, display: true)
        } else {
            let work = DispatchWorkItem { [weak self] in
                self?.shrink = nil
                self?.panel.setFrame(target, display: true)
            }
            shrink = work
            shrinkTarget = target
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
        }
    }
}
