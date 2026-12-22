import AppKit
import CoreAudio

/// Where sound is coming out, and the icon that matches it.
struct OutputDevice: Equatable {
    var name: String, symbol: String
    /// "Sam's AirPods Pro" becomes "AirPods Pro", to fit beside the notch.
    var shortName: String {
        guard let r = name.range(of: "['’]s ", options: .regularExpression), r.upperBound < name.endIndex else { return name }
        return String(name[r.upperBound...])
    }

    init(name: String, model: String = "", transport: UInt32) {
        self.name = name
        symbol = Self.candidates(name.lowercased(), model, transport)
            .first { NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil } ?? "speaker.wave.2.fill"
    }

    /// Best match first. Later entries cover older versions of macOS that lack the newer icons.
    private static func candidates(_ name: String, _ model: String, _ transport: UInt32) -> [String] {
        func has(_ words: String...) -> Bool { words.contains { name.contains($0) } }

        // Bluetooth devices report "product vendor" in hex. That survives renaming; 4c is Apple, which includes Beats.
        let ids = model.split(separator: " ").compactMap { Int($0, radix: 16) }
        if ids.count == 2, ids[1] == 0x4c, let s = apple[ids[0]] { return [s] + fallback(s) }

        if has("airpods max") { return ["airpods.max", "headphones"] }
        if has("airpods pro 3") { return ["airpods.pro.gen3", "airpods.pro"] }
        if has("airpods pro") { return ["airpods.pro", "airpodspro"] }
        if has("airpods") { return ["airpods"] }
        if has("earpods") { return ["earpods", "headphones"] }
        if has("homepod mini") { return ["homepodmini.fill", "homepod.mini.fill", "homepod.fill"] }
        if has("homepod") { return ["homepod.fill"] }
        if has("beats", "powerbeats") { return has("pill") ? ["beats.pill.fill", "beats.pill"] : has("buds", "fit") ? ["beats.studiobuds"] : ["beats.headphones"] }

        let overEar = ["headphones.over.ear", "headphones"], stemless = ["earbuds.stemless", "earbuds", "headphones"]
        // Sony: WH is over the ear, WF is earbuds, WI is a neckband, SRS is a speaker.
        if has("wh-", "wh1000") { return overEar }
        if has("wf-", "wf1000", "linkbuds") { return stemless }
        if has("wi-") { return ["headphones"] }
        if has("srs-", "ult field") { return ["hifispeaker.fill"] }
        // Other makers
        if has("nothing ear", "ear (", "freebuds", "soundcore life p", "enco") { return ["earbuds", "headphones"] }
        if has("buds", "true wireless", "tws", "in-ear") { return stemless }
        if has("headset") { return ["headset", "headphones"] }
        if has("quietcomfort", "bose qc", "bose nc", "momentum", "over-ear") { return overEar }
        if has("speaker", "soundlink", "sonos", "boom", "jbl flip", "jbl charge", "jbl go", "soundbar"), !has("display"),
           ![kAudioDeviceTransportTypeBuiltIn, kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort].contains(transport) { return ["hifispeaker.fill"] }
        if has("headphone") { return ["headphones"] }

        switch transport {
        case kAudioDeviceTransportTypeBuiltIn:
            if has("mac mini") { return ["macmini.fill"] }
            if has("mac studio") { return ["macstudio.fill"] }
            if has("imac") { return ["desktopcomputer"] }
            return ["macbook", "laptopcomputer"]
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return ["headphones"]
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort, kAudioDeviceTransportTypeThunderbolt:
            return has("tv") ? ["tv.fill"] : ["display"]
        case kAudioDeviceTransportTypeAirPlay: return has("tv") ? ["appletv.fill", "tv.fill"] : ["airplay.audio", "airplayaudio"]
        case kAudioDeviceTransportTypeUSB: return has("display") ? ["display"] : ["hifispeaker.fill"]
        default: return ["speaker.wave.2.fill"]
        }
    }

    private static func fallback(_ s: String) -> [String] {
        s.hasPrefix("airpods.pro") ? ["airpods.pro", "airpodspro"] : s == "airpods.max" ? ["airpodsmax", "headphones"]
            : s.hasPrefix("airpods") ? ["airpods"] : ["beats.headphones", "headphones"]
    }
    private static let apple: [Int: String] = [
        0x2002: "airpods", 0x200F: "airpods", 0x2013: "airpods.gen3",
        0x2019: "airpods.gen4", 0x201B: "airpods.gen4", 0x201C: "airpods.gen4", 0x201E: "airpods.gen4", 0x2020: "airpods.gen4",
        0x2030: "airpods.gen4", 0x2036: "airpods.gen4",       // fifth generation: macOS uses the same icon
        0x200E: "airpods.pro.gen1", 0x2014: "airpods.pro", 0x2024: "airpods.pro", 0x2027: "airpods.pro.gen3",
        0x200A: "airpods.max", 0x201F: "airpods.max", 0x202D: "airpods.max",
        0x2003: "beats.powerbeats3", 0x200D: "beats.powerbeats", 0x200B: "beats.powerbeats.pro", 0x201D: "beats.powerbeats.pro.2",
        0x2005: "beats.earphones", 0x2010: "beats.earphones",
        0x2006: "beats.headphones", 0x2009: "beats.headphones", 0x200C: "beats.headphones",
        0x2017: "beats.headphones", 0x2025: "beats.headphones", 0x2038: "beats.headphones",
        0x2011: "beats.studiobuds", 0x2016: "beats.studiobuds.plus", 0x2026: "beats.solobuds",
        0x2012: "beats.fit.pro", 0x202F: "beats.fit.pro", 0x201A: "beats.pill",
    ]
}

/// Follows the Mac's chosen sound output.
@MainActor final class OutputWatcher: ObservableObject {
    @Published var device: OutputDevice?

    init() {
        var a = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }
    func refresh() {
        let id = Self.number(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice)
        let name = id == 0 ? "" : Self.text(id, kAudioObjectPropertyName)
        let new = name.isEmpty ? nil : OutputDevice(name: name, model: Self.text(id, kAudioDevicePropertyModelUID),
                                                    transport: Self.number(id, kAudioDevicePropertyTransportType))
        if new != device { device = new }
    }
    private static func address(_ s: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        .init(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }
    private static func number(_ id: AudioObjectID, _ s: AudioObjectPropertySelector) -> UInt32 {
        var a = address(s), value: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &value) == noErr ? value : 0
    }
    private static func text(_ id: AudioObjectID, _ s: AudioObjectPropertySelector) -> String {
        var a = address(s), value: Unmanaged<CFString>?, size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &value) == noErr else { return "" }
        return value?.takeRetainedValue() as String? ?? ""
    }
}
