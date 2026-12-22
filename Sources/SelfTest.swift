import SwiftUI
import CoreAudio

/// `FocusNotch --selftest <folder>` checks the timer, sounds and window, and saves pictures of each state.
@MainActor enum SelfTest {
    static var failures = 0
    static func check(_ name: String, _ ok: Bool) {
        print(ok ? "PASS" : "FAIL", name)
        if !ok { failures += 1 }
    }
    static func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }

    static func run(_ app: AppDelegate) {
        Task { @MainActor in
            // Name a part (logic or ui) to run it alone, so the two can run side by side.
            let args = CommandLine.arguments
            if !args.contains("ui") { engine(); noise(); devices() }
            if !args.contains("logic") { await ui(app) }
            print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
            exit(failures == 0 ? 0 : 1)
        }
    }

    static func engine() {
        var t = Date(timeIntervalSince1970: 0)
        var p = Pomodoro()
        p.start(at: t); t += 60; p.pause(at: t); t += 999
        check("pausing keeps the time left", p.timeLeft(at: t) == 24 * 60)
        p.start(at: t)
        check("no early finish", p.tick(at: t + 1439) == nil)
        t += 5000                                    // as if the Mac slept past the end
        check("focus ends", p.tick(at: t) == .focus && p.phase == .shortBreak && p.isRunning)
        check("full break after sleep", p.timeLeft(at: t) == 300)
        t += 300
        check("break ends and waits", p.tick(at: t) == .shortBreak && p.phase == .focus && !p.isRunning)
        for _ in 0..<3 {
            p.start(at: t); t += 1500; _ = p.tick(at: t)
            if p.phase == .shortBreak { t += 300; _ = p.tick(at: t) }
        }
        check("fourth break is long", p.phase == .longBreak && p.completed == 4)
        var q = Pomodoro()
        q.setLengths(.init(focus: 50, short: 10, long: 20))
        check("new length applies when idle", q.timeLeft(at: t) == 3000)
        q.skip()
        var song = Track(player: .spotify, title: "", artist: "", playing: true, position: 60, duration: 200, checked: t)
        check("song bar moves while playing", song.elapsed(at: t + 5) == 65)
        check("song bar stops at the end", song.elapsed(at: t + 999) == 200)
        song.playing = false
        check("song bar holds while paused", song.elapsed(at: t + 5) == 60)
        check("times read properly", SongBar.text(65) == "1:05" && SongBar.text(3725) == "1:02:05")
        check("skip doesn't count a session", q.completed == 0 && q.phase == .shortBreak)
    }

    static func devices() {
        let bt = kAudioDeviceTransportTypeBluetooth, own = kAudioDeviceTransportTypeBuiltIn
        let cases: [(String, String, UInt32, String)] = [
            ("Renamed Pro 2", "2014 4c", bt, "airpods.pro"), ("Renamed Pro 3", "2027 4c", bt, "airpods.pro.gen3"),
            ("Renamed AirPods 3", "2013 4c", bt, "airpods.gen3"), ("Renamed AirPods 4", "201b 4c", bt, "airpods.gen4"),
            ("Renamed Max", "200a 4c", bt, "airpods.max"), ("Sam's AirPods Pro", "", bt, "airpods.pro"),
            ("Beats Studio Pro", "2017 4c", bt, "beats.headphones"), ("Beats Pill", "201a 4c", bt, "beats.pill"),
            ("WH-1000XM5", "df0 54c", bt, "headphones.over.ear"), ("WF-1000XM5", "", bt, "earbuds.stemless"),
            ("Bose QC Headphones", "", bt, "headphones.over.ear"), ("Galaxy Buds3 Pro", "", bt, "earbuds.stemless"),
            ("JBL Flip 6", "", bt, "hifispeaker.fill"), ("Some headset thing", "", bt, "headset"),
            ("MacBook Pro Speakers", "Speaker", own, "macbook"), ("External Headphones", "", own, "headphones"),
            ("LG TV", "", kAudioDeviceTransportTypeHDMI, "tv.fill"), ("Studio Display Speakers", "", kAudioDeviceTransportTypeUSB, "display"),
            ("Samsung TV Speaker", "", kAudioDeviceTransportTypeHDMI, "tv.fill"), ("Kitchen", "", kAudioDeviceTransportTypeAirPlay, "airplay.audio"),
        ]
        let made = cases.map { OutputDevice(name: $0.0, model: $0.1, transport: $0.2) }
        for (c, d) in zip(cases, made) { check("\(c.0) icon \(d.symbol)", d.symbol == c.3) }
        check("short names", OutputDevice(name: "Sam’s AirPods Pro", transport: bt).shortName == "AirPods Pro"
              && OutputDevice(name: "WH-1000XM5", transport: bt).shortName == "WH-1000XM5")
        let sheet = NSHostingView(rootView: LazyVGrid(columns: Array(repeating: GridItem(.fixed(125)), count: 5), spacing: 14) {
            ForEach(made, id: \.name) { d in
                VStack { DeviceIcon(device: d, size: 26); Text(d.name).font(.system(size: 10)) }
            }
        }.padding().foregroundStyle(.white).background(.black))
        sheet.frame.size = sheet.fittingSize
        snapshot(sheet, "devices")
    }

    static func noise() {
        for s in FocusSound.allCases {
            let g = NoiseGenerator(kind: s, rate: 48000, seed: 12345)
            var sum: Float = 0, peak: Float = 0, clipped = 0
            let n = 48000 * 10
            for _ in 0..<n { let v = g.next(); sum += v * v; peak = max(peak, abs(v)); if abs(v) >= 1 { clipped += 1 } }
            let rms = (sum / Float(n)).squareRoot()
            check("\(s.rawValue) level rms=\(rms) peak=\(peak)", rms > 0.01 && rms < 0.4 && clipped < n / 1000)
        }
    }

    static func snapshot(_ v: NSView, _ name: String) {
        guard let i = CommandLine.arguments.firstIndex(of: "--selftest"), i + 1 < CommandLine.arguments.count,
              let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?
            .write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]).appendingPathComponent(name + ".png"))
    }
    /// Sends a click straight to our own window. Doesn't move the real pointer.
    static func click(_ panel: NSPanel, _ x: CGFloat, _ yFromTop: CGFloat) async {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let e = NSEvent.mouseEvent(with: type, location: .init(x: x, y: panel.frame.height - yFromTop), modifierFlags: [],
                                          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                                          context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { panel.sendEvent(e) }
            await wait(0.05)
        }
    }

    static func ui(_ app: AppDelegate) async {
        let m = app.model, c = app.controller!, panel = c.panel
        panel.ignoresMouseEvents = true              // your real pointer mustn't affect the test
        var quiet: [Bool] = []
        m.dnd.recorder = { quiet.append($0) }
        await wait(0.6)
        let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens[0]
        check("sits at the top centre \(panel.frame)", panel.frame.maxY == screen.frame.maxY && abs(panel.frame.midX - screen.frame.midX) <= 1)
        check("knows this Mac's output: \(m.output.device?.symbol ?? "none")", m.output.device != nil)
        c.expand(hold: 3)
        await wait(0.8)
        check("opens to full size", panel.frame.size == AppModel.expandedSize)
        snapshot(panel.contentView!, "open")
        m.sounds.muted = true
        // Record what would be sent, so the test never touches your music or browser.
        var sent: [String] = [], opened: [URL] = []
        let saved = m.music.preferred, real = m.music.track
        if let r = real { check("reads live position \(SongBar.text(r.position)) of \(SongBar.text(r.duration))", r.duration > 0) }
        else { print("SKIP live position, no player has a song loaded") }
        m.music.recorder = { sent.append($0.rawValue + ":" + $1) }
        m.music.openURL = { opened.append($0) }
        await click(panel, 156, 125)
        await wait(0.3)
        check("clicking play starts the timer", m.timer.isRunning)
        if !m.timer.isRunning { m.toggleTimer() }
        check("a new session plays Rain", m.sounds.current == .rain && m.sounds.isRunning)
        check("and pauses every open player", sent == Player.allCases.filter(\.isRunning).map { $0.rawValue + ":if player state is playing then pause" })
        check("Do Not Disturb waits for setup", quiet.isEmpty)
        let wasEnabled = m.dnd.enabled
        m.dnd.ready = true
        m.toggleTimer(); m.toggleTimer()
        if wasEnabled { check("focus turns Do Not Disturb on", quiet == [true]) }
        m.toggleTimer()
        if wasEnabled { check("pausing turns it off", quiet == [true, false]) }
        m.toggleTimer(); m.skipPhase(); m.toggleTimer()
        check("breaks are quiet", m.sounds.current == nil)
        if wasEnabled { check("breaks leave it off", quiet == [true, false, true, false]) }
        m.skipPhase(); m.toggleTimer()
        if wasEnabled { check("next focus turns it on again", quiet.last == true) }
        m.resetTimer()
        if wasEnabled { check("reset turns it off", quiet.last == false && quiet.count == 6) }
        m.toggleTimer(); m.skipPhase()
        if wasEnabled { check("skipping turns it off", quiet.last == false && quiet.count == 8) }
        m.skipPhase(); m.toggleTimer()
        m.toggleTimer()
        m.dnd.ready = false
        m.toggleTimer()
        await click(panel, 137, 195)
        await wait(0.5)
        check("clicking Ocean switches to it", m.sounds.current == .ocean && m.sounds.isRunning)
        m.toggleTimer()
        check("pausing stops the sound", m.sounds.current == nil)
        let before = sent.count
        m.toggleTimer()
        check("resuming brings it back and leaves music alone", m.sounds.current == .ocean && sent.count == before)
        snapshot(panel.contentView!, "running")
        m.sounds.stop()
        m.music.track = Track(player: .music, title: "Test song", artist: "Test artist", playing: true)
        await click(panel, 445, 195)
        check("Lofi button opens the live stream", opened == [MusicController.lofiURL])
        if Player.spotify.url != nil {
            await click(panel, 535, 195)
            check("Spotify Lofi button plays the playlist", sent.last == "Spotify:" + MusicController.lofiScript
                  && MusicController.lofiScript.contains("play track \"spotify:playlist:") && opened.count == 1)
        }
        m.music.picking = true
        await wait(0.4)
        snapshot(panel.contentView!, "picker")
        c.expand(hold: 3)
        await click(panel, 346, 125)
        check("picking Spotify plays and remembers it", m.music.preferred == .app(.spotify) && !m.music.picking
              && sent.contains("Spotify:" + MusicController.playScript))
        m.music.picking = true
        await wait(0.4)
        c.expand(hold: 3)
        await click(panel, 518, 125)
        check("picking YouTube opens and remembers it", opened.last == MusicController.youTubeURL
              && m.music.preferred == .youtube && Source("YouTube") == .youtube && !m.music.picking)
        m.music.track = nil
        await wait(0.3)
        snapshot(panel.contentView!, "nothing-playing")
        m.music.track = Track(player: .spotify, title: "Test song", artist: "Test artist", playing: true, position: 80, duration: 240)
        await wait(0.3)
        snapshot(panel.contentView!, "song")
        m.music.preferred = saved
        m.showSettings = true
        await wait(0.4)
        snapshot(panel.contentView!, "settings")
        c.pointer = { NSPoint(x: panel.frame.midX, y: panel.frame.midY) }
        c.dragging = { true }
        await wait(0.1)
        c.dragging = { false }
        await wait(2.5)                              // the opening hold has run out by now
        check("stays open under the pointer", m.expanded)
        c.pointer = { NSPoint(x: -5000, y: -5000) }
        c.dragging = { true }
        await wait(0.8)
        check("stays open while dragging", m.expanded)
        c.dragging = { false }
        // Constant updates, faster than the window's shrink delay, must not keep it large.
        for _ in 0..<12 { m.objectWillChange.send(); await wait(0.1) }
        if m.expanded { print("still open: hold left \(c.holdUntil.timeIntervalSinceNow)s, real button \(NSEvent.pressedMouseButtons)") }
        check("closes when the pointer leaves \(panel.frame.size)", !m.expanded && panel.frame.size == m.collapsedSize)
        snapshot(panel.contentView!, "collapsed")
        m.output.device = OutputDevice(name: "Test AirPods Pro", model: "2014 4c", transport: kAudioDeviceTransportTypeBluetooth)
        m.music.track?.player = .music
        await wait(0.3)
        snapshot(panel.contentView!, "collapsed-music")
        c.pointer = { NSPoint(x: panel.frame.midX, y: panel.frame.midY) }
        check("hover area in place", c.hover.isWatching && c.hover.frame.size == panel.frame.size)
        c.hover.onEnter()
        await wait(0.6)
        check("opens on hover", m.expanded && panel.frame.size == AppModel.expandedSize)
        check("hover area survives opening", c.hover.isWatching)
        c.pointer = { NSPoint(x: -5000, y: -5000) }
        m.resetTimer()
        m.music.track = nil
        await wait(1.2)
        check("shrinks back to the bare notch when idle", panel.frame.size == m.collapsedSize)
        check("hover area survives closing", c.hover.isWatching && c.hover.frame.size == panel.frame.size)
    }
}
