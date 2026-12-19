import OSLog
import QuartzCore

/// All callbacks are serialized on the camera queue. GPU completion is not presentation.
nonisolated struct PreviewStatistics {
    private static let log = Logger(subsystem: "EmotionalCamera", category: "recording")
    private var start = CACurrentMediaTime()
    private var lastPresentation: Double?
    /// Host time of the last display link tick and last picture shown on screen.
    private(set) var lastTick = CACurrentMediaTime()
    private(set) var lastShown = CACurrentMediaTime()
    private var intervals: [Double] = []
    private var lastTarget: Double?
    private var ticks = 0, shown = 0
    private var duration = 0.0
    private var cpu = 0.0, gpu = 0.0, age = 0.0
    /// Capture time of the camera picture on the screen.
    private(set) var lastPicture = 0.0
    private var encodedCount = 0, completedCount = 0
    var skips = 0, gaps = 0

    mutating func tick(_ target: Double) {
        lastTick = CACurrentMediaTime()
        if let lastTarget, target > lastTarget {
            duration += target - lastTarget
            ticks += 1
        }
        lastTarget = target
    }

    private var tap: Double?
    private var maximum = 0.0
    private var stop: Double?
    private var stopMaximum = 0.0

    mutating func beginStop(_ trace: RecordingTrace) {
        stop = trace.tap
        stopMaximum = 0
    }

    mutating func endStop() {
        guard stop != nil else { return }
        let gap = stopMaximum
        defer { stop = nil }
        guard gap > 0 else {
            Self.log.notice("Stop finished before next presentation")
            return
        }
        Self.log.notice("Stop max presented gap \(gap, format: .fixed(precision: 2)) ms")
    }

    mutating func beginRecording(_ trace: RecordingTrace) {
        tap = trace.tap
        maximum = 0
    }

    mutating func endMeasurement() {
        guard let tap else { return }
        let duration = min(3, CACurrentMediaTime() - tap)
        let gap = maximum
        Self.log.notice("Preview first \(duration, format: .fixed(precision: 2)) s, max presented gap \(gap, format: .fixed(precision: 2)) ms")
        self.tap = nil
    }

    mutating func presented(at time: Double) {
        guard time > 0 else { skips += 1; return }
        lastShown = max(lastShown, time)
        shown += 1
        if let lastPresentation {
            guard time > lastPresentation else { return }
            let interval = (time - lastPresentation) * 1000
            intervals.append(interval)
            if let stop, time >= stop { stopMaximum = max(stopMaximum, interval) }
            if let tap, time >= tap {
                // Include the interval spanning the tap, even if the queue stalled.
                if lastPresentation < tap + 3 { maximum = max(maximum, interval) }
                if time >= tap + 3 { endMeasurement() }
            }
        }
        lastPresentation = time
    }

    /// The simulator has no presented handler; a completed preview frame counts instead.
    mutating func pictureShown() {
        lastShown = CACurrentMediaTime()
    }

    mutating func encoded(cpu nanoseconds: UInt64, age seconds: Double) {
        lastPicture = CACurrentMediaTime() - seconds
        age += seconds * 1000
        cpu += Double(nanoseconds) / 1e6
        encodedCount += 1
    }

    mutating func completed(gpu seconds: Double) {
        guard seconds > 0 else { return }
        gpu += seconds * 1000
        completedCount += 1
    }

    mutating func reportIfNeeded(late: Int, busy: Int) {
        let now = CACurrentMediaTime()
        guard now - start >= 10 else { return }
        intervals.sort()
        let p95 = intervals.isEmpty ? -1 : intervals[(intervals.count * 95 - 1) / 100]
        let longest = intervals.last ?? -1
        let hz = duration > 0 ? Double(ticks) / duration : 0
        let ageMS = encodedCount > 0 ? age / Double(encodedCount) : -1
        let cpuMS = encodedCount > 0 ? cpu / Double(encodedCount) : -1
        let gpuMS = completedCount > 0 ? gpu / Double(completedCount) : -1
        let frames = shown, skipped = skips, ptsGaps = gaps
        Self.log.info("Preview shown \(frames), skips \(skipped), Hz \(hz, format: .fixed(precision: 1)), presented ms p95 \(p95, format: .fixed(precision: 2)), max \(longest, format: .fixed(precision: 2)), mean CPU ms \(cpuMS, format: .fixed(precision: 3)), GPU ms \(gpuMS, format: .fixed(precision: 3)), target-PTS ms \(ageMS, format: .fixed(precision: 1)), PTS gaps \(ptsGaps), since recording reset: late \(late), busy \(busy)")
        intervals.removeAll(keepingCapacity: true)
        ticks = 0
        shown = 0
        duration = 0
        age = 0
        cpu = 0
        gpu = 0
        encodedCount = 0
        completedCount = 0
        gaps = 0
        skips = 0
        start = now
    }
}

nonisolated struct RecordingTrace: Sendable {
    static let log = Logger(subsystem: "EmotionalCamera", category: "recording")
    let tap = CACurrentMediaTime()

    func step(_ name: String) {
        let elapsed = (CACurrentMediaTime() - tap) * 1000
        Self.log.notice("\(name, privacy: .public) +\(elapsed, format: .fixed(precision: 2)) ms")
    }
}
