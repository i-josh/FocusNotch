import AVFoundation

enum FocusSound: String, CaseIterable, Identifiable {
    case rain = "Rain", ocean = "Ocean", brown = "Brown noise", white = "White noise"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .rain: "cloud.rain.fill"
        case .ocean: "water.waves"
        case .brown: "waveform"
        case .white: "wind"
        }
    }
}

/// Generates samples on the audio thread. Only that thread touches it once playing.
final class NoiseGenerator: @unchecked Sendable {
    private let kind: FocusSound, rate: Float
    private var seed: UInt32
    private var brown: Float = 0, low: Float = 0, drop: Float = 0, dropLow: Float = 0
    private var wave: Float = 0, fade: Float = 0

    init(kind: FocusSound, rate: Double, seed: UInt32) {
        self.kind = kind; self.rate = Float(rate); self.seed = seed
    }
    private func random() -> Float {          // xorshift: no locks or allocation
        seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5
        return Float(seed) / Float(UInt32.max) * 2 - 1
    }
    func next() -> Float {
        let w = random()
        brown = (brown + 0.02 * w) / 1.02
        fade = min(1, fade + 1 / rate)        // one-second fade in
        let out: Float
        switch kind {
        case .white: out = w * 0.12
        case .brown: out = brown * 2.2
        case .rain:
            low += 0.35 * (w - low)
            if random() > 0.9994 { drop = 0.5 + 0.5 * abs(random()) }
            drop *= 0.996
            dropLow += 0.25 * (random() * drop - dropLow)
            out = (w - low) * 0.07 + brown * 0.5 + dropLow * 0.35
        case .ocean:
            wave += 1 / (rate * 9)            // a swell every nine seconds
            if wave >= 1 { wave -= 1 }
            let swell = pow(0.5 - 0.5 * cos(2 * .pi * wave), 2)
            low += 0.12 * (w - low)
            out = brown * (0.5 + 1.3 * swell) + low * 0.3 * swell
        }
        return max(-1, min(1, out * fade))
    }
}

private func makeNode(_ kind: FocusSound, format: AVAudioFormat) -> AVAudioSourceNode {
    let gens = (0..<Int(format.channelCount)).map {
        NoiseGenerator(kind: kind, rate: format.sampleRate, seed: 0x9E37_79B9 &+ UInt32($0) &* 7919)
    }
    return AVAudioSourceNode(format: format) { _, _, frames, list in
        for (c, buffer) in UnsafeMutableAudioBufferListPointer(list).enumerated() {
            guard let p = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            for i in 0..<Int(frames) { p[i] = gens[min(c, gens.count - 1)].next() }
        }
        return noErr
    }
}

@MainActor final class SoundPlayer: ObservableObject {
    @Published private(set) var current: FocusSound?
    @Published var volume = UserDefaults.standard.object(forKey: "volume") as? Double ?? 0.5 {
        didSet {
            applyVolume()
            UserDefaults.standard.set(volume, forKey: "volume")
        }
    }
    /// Keeps the self-test silent without changing your saved volume.
    var muted = false { didSet { applyVolume() } }
    private func applyVolume() { engine.mainMixerNode.outputVolume = muted ? 0 : Float(volume) }
    private let engine = AVAudioEngine()
    private var node: AVAudioSourceNode?
    var isRunning: Bool { engine.isRunning }

    init() {
        // Plugging in headphones stops the engine; pick up again on the new output.
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let sound = self.current else { return }
                self.play(sound)
            }
        }
    }
    func toggle(_ s: FocusSound) { current == s ? stop() : play(s) }

    func stop() {
        engine.stop()
        if let node { engine.detach(node) }
        node = nil
        current = nil
    }
    func play(_ s: FocusSound) {
        stop()
        let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        guard rate > 0, let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2) else { return }
        let n = makeNode(s, format: format)
        engine.attach(n)
        engine.connect(n, to: engine.mainMixerNode, format: format)
        applyVolume()
        node = n
        do { try engine.start(); current = s } catch { stop() }
    }
}
