import SwiftUI

/// Flares out at the top so it looks attached to the screen edge, like the real notch.
struct NotchShape: Shape {
    var flare: CGFloat, radius: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(flare, radius) }
        set { flare = newValue.first; radius = newValue.second }
    }
    func path(in r: CGRect) -> Path {
        var p = Path()
        let l = r.minX + flare, rt = r.maxX - flare
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: l, y: r.minY + flare), control: CGPoint(x: l, y: r.minY))
        p.addLine(to: CGPoint(x: l, y: r.maxY - radius))
        p.addQuadCurve(to: CGPoint(x: l + radius, y: r.maxY), control: CGPoint(x: l, y: r.maxY))
        p.addLine(to: CGPoint(x: rt - radius, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: rt, y: r.maxY - radius), control: CGPoint(x: rt, y: r.maxY))
        p.addLine(to: CGPoint(x: rt, y: r.minY + flare))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: rt, y: r.minY))
        p.closeSubpath()
        return p
    }
}

extension Player {
    var color: Color {
        switch self {
        case .spotify: Color(red: 0.12, green: 0.84, blue: 0.38)
        case .music: Color(red: 0.98, green: 0.18, blue: 0.29)
        }
    }
}

extension Pomodoro.Phase {
    var color: Color { isBreak ? .mint : .orange }
}

struct RootView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        let size = model.expanded ? AppModel.expandedSize : model.collapsedSize
        ZStack(alignment: .top) {
            NotchShape(flare: model.expanded ? 12 : 5, radius: model.expanded ? 26 : 10).fill(.black)
            if model.expanded {
                ExpandedView(model: model).transition(.opacity)
            } else if model.hasActivity {
                CollapsedView(model: model).transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: model.expanded)
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: model.collapsedSize)
        // The window changes size at once, so the panel animates on a stage that never does. Otherwise it drifts up from the middle.
        .frame(width: AppModel.expandedSize.width, height: AppModel.expandedSize.height, alignment: .top)
        .geometryGroup()
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
    }
}

struct Artwork: View {
    @ObservedObject var music: MusicController
    let size: CGFloat
    var body: some View {
        Group {
            if let art = music.artwork {
                Image(nsImage: art).resizable().scaledToFill()
            } else if let url = music.track?.player.url {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
            } else {
                Image(systemName: "music.note").foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size / 5))
        .accessibilityHidden(true)
    }
}

struct Ring: View {
    let progress: Double, color: Color, width: CGFloat
    var body: some View {
        Circle().stroke(color.opacity(0.22), lineWidth: width)
            .overlay(Circle().trim(from: 0, to: 1 - progress)
                .stroke(color, style: .init(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90)))
    }
}

struct CollapsedView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        HStack {
            HStack(spacing: 6) {
                if model.musicPlaying {
                    Artwork(music: model.music, size: 20)
                } else {
                    Ring(progress: model.progress, color: model.timer.phase.color, width: 3).frame(width: 15, height: 15)
                }
                if let d = model.output.device { DeviceIcon(device: d, size: 12) }
            }
            .padding(.leading, 14)
            .frame(width: AppModel.wing, alignment: .leading)
            Spacer()
            Group {
                if model.timerActive {
                    Text(model.clock).font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(model.timer.phase.color)
                        .opacity(model.timer.isRunning ? 1 : 0.5)
                } else {
                    Image(systemName: "waveform").font(.system(size: 12))
                        .foregroundStyle(model.music.track?.player.color ?? .white)
                }
            }.frame(width: AppModel.wing)
        }
        .frame(height: model.notch.height)
        .frame(maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .top) {
            if model.showsSongBar, let t = model.music.track {
                SongBar(track: t, height: AppModel.songBar, color: t.player.color)
                    .frame(height: AppModel.songBar)
                    .padding(.horizontal, 18).padding(.top, model.notch.height + AppModel.songGap)
            }
        }
    }
}

struct DeviceIcon: View {
    let device: OutputDevice, size: CGFloat
    var body: some View {
        Image(systemName: device.symbol).font(.system(size: size, weight: .medium))
            .foregroundStyle(.white.opacity(0.85))
            .fixedSize()
            .help("Playing on \(device.name)").accessibilityLabel("Playing on \(device.name)")
    }
}

