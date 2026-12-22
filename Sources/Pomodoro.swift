import Foundation

/// The timer's rules. Works from end dates rather than counting ticks, so it stays right across sleep.
struct Pomodoro {
    enum Phase: String {
        case focus = "Focus", shortBreak = "Break", longBreak = "Long break"
        var isBreak: Bool { self != .focus }
    }
    struct Lengths: Equatable {
        var focus = 25, short = 5, long = 15   // minutes
        func seconds(_ p: Phase) -> TimeInterval {
            TimeInterval(60 * (p == .focus ? focus : p == .shortBreak ? short : long))
        }
    }

    private(set) var phase = Phase.focus
    private(set) var completed = 0
    private(set) var lengths: Lengths
    private var remaining: TimeInterval
    private var endDate: Date?

    init(lengths: Lengths = .init()) {
        self.lengths = lengths
        remaining = lengths.seconds(.focus)
    }

    var isRunning: Bool { endDate != nil }
    var total: TimeInterval { lengths.seconds(phase) }
    var isUntouched: Bool { !isRunning && remaining == total }

    func timeLeft(at now: Date) -> TimeInterval {
        max(0, endDate.map { $0.timeIntervalSince(now) } ?? remaining)
    }
    mutating func start(at now: Date) {
        if endDate == nil { endDate = now.addingTimeInterval(remaining) }
    }
    mutating func pause(at now: Date) {
        remaining = timeLeft(at: now)
        endDate = nil
    }
    mutating func reset() { enter(phase) }
    mutating func skip() { enter(phase == .focus ? .shortBreak : .focus) }

    /// Returns the phase that just ended, if one did. Breaks start by themselves; focus waits for you.
    mutating func tick(at now: Date) -> Phase? {
        guard isRunning, timeLeft(at: now) <= 0 else { return nil }
        let ended = phase
        if ended == .focus {
            completed += 1
            enter(completed % 4 == 0 ? .longBreak : .shortBreak)
            start(at: now)
        } else {
            enter(.focus)
        }
        return ended
    }
    mutating func setLengths(_ new: Lengths) {
        let untouched = isUntouched
        lengths = new
        if untouched { remaining = total }
    }
    private mutating func enter(_ p: Phase) {
        phase = p
        endDate = nil
        remaining = total
    }
}
