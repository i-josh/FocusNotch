import AppKit

enum Player: String, CaseIterable {
    case spotify = "Spotify", music = "Music"
    var bundleID: String { self == .spotify ? "com.spotify.client" : "com.apple.Music" }
    var notification: Notification.Name {
        .init(self == .spotify ? "com.spotify.client.PlaybackStateChanged" : "com.apple.Music.playerInfo")
    }
    var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty }
    var name: String { self == .spotify ? "Spotify" : "Apple Music" }
    static var installed: [Player] { allCases.filter { $0.url != nil } }
    var url: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }
}

/// What you picked under "Play music with".
enum Source: Equatable {
    case app(Player), youtube
    init?(_ saved: String) {
        if saved == "YouTube" { self = .youtube }
        else if let p = Player(rawValue: saved) { self = .app(p) }
        else { return nil }
    }
    var saved: String { if case .app(let p) = self { p.rawValue } else { "YouTube" } }
}

struct Track: Equatable {
    var player: Player, title: String, artist: String, playing: Bool
    /// Seconds into the song when last checked, and when that was. Length is 0 when unknown, as with radio.
    var position: TimeInterval = 0, duration: TimeInterval = 0, checked = Date()

    func elapsed(at now: Date) -> TimeInterval {
        min(duration, max(0, position + (playing ? now.timeIntervalSince(checked) : 0)))
    }
}

/// Listens to the players' own broadcasts and controls them with AppleScript.
/// Only `choose` may launch a player; everything else leaves closed players closed.
@MainActor final class MusicController: ObservableObject {
    @Published var track: Track?
    @Published var artwork: NSImage?
    @Published var needsPermission = false
    @Published var picking = false
    /// The source you picked, remembered between launches.
    @Published var preferred = UserDefaults.standard.string(forKey: "player").flatMap(Source.init) {
        didSet { UserDefaults.standard.set(preferred?.saved, forKey: "player") }
    }
    /// The self-test sets these to record actions instead of touching real apps.
    var recorder: ((Player, String) -> Void)?
    var openURL: (URL) -> Void = { NSWorkspace.shared.open($0) }
    private var artworkKey = ""
    private var resync: Timer?

    /// Always leads to whichever Lofi Girl stream is live; links to a single stream stop working.
    static let lofiURL = URL(string: "https://www.youtube.com/@LofiGirl/live")!
    static let youTubeURL = URL(string: "https://www.youtube.com")!
    /// "Lofi Girl - beats to relax/study to", from the channel's own Spotify account.
    static let lofiPlaylist = "spotify:playlist:0vvXsWCC9xrXsKd4FyS8kM"
    static let playScript = script(playing: "play")
    static let lofiScript = script(playing: "play track \"\(lofiPlaylist)\"")
    /// A player that has just been launched can ignore the first "play", so keep trying for a while.
    private static func script(playing command: String) -> String { """
        repeat 20 times
        try
        \(command)
        end try
        delay 0.5
        try
        if player state is playing then exit repeat
        end try
        end repeat
        """ }

    init() {
        for p in Player.allCases {
            DistributedNotificationCenter.default().addObserver(forName: p.notification, object: nil, queue: .main) { [weak self] note in
                let state = note.userInfo?["Player State"] as? String ?? ""
                let title = note.userInfo?["Name"] as? String ?? ""
                let artist = note.userInfo?["Artist"] as? String ?? ""
                MainActor.assumeIsolated {
                    self?.received(p, state, title, artist)
                    self?.refresh()      // the broadcast doesn't reliably say how far in the song is
                }
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                if let t = self?.track, !t.player.isRunning { self?.track = nil }
            }
        }
    }

    private func received(_ p: Player, _ state: String, _ title: String, _ artist: String,
                          at time: (position: TimeInterval, duration: TimeInterval)? = nil) {
        let playing = state == "Playing"
        // A paused player shouldn't replace one that is playing.
        if !playing, let t = track, t.player != p, t.playing { return }
        if state == "Stopped" || title.isEmpty {
            if track?.player == p { track = nil }
            return
        }
        var new = Track(player: p, title: title, artist: artist, playing: playing)
        if let time {
            (new.position, new.duration) = time
        } else if let t = track, t.player == p, t.title == title, t.artist == artist {
            (new.position, new.duration) = (t.elapsed(at: new.checked), t.duration)
        }
        track = new
        loadArtwork()
        updateResync()
    }

