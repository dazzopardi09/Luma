import Foundation
import AVFoundation

// Exercise the actual HTTP player with the same 26-segment combined window as Player.m.
// Publishing stops when the consumer stops acknowledging complete segments.
final class Window:@unchecked Sendable {
    private let folder:URL
    private let header:String
    private let parts:[String]
    private var published=0
    init(_ dir:URL)throws{
        folder=dir
        let original=try String(contentsOf:dir.appendingPathComponent("all.m3u8"),encoding:.utf8)
        var list=original.components(separatedBy:"#EXTINF:")
        header=list.removeFirst();parts=list
        precondition(parts.count>=27)
        try publish(6)
    }
    func received(_ number:Int32) {
        do{try publish(Int(number)+14)}catch{print("playlist failure");exit(2)}
    }
    private func publish(_ end:Int)throws{
        let high=min(parts.count,end)
        guard high>published else{return}
        let low=max(0,high-26)
        var text=header.replacingOccurrences(of:"#EXT-X-MEDIA-SEQUENCE:0\n",with:"#EXT-X-MEDIA-SEQUENCE:\(low)\n")
        for entry in parts[low..<high]{text+="#EXTINF:"+entry}
        try text.write(to:folder.appendingPathComponent("play.m3u8"),atomically:true,encoding:.utf8)
        published=high
    }
}
@main struct WindowCheck {
    @MainActor static func main() async throws {
        let source=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        let window=try Window(source)
        let server=try Loopback(folder:source){window.received($0)}
        server.start();defer{server.stop()}
        for _ in 0..<80 where server.url==nil {try await Task.sleep(for:.milliseconds(30))}
        guard let url=server.url else{throw Failure.url}
        let item=AVPlayerItem(url:url)
        item.preferredForwardBufferDuration=PlaybackClock.bufferSeconds
        let player=AVPlayer()
        player.isMuted=true;player.allowsExternalPlayback=false;player.automaticallyWaitsToMinimizeStalling=true
        var current=0.0,prior=0.0,skipped=false
        let clock=PlaybackClock()
        clock.start(player,item:item,origin:180,mayRecover:{current>1}){t in current=t-180}
        player.replaceCurrentItem(with:item)
        defer{clock.stop();player.pause();player.replaceCurrentItem(with:nil)}
        var started=false,lastProgress=ProcessInfo.processInfo.systemUptime
        var stalls=0,waiting=false
        for _ in 0..<1300 {
            try await Task.sleep(for:.milliseconds(100))
            guard item.status != .failed,player.isMuted,!player.isExternalPlaybackActive else{throw Failure.playback}
            if !started,item.status == .readyToPlay {started=true;player.play()}
            if current>1 && player.timeControlStatus == .waitingToPlayAtSpecifiedRate {
                if !waiting {stalls+=1;waiting=true}
            }else{waiting=false}
            if current>prior+0.05 {lastProgress=ProcessInfo.processInfo.systemUptime;prior=current}
            if ProcessInfo.processInfo.systemUptime-lastProgress>15 {print("Stuck at",current);throw Failure.stalled}
            if !skipped && current>47 {
                skipped=true
                let goal=player.currentTime().seconds-5
                let ok=await player.seek(to:CMTime(seconds:goal,preferredTimescale:600),toleranceBefore:.zero,toleranceAfter:.zero)
                guard ok,abs(player.currentTime().seconds-goal)<0.5 else{throw Failure.seek}
                prior=goal
            }
            if current>76 {
                guard skipped,abs(item.currentTime().seconds-current)<0.2 else{throw Failure.clock}
                guard clock.realignments==0 else{throw Failure.clock}
                print("PASS rolling playlist, backward seek, source origin and 76s milestone. Waits after startup including seek:",stalls);return
            }
        }
        throw Failure.stalled
    }
    enum Failure:Error{case url,playback,stalled,seek,clock}
}