struct SongBar: View {
    let track: Track, height: CGFloat
    var showsTimes = false
    var color = Color.white
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = track.elapsed(at: max(context.date, track.checked))
            HStack(spacing: 7) {
                if showsTimes { time(elapsed) }
                GeometryReader { g in
                    Capsule().fill(.white.opacity(0.22))
                        .overlay(alignment: .leading) {
                            Capsule().fill(color).frame(width: g.size.width * elapsed / max(track.duration, 1))
                        }
                }.frame(height: height)
                if showsTimes { time(track.duration) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Song progress")
            .accessibilityValue("\(Self.text(elapsed)) of \(Self.text(track.duration))")
        }
    }
    private func time(_ s: TimeInterval) -> some View {
        Text(Self.text(s)).font(.system(size: 10, weight: .medium).monospacedDigit()).foregroundStyle(.white.opacity(0.6)).fixedSize()
    }
    static func text(_ s: TimeInterval) -> String {
        let s = Int(s)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct IconButton: View {
    let icon: String, label: String
    var size: CGFloat = 13
    let action: () -> Void
    @State private var hover = false
    init(_ icon: String, _ label: String, size: CGFloat = 13, action: @escaping () -> Void) {
        self.icon = icon; self.label = label; self.size = size; self.action = action
    }
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: size, weight: .semibold))
                .frame(width: size + 15, height: size + 15)
                .background(Circle().fill(.white.opacity(hover ? 0.16 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

struct ExpandedView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(model.timer.completed == 0 ? "FocusNotch"
                     : "\(model.timer.completed) session\(model.timer.completed == 1 ? "" : "s") done")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.6))
                Spacer()
                if let d = model.output.device {
                    HStack(spacing: 5) {
                        DeviceIcon(device: d, size: 12)
                        Text(d.shortName).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.6))
                            .lineLimit(1)
                    }.frame(maxWidth: 130, alignment: .trailing)     // stays clear of the real notch
                }
                IconButton(model.showSettings ? "xmark" : "gearshape.fill",
                           model.showSettings ? "Close settings" : "Settings", size: 11) { model.showSettings.toggle() }
            }
            .frame(height: model.notch.height)
            if model.showSettings {
                SettingsView(model: model).frame(maxHeight: .infinity)
            } else {
                HStack(spacing: 20) {
                    TimerView(model: model).frame(width: 236, alignment: .leading)
                    Rectangle().fill(.white.opacity(0.12)).frame(width: 1, height: 84)
                    MusicView(music: model.music, openYouTube: model.openYouTube).frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: .infinity)
                SoundBar(sounds: model.sounds, playLofi: model.playLofi, playLofiPlaylist: model.playLofiPlaylist)
            }
        }
        .padding(.horizontal, 30)
        .padding(.bottom, 16)
        .frame(width: AppModel.expandedSize.width, height: AppModel.expandedSize.height)
    }
}

struct TimerView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        HStack(spacing: 18) {
            Ring(progress: model.progress, color: model.timer.phase.color, width: 7)
                .frame(width: 94, height: 94)
                .overlay(Text(model.clock).font(.system(size: 22, weight: .semibold, design: .rounded).monospacedDigit()))
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.timer.phase.rawValue).font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(model.timer.phase.color)
                    Text(status).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
                }
                HStack(spacing: 2) {
                    IconButton(model.timer.isRunning ? "pause.fill" : "play.fill",
                               model.timer.isRunning ? "Pause timer" : "Start timer", size: 17) { model.toggleTimer() }
                    IconButton("arrow.counterclockwise", "Reset timer") { model.resetTimer() }
                    IconButton("forward.end.fill", model.timer.phase.isBreak ? "Skip to focus" : "Skip to break") { model.skipPhase() }
                }.padding(.leading, -7)
            }
        }
    }
    private var status: String {
        if model.timer.isRunning { return model.timer.phase.isBreak ? "Step away a bit" : "In progress" }
        return model.timerActive ? "Paused" : "Ready to start"
    }
}

struct MusicView: View {
    @ObservedObject var music: MusicController
    let openYouTube: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if music.picking || (music.track == nil && music.preferred == nil) {
                picker
            } else if let t = music.track {
                HStack(spacing: 11) {
                    Artwork(music: music, size: 46)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.title).font(.system(size: 13, weight: .semibold))
                        Text(t.artist).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
                    }.lineLimit(1)
                }
                if t.duration > 0 { SongBar(track: t, height: 4, showsTimes: true) }
                HStack(spacing: 6) {
                    IconButton("backward.fill", "Previous track") { music.previous() }
                    IconButton(t.playing ? "pause.fill" : "play.fill", t.playing ? "Pause music" : "Play music", size: 17) { music.playPause() }
                    IconButton("forward.fill", "Next track") { music.next() }
                    changeButton
                }
            } else if let source = music.preferred {
                Text("Nothing playing").font(.system(size: 13, weight: .semibold))
                HStack(spacing: 6) {
                    switch source {
                    case .app(let p): Button("Play \(p.name)") { music.choose(p) }.controlSize(.small)
                    case .youtube: Button("Open YouTube", action: openYouTube).controlSize(.small)
                    }
                    changeButton
                }
            }
            if music.needsPermission {
                Text("To control music, allow FocusNotch in System Settings › Privacy & Security › Automation.")
                    .font(.system(size: 10)).foregroundStyle(.yellow).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
    private var changeButton: some View {
        IconButton("arrow.left.arrow.right", "Change music player", size: 11) { music.picking = true }
    }
    private var picker: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Play music with").font(.system(size: 13, weight: .semibold))
                if music.picking && (music.track != nil || music.preferred != nil) {
                    IconButton("xmark", "Cancel", size: 9) { music.picking = false }
                }
            }.frame(height: 24)
            HStack(spacing: 8) {
                ForEach(Player.installed, id: \.self) { p in
                    PlayerTile(name: p.name, selected: music.preferred == .app(p)) { music.choose(p) } icon: {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: p.url?.path ?? "")).resizable()
                    }
                }
                PlayerTile(name: "YouTube", selected: music.preferred == .youtube, action: openYouTube) {
                    Image(systemName: "play.rectangle.fill").resizable().scaledToFit().foregroundStyle(.red).padding(3)
                }
            }
        }
    }
}