    /// The bar runs on the clock; checking now and then catches skipping around within a song.
    private func updateResync() {
        guard track?.playing == true else { resync?.invalidate(); resync = nil; return }
        guard resync == nil else { return }
        let t = Timer(timeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateResync()
                if self?.track?.playing == true { self?.refresh() }
            }
        }
        t.tolerance = 2
        RunLoop.main.add(t, forMode: .common)
        resync = t
    }

    /// Whole milliseconds, so the result reads the same in every language. Spotify gives length in milliseconds already.
    static func statusScript(_ p: Player) -> String {
        """
        if player state is stopped then return ""
        set pos to 0
        set len to 0
        try
        set len to ((duration of current track) * \(p == .spotify ? 1 : 1000)) div 1
        set pos to (player position * 1000) div 1
        end try
        return (player state as text) & linefeed & pos & linefeed & len & linefeed & (name of current track) & linefeed & (artist of current track)
        """
    }
    func refresh() {
        for p in Player.allCases where p.isRunning && (track == nil || track?.player == p) {
            run(p, Self.statusScript(p)) { [weak self] out in
                let l = out.components(separatedBy: "\n")
                guard l.count >= 5, let position = Double(l[1]), let duration = Double(l[2]) else { return }
                self?.received(p, l[0] == "playing" ? "Playing" : "Paused", l[3], l[4], at: (position / 1000, duration / 1000))
            }
        }
    }
    func playPause() { command("playpause") }
    func next() { command("next track") }
    func previous() { command("previous track") }

    /// Opens the player in the background if needed, and starts it playing.
    func choose(_ p: Player) { start(p, Self.playScript) }
    func playLofiPlaylist() { start(.spotify, Self.lofiScript) }
    private func start(_ p: Player, _ script: String) {
        preferred = .app(p)
        picking = false
        if let t = track, t.player != p { pauseIfPlaying() }
        run(p, script) { [weak self] _ in self?.refresh() }
    }
    /// Pauses the player so two things don't play at once, then opens the page in the browser.
    func openInBrowser(_ url: URL) {
        if url == Self.youTubeURL { preferred = .youtube }
        picking = false
        pauseIfPlaying()
        openURL(url)
    }
    /// Pauses every open player, including one the notch isn't showing.
    func pauseAll() {
        for p in Player.allCases where p.isRunning { run(p, "if player state is playing then pause") { _ in } }
    }
    private func pauseIfPlaying() {
        if let t = track, t.playing, t.player.isRunning { run(t.player, "pause") { _ in } }
    }
    private func command(_ c: String) {
        guard let p = track?.player, p.isRunning else { return }
        run(p, c) { _ in }
    }

    private func loadArtwork() {
        guard let t = track else { return }
        let key = t.player.rawValue + t.title + t.artist
        guard key != artworkKey || artwork == nil else { return }
        if key != artworkKey { artwork = nil }
        artworkKey = key
        guard t.player == .spotify, t.player.isRunning else { return }   // Apple Music shows its icon
        run(.spotify, "return artwork url of current track") { [weak self] out in
            guard let url = URL(string: out), url.scheme == "https" else { return }
            Task { @MainActor in
                guard let (data, _) = try? await URLSession.shared.data(from: url),
                      self?.artworkKey == key else { return }
                self?.artwork = NSImage(data: data)
            }
        }
    }

    private func run(_ p: Player, _ body: String, then: @escaping @MainActor (String) -> Void) {
        if let recorder { recorder(p, body); return }
        let source = "tell application id \"\(p.bundleID)\"\n\(body)\nend tell"
        DispatchQueue.global(qos: .userInitiated).async {
            let proc = Process(), out = Pipe(), err = Pipe()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            proc.arguments = ["-e", source]
            proc.standardOutput = out
            proc.standardError = err
            guard (try? proc.run()) != nil else { return }
            let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                .trimmingCharacters(in: .newlines)
            let error = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            proc.waitUntilExit()
            let ok = proc.terminationStatus == 0
            DispatchQueue.main.async {
                if ok { self.needsPermission = false; then(text) }
                else if error.contains("-1743") { self.needsPermission = true }
            }
        }
    }
}
