import AppKit

/// Switches Do Not Disturb with two small shortcuts, because macOS gives apps no direct way to do it.
/// Only turns it off after having turned it on itself.
@MainActor final class DoNotDisturb: ObservableObject {
    nonisolated static let onName = "FocusNotch DND On", offName = "FocusNotch DND End"

    @Published private(set) var enabled = UserDefaults.standard.object(forKey: "dnd") as? Bool ?? true
    /// Whether both shortcuts have been added to the Shortcuts app.
    @Published var ready = false
    @Published private(set) var failed = false
    private(set) var isOn = false
    private var wanted = false
    private var polls = 0
    private var found: Set<String> = []
    private let queue = DispatchQueue(label: "focusnotch.dnd")   // one at a time, in order
    /// The self-test replaces this so it never changes the real setting.
    var recorder: ((Bool) -> Void)?

    func launch() {
        // Left on by a crash or forced quit: put it back.
        if UserDefaults.standard.bool(forKey: "dndLeftOn") { isOn = true }
        check()
    }
    func sessionChanged(focusing: Bool) { wanted = focusing; apply() }

    func setEnabled(_ on: Bool) {
        enabled = on
        failed = false
        UserDefaults.standard.set(on, forKey: "dnd")
        apply()
        if on { check() }
    }

    /// The shortcuts may have been added while nobody was watching.
    func recheck() { if enabled, !ready, polls == 0, recorder == nil { check() } }

    /// Opens the shortcuts you don't have yet so you can add them, then watches for them to appear.
    func setUp() {
        for name in [Self.onName, Self.offName] where !found.contains(name) {
            if let url = Bundle.main.url(forResource: name, withExtension: "shortcut") { NSWorkspace.shared.open(url) }
        }
        polls = 60
        check()
    }
    private func check() {
        queue.async {
            let names = Self.shortcuts(["list"]).output.components(separatedBy: "\n")
            let found = Set(names).intersection([Self.onName, Self.offName])
            DispatchQueue.main.async { self.found = found; self.checked(found.count == 2) }
        }
    }
    private func checked(_ ok: Bool) {
        if ready != ok { ready = ok }
        if ok { polls = 0; apply() }
        else if polls > 0 {
            polls -= 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.check() }
        }
    }

    private func apply() {
        let target = wanted && enabled && ready
        guard target != isOn, ready else { return }      // tried again once the shortcuts are there
        isOn = target
        if let recorder { recorder(target); return }
        UserDefaults.standard.set(target, forKey: "dndLeftOn")
        queue.async {
            let ok = Self.shortcuts(["run", target ? Self.onName : Self.offName]).ok
            DispatchQueue.main.async { if self.failed == ok { self.failed = !ok } }
        }
    }
    /// Called while quitting, so waits for the switch to happen.
    func finish() {
        wanted = false
        apply()
        let done = DispatchSemaphore(value: 0)
        queue.async { done.signal() }
        _ = done.wait(timeout: .now() + 5)
    }

    nonisolated private static func shortcuts(_ args: [String]) -> (ok: Bool, output: String) {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        p.arguments = args
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return (false, "") }
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        return (p.terminationStatus == 0, text)
    }
}
