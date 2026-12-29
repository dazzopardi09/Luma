// Pure policy for file playback. The clock reported by AVPlayer is relative
// to the keyframe selected by the local repackager.
enum ResumePolicy {
    // Persisted timing may come from an older build. Bound it before any
    // adjustment or conversion to MediaSource's signed 32-bit milliseconds.
    static func boundedDelay(_ milliseconds: Int) -> Int {
        min(1000,max(-1000,milliseconds))
    }

    static let minimum = 10.0
    static let endTolerance = 8.0

    // Stored times are also used in an Int conversion for the Resume label
    // and a microsecond timestamp for FFmpeg. Reject corrupt values first.
    static func restored(_ value: Double) -> Double {
        value.isFinite && value >= minimum && value <= Double(Int32.max) ? value : 0
    }

    static func checkpoint(elapsed: Double, origin: Double, duration: Double,
                           resumeFloor: Double) -> Double? {
        guard elapsed.isFinite, elapsed > 0, origin.isFinite,
              duration.isFinite, duration >= 0 else { return nil }
        let position = elapsed + origin
        // Ignore initial zero, brief failed restarts and keyframe preroll.
        // The caller releases this floor on the first accepted checkpoint.
        guard restored(position) > 0, position >= resumeFloor else { return nil }
        // Keep a usable point until a genuine end notification arrives.
        guard duration == 0 || position < duration - endTolerance else { return nil }
        return position
    }

    // Called only for didPlayToEndTime. A truncated playlist can end normally
    // from the system player's perspective while the source has time left.
    static func reachedEnd(elapsed: Double, origin: Double, duration: Double) -> Bool {
        guard elapsed.isFinite, elapsed > 0, origin.isFinite,
              duration.isFinite, duration >= 0 else { return false }
        let position = elapsed + origin
        guard position.isFinite, position > 0, position <= Double(Int32.max) else { return false }
        return duration > 0 && position >= duration - endTolerance
    }
}

// A resume seek starts on a preceding keyframe. Protect the bookmark during
// that preroll, but release it on a backward jump from an observed position.
struct ResumeSession {
    private var floor: Double
    private var lastElapsed: Double?

    init(saved: Double = 0) {
        floor = ResumePolicy.restored(saved)
    }

    mutating func observe(_ elapsed: Double) {
        guard elapsed.isFinite, elapsed >= 0 else { return }
        if let previous = lastElapsed, elapsed < previous - 0.5 {
            floor = 0
        }
        lastElapsed = elapsed
    }

    mutating func checkpoint(elapsed: Double, origin: Double, duration: Double) -> Double? {
        observe(elapsed)
        let point = ResumePolicy.checkpoint(elapsed: elapsed, origin: origin,
                                            duration: duration, resumeFloor: floor)
        if point != nil { floor = 0 }
        return point
    }
}
