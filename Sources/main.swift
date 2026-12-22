import AppKit

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let model = AppModel()
    var controller: NotchController!
    var item: NSStatusItem!

    func applicationDidFinishLaunching(_ n: Notification) {
        controller = NotchController(model: model)
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "timer", accessibilityDescription: "FocusNotch")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        if CommandLine.arguments.contains("--selftest") { SelfTest.run(self); return }
        model.dnd.launch()
        // First launch: ask which player to use.
        if model.music.preferred == nil {
            model.music.picking = true
            controller.expand(hold: 12)
        }
    }
    func applicationWillTerminate(_ n: Notification) { model.dnd.finish() }
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(withTitle: model.timer.isRunning ? "Pause Timer" : "Start Timer", action: #selector(toggle), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Show FocusNotch", action: #selector(show), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit FocusNotch", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
    }
    @objc func toggle() { model.toggleTimer() }
    @objc func show() { controller.expand(hold: 4) }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
