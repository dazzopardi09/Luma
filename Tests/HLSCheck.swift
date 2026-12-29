import AVFoundation
import Foundation

@main struct HLSCheck {
    enum Failure: Error {case listener, stalled, missingAudio, playback}
    @MainActor static func main() async { do { try await run() } catch { print("HLS check failed",error);exit(1) } }
    @MainActor static func run() async throws {
        let root=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        let listener=try Loopback(folder:root) {_ in}
        listener.start()
        defer {listener.stop()}
        for _ in 0..<60 where listener.url==nil {try await Task.sleep(nanoseconds:50_000_000)}
        guard let url=listener.url else {throw Failure.listener}
        let player=AVPlayer()
        player.isMuted=true
        player.allowsExternalPlayback=false
        let u=CommandLine.arguments.count>2 ? (CommandLine.arguments[2]=="mp4" ? root.appendingPathComponent("merged.mp4") : url.deletingLastPathComponent().appendingPathComponent("index.m3u8")) : url
        let item=AVPlayerItem(url:u)
        player.replaceCurrentItem(with:item)
        defer {player.pause(); player.replaceCurrentItem(with:nil)}
        var started=false
        for _ in 0..<180 {
            guard player.isMuted && !player.isExternalPlaybackActive else {throw Failure.playback}
            if item.status == .failed {print("item failure",String(describing:item.error));for ev in item.errorLog()?.events ?? [] { print(ev.errorStatusCode, ev.errorComment ?? "") };throw Failure.playback}
            if item.status == .readyToPlay && !started {started=true;player.play()}
            if item.currentTime().seconds > 3 && player.timeControlStatus == .playing {
                let audio = item.tracks.filter{$0.isEnabled && $0.assetTrack?.mediaType == .audio}
                print("AVPlayer muted playback \(item.currentTime().seconds) enabled audio tracks \(audio.count)")
                guard !audio.isEmpty else {throw Failure.missingAudio}
                return
            }
            try await Task.sleep(nanoseconds:100_000_000)
        }
        throw Failure.stalled
    }
}
