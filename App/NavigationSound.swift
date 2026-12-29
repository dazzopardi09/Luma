import Foundation

// The library draws several kinds of focus inside one tvOS button.
enum LibraryFocus: Equatable {
    case sidebar(Int), toolbar, tile(Int, Int)
    case action(Int), season(Int), episode(Int), setting(Int)
    case menu(Int), source(Int)
}

struct FocusFeedback {
    private var last = -Double.infinity

    mutating func shouldPlay(from: LibraryFocus, to: LibraryFocus, enabled: Bool,
                             active: Bool, now: TimeInterval) -> Bool {
        // A held arrow steps every 125–160 ms. Discard bursts, never queue sounds.
        guard enabled, active, from != to, now - last >= 0.080 else { return false }
        last = now
        return true
    }

    // A short, softly damped beep. Generate once, with a silent first and last sample.
    static let wave: Data = {
        let rate = 48_000, count = 2_880
        var bytes = Data()
        func write<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { bytes.append(contentsOf: $0) }
        }
        bytes.append(contentsOf: "RIFF".utf8)
        write(UInt32(36 + count * 2))
        bytes.append(contentsOf: "WAVEfmt ".utf8)
        write(UInt32(16))
        write(UInt16(1))
        write(UInt16(1))
        write(UInt32(rate))
        write(UInt32(rate * 2))
        write(UInt16(2))
        write(UInt16(16))
        bytes.append(contentsOf: "data".utf8)
        write(UInt32(count * 2))
        for i in 0..<count {
            let t = Double(i) / Double(rate)
            let fade = min(1.0, Double(min(i, count - 1 - i)) / 96.0)
            let phase = 2 * Double.pi * (890 - 1250 * t) * t
            let tone = sin(phase) + 0.23 * exp(-180 * t) * sin(2.24 * phase)
            write(Int16((4400 * fade * exp(-58 * t) * tone).rounded()))
        }
        return bytes
    }()
}

#if os(tvOS)
import AVFoundation
import UIKit

@MainActor final class NavigationSound {
    private var feedback = FocusFeedback()
    private var player: AVAudioPlayer?

    func moved(from: LibraryFocus, to: LibraryFocus, enabled: Bool) {
        #if LUMA_REVIEW
        guard ProcessInfo.processInfo.environment["LUMA_FOCUS_CHECK"] == "1",
              ProcessInfo.processInfo.environment["LUMA_MUTED"] != "1" else { return }
        #endif
        guard feedback.shouldPlay(from: from, to: to, enabled: enabled,
                active: UIApplication.shared.applicationState == .active,
                now: ProcessInfo.processInfo.systemUptime),
              player?.isPlaying != true else { return }
        if player == nil {
            player = try? AVAudioPlayer(data: FocusFeedback.wave, fileTypeHint: AVFileType.wav.rawValue)
        }
        guard let player else { return }
        player.currentTime = 0
        if !player.play() { self.player = nil }
    }

    func stop() {
        player?.stop()
        player = nil
        feedback = FocusFeedback()
    }
}
#endif
