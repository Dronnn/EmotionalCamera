import Foundation

/// Camera PTS and host time share a time base. Only slider changes introduce new segments.
nonisolated final class EffectClock: @unchecked Sendable {
    /// Live sound and the display sample the same host timeline, including capture and mask latency.
    static let screenDelay = 0.07

    struct Timeline: Sendable {
        fileprivate struct Span: Sendable {
            let camera: Double
            let effect: Double
            let speed: Float
        }

        fileprivate var spans: [Span] = []

        func effectTime(at camera: Double) -> Double {
            guard let span = spans.last(where: { $0.camera <= camera }) ?? spans.first else { return 0 }
            return span.effect + (camera - span.camera) * Double(span.speed)
        }

        /// Presentation targets can overlap during a refresh-rate change. Never rewind or
        /// accumulate a nominal frame duration. The next valid target catches up immediately.
        func previewTime(at target: Double, after previous: Double) -> Double {
            max(previous, effectTime(at: target - EffectClock.screenDelay))
        }

        /// Map each note's onset back to real time so a speed change never restarts its tail.
        func cameraTime(at effect: Double) -> Double {
            guard let span = spans.last(where: { $0.effect <= effect }) ?? spans.first else { return 0 }
            return span.camera + (effect - span.effect) / Double(span.speed)
        }
    }

    private let lock = NSLock()
    private var history = Timeline()
    private var latest: Double?

    var timeline: Timeline { lock.withLock { history } }
    var time: Double { lock.withLock { latest.map { history.effectTime(at: $0) } ?? 0 } }

    @discardableResult
    func advance(to camera: Double, speed: Float) -> Double {
        lock.withLock {
            if let latest {
                if camera <= latest { return history.effectTime(at: latest) }
                change(speed, at: latest)
            } else {
                history.spans.append(.init(camera: camera, effect: 0, speed: speed))
            }
            latest = camera
            return history.effectTime(at: camera)
        }
    }

    func setSpeed(_ speed: Float, at camera: Double? = nil) {
        lock.withLock {
            guard let latest else { return }
            change(speed, at: max(camera ?? latest, latest))
        }
    }

    private func change(_ speed: Float, at camera: Double) {
        guard let last = history.spans.last, speed != last.speed else { return }
        let start = max(camera, last.camera)
        let effect = history.effectTime(at: start)
        if last.camera == start { history.spans.removeLast() }
        history.spans.append(.init(camera: start, effect: effect, speed: speed))
        // Keep the longest ringing note (3.2 seconds) plus capture and scheduling latency.
        while history.spans.count > 1, history.spans[1].camera < start - 5 {
            history.spans.removeFirst()
        }
    }
}
