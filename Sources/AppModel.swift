import AppKit
import Combine
import ServiceManagement

@MainActor final class AppModel: ObservableObject {
    @Published private(set) var timer: Pomodoro
    @Published private(set) var now = Date()
    @Published var expanded = false
    @Published var showSettings = false
    @Published var notch = CGSize(width: 185, height: 32)
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled

    let music = MusicController()
    let sounds = SoundPlayer()
    let dnd = DoNotDisturb()
    let output = OutputWatcher()
    /// Asks the window to open by itself, for reminders.
    var onReminder: () -> Void = {}
    private var ticker: Timer?
    private var bag = Set<AnyCancellable>()

    static let expandedSize = CGSize(width: 700, height: 226)
    static let wing: CGFloat = 62
    /// Space added under the real notch for the song bar: a gap, the bar, then a margin.
    static let songGap: CGFloat = 4, songBar: CGFloat = 2.5, songStrip: CGFloat = 11

    init() {
        let d = UserDefaults.standard
        func minutes(_ key: String, _ fallback: Int) -> Int {
            let v = d.integer(forKey: key)
            return v > 0 ? v : fallback
        }
        timer = Pomodoro(lengths: .init(focus: minutes("focus", 25), short: minutes("short", 5), long: minutes("long", 15)))
        music.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &bag)
        output.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &bag)
        dnd.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &bag)
        sounds.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &bag)
    }

    var timeLeft: TimeInterval { timer.timeLeft(at: now) }
    var clock: String {
        let s = Int(timeLeft.rounded(.up))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }
    var progress: Double { 1 - timeLeft / timer.total }
    var timerActive: Bool { !timer.isUntouched }
    var musicPlaying: Bool { music.track?.playing == true }
    var hasActivity: Bool { timerActive || musicPlaying }
    var collapsedSize: CGSize {
        CGSize(width: notch.width + (hasActivity ? Self.wing * 2 : 0), height: notch.height + (showsSongBar ? Self.songStrip : 0))
    }
    /// The closed notch grows a little while a song plays, because the camera would hide a bar any higher.
    var showsSongBar: Bool { musicPlaying && (music.track?.duration ?? 0) > 0 }

    /// Whether a focus session is running, and the sound to bring back after a pause.
    private var focusing = false
    private var heldSound: FocusSound?

    /// A new session swaps music for a focus sound. Pausing holds the sound; a break ends it.
    private func updateSound(newSession: Bool) {
        let now = timer.isRunning && timer.phase == .focus
        guard now != focusing else { return }
        focusing = now
        if !now {
            heldSound = sounds.current
            sounds.stop()
        } else if newSession {
            music.pauseAll()
            if sounds.current == nil, let first = FocusSound.allCases.first { sounds.play(first) }
        } else if sounds.current == nil, let heldSound {
            sounds.play(heldSound)
        }
    }

    func toggleTimer() {
        let newSession = timer.isUntouched
        now = Date()
        timer.isRunning ? timer.pause(at: now) : timer.start(at: now)
        updateTicker(newSession: newSession)
    }
    func resetTimer() { timer.reset(); updateTicker() }
    func skipPhase() { timer.skip(); updateTicker() }

    var lengths: Pomodoro.Lengths {
        get { timer.lengths }
        set {
            timer.setLengths(newValue)
            let d = UserDefaults.standard
            d.set(newValue.focus, forKey: "focus")
            d.set(newValue.short, forKey: "short")
            d.set(newValue.long, forKey: "long")
        }
    }

    private func updateTicker(newSession: Bool = false) {
        now = Date()
        updateSound(newSession: newSession)
        dnd.sessionChanged(focusing: timer.isRunning && timer.phase == .focus)
        ticker?.invalidate()
        ticker = nil
        guard timer.isRunning else { return }
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }
    private func tick() {
        now = Date()
        guard let ended = timer.tick(at: now) else { return }
        NSSound(named: ended == .focus ? "Glass" : "Hero")?.play()
        showSettings = false
        onReminder()
        updateTicker()
    }

    /// One thing at a time: stops the focus sound and pauses the player, then opens the page.
    func playLofi() { openInBrowser(MusicController.lofiURL) }
    func playLofiPlaylist() {
        sounds.stop()
        music.playLofiPlaylist()
    }
    func openYouTube() { openInBrowser(MusicController.youTubeURL) }
    private func openInBrowser(_ url: URL) {
        sounds.stop()
        music.openInBrowser(url)
    }

    func setLaunchAtLogin(_ on: Bool) {
        do { try on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() } catch { NSSound.beep() }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