struct PlayerTile<Icon: View>: View {
    let name: String, selected: Bool
    let action: () -> Void
    @ViewBuilder let icon: Icon
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                icon.frame(width: 32, height: 32)
                Text(name).font(.system(size: 10, weight: .medium)).lineLimit(1).fixedSize()
            }
            .frame(width: 78, height: 62)
            .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(hover ? 0.2 : 0.1)))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(selected ? 0.6 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityLabel("Play \(name)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct LofiChip<Icon: View>: View {
    let service: String, color: Color
    let action: () -> Void
    @ViewBuilder let icon: Icon
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) { icon; Text("Lofi Girl") }
                .font(.system(size: 11, weight: .medium)).lineLimit(1).fixedSize()
                .padding(.horizontal, 9).frame(height: 26)
                .background(Capsule().fill(color))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("Play Lofi Girl on \(service)")
        .accessibilityLabel("Play Lofi Girl on \(service)")
    }
}

struct SoundBar: View {
    @ObservedObject var sounds: SoundPlayer
    let playLofi: () -> Void, playLofiPlaylist: () -> Void
    var body: some View {
        HStack(spacing: 6) {
            ForEach(FocusSound.allCases) { s in
                let on = sounds.current == s
                Button { sounds.toggle(s) } label: {
                    Label(s.rawValue, systemImage: s.icon).font(.system(size: 11, weight: .medium)).lineLimit(1).fixedSize()
                        .padding(.horizontal, 9).padding(.vertical, 6)
                        .foregroundStyle(on ? .black : .white)
                        .background(Capsule().fill(.white.opacity(on ? 0.95 : 0.12)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            LofiChip(service: "YouTube", color: .red.opacity(0.75), action: playLofi) {
                Image(systemName: "play.rectangle.fill")
            }
            if let app = Player.spotify.url {
                LofiChip(service: "Spotify", color: Player.spotify.color.opacity(0.55), action: playLofiPlaylist) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 15, height: 15)
                }
            }
            Spacer(minLength: 8)
            Slider(value: $sounds.volume, in: 0...1).controlSize(.mini).frame(width: 74)
                .help("Focus sound volume").accessibilityLabel("Focus sound volume")
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        HStack(alignment: .top, spacing: 40) {
            VStack(spacing: 9) {
                row("Focus", $model.lengths.focus, 5...120, 5)
                row("Break", $model.lengths.short, 1...30, 1)
                row("Long break", $model.lengths.long, 5...60, 5)
            }.frame(width: 230)
            VStack(alignment: .leading, spacing: 10) {
                Toggle("Do Not Disturb while focusing", isOn: Binding(get: { model.dnd.enabled }, set: { model.dnd.setEnabled($0) }))
                    .toggleStyle(.switch).controlSize(.small)
                if model.dnd.enabled && !model.dnd.ready {
                    HStack(spacing: 8) {
                        Button("Set up") { model.dnd.setUp() }.controlSize(.small)
                        Text("Click Add Shortcut when asked").font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
                    }
                } else if model.dnd.failed {
                    Text("Couldn't switch it. Try running the FocusNotch shortcuts in the Shortcuts app.")
                        .font(.system(size: 10)).foregroundStyle(.yellow).fixedSize(horizontal: false, vertical: true)
                }
                Toggle("Open at login", isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
                    .toggleStyle(.switch).controlSize(.small)
                Button("Quit FocusNotch") { NSApp.terminate(nil) }.controlSize(.small)
            }
            Spacer(minLength: 0)
        }.font(.system(size: 13))
    }
    private func row(_ name: String, _ value: Binding<Int>, _ range: ClosedRange<Int>, _ step: Int) -> some View {
        HStack {
            Text(name)
            Spacer()
            Text("\(value.wrappedValue) min").monospacedDigit().foregroundStyle(.white.opacity(0.7))
            Stepper(name, value: value, in: range, step: step).labelsHidden()
        }
    }
}
