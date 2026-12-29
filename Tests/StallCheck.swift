import Foundation
import AVFoundation

// Record the actual AVPlayer command as well as the policy decision. This
// forwards the unchanged request to AVFoundation without emulating playback.
private final class MeasuredPlayer:AVPlayer, @unchecked Sendable {
    private(set) var requests=[(Double,Double,Double,Double)]()
    override func seek(to time:CMTime,toleranceBefore before:CMTime,toleranceAfter after:CMTime) {
        requests.append((currentTime().seconds,time.seconds,before.seconds,after.seconds))
        super.seek(to:time,toleranceBefore:before,toleranceAfter:after)
    }
}

@main struct StallCheck {
    enum Failure: Error {case noURL, playback, noStall, noRecovery, clockError}
    @MainActor static func main() async {
        do {try await run()} catch {print("FAIL:",error);exit(1)}
    }
    @MainActor static func run() async throws {
        let fm=FileManager.default
        let source=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        let root=source.deletingLastPathComponent().appendingPathComponent("stall-"+UUID().uuidString)
        try fm.createDirectory(at:root,withIntermediateDirectories:false)
        defer {try? fm.removeItem(at:root)}
        for file in try fm.contentsOfDirectory(at:source,includingPropertiesForKeys:nil) where ["mp4","m4s"].contains(file.pathExtension) {
            try fm.copyItem(at:file,to:root.appendingPathComponent(file.lastPathComponent))
        }
        let dest=root.appendingPathComponent("play.m3u8")
        let playlist=try String(contentsOf:source.appendingPathComponent("play.m3u8"),encoding:.utf8)
        let short=playlist.components(separatedBy:"#EXTINF:").prefix(5).joined(separator:"#EXTINF:")
        try short.write(to:dest,atomically:true,encoding:.utf8)
        let server=try Loopback(folder:root){_ in};server.start()
        defer{server.stop()}
        for _ in 0..<60 where server.url==nil {try await Task.sleep(for:.milliseconds(50))}
        guard let url=server.url else {throw Failure.noURL}
        let player=MeasuredPlayer()
        player.isMuted=true;player.allowsExternalPlayback=false
        player.automaticallyWaitsToMinimizeStalling=true
        let item=AVPlayerItem(url:url)
        item.preferredForwardBufferDuration=PlaybackClock.bufferSeconds
        let video=AVPlayerItemVideoOutput(pixelBufferAttributes:nil)
        item.add(video)
        var decoded=0,maxDiff=0.0
        var sample=0.0,updates=0,post=0,worst=0.0
        var stalled=false,restored=false,started=false
        let start=ProcessInfo.processInfo.systemUptime
        func elapsed()->Double {ProcessInfo.processInfo.systemUptime-start}
        var stallTime=0.0
        let watch=PlaybackClock()
        watch.start(player,item:item,origin:0,mayRecover:{started && sample>1}){time in sample=time;updates+=1}
        defer{watch.stop()}
        player.replaceCurrentItem(with:item)
        defer {player.pause();player.replaceCurrentItem(with:nil)}
        var blocked=false
        var previous=AVPlayer.TimeControlStatus.paused
        while elapsed()<42 {
            try await Task.sleep(for:.milliseconds(20))
            guard player.isMuted,!player.isExternalPlaybackActive,item.status != .failed else {throw Failure.playback}
            let now=item.currentTime().seconds
            if item.status == .readyToPlay && !started {started=true;player.play()}
            if previous != player.timeControlStatus {
                previous=player.timeControlStatus
                print(String(format:"wall=%.2f media=%.3f state=%ld",elapsed(),now,previous.rawValue))
            }
            if now>3 && !blocked {
                blocked=true
                DispatchQueue.main.asyncAfter(deadline:.now()+0.06) {Thread.sleep(forTimeInterval:0.55)}
            }
            if now>10 && player.timeControlStatus == .waitingToPlayAtSpecifiedRate && !stalled {
                stalled=true;stallTime=elapsed()
            }
            if stalled && !restored && elapsed()-stallTime>2.5 {
                try playlist.write(to:dest,atomically:true,encoding:.utf8);restored=true
            }
            if restored && now>12.2 && player.timeControlStatus == .playing {
                post+=1;worst=max(worst,abs(now-sample))
                let when=item.currentTime()
                var pts=CMTime.invalid
                if video.hasNewPixelBuffer(forItemTime:when),
                   video.copyPixelBuffer(forItemTime:when,itemTimeForDisplay:&pts) != nil,pts.isNumeric {
                    decoded+=1;maxDiff=max(maxDiff,abs(pts.seconds-when.seconds))
                }
                if now>17 {break}
            }
        }
        print(String(format:"stall=%d recovery=%d updates=%d post-samples=%d maximum subtitle clock age after recovery=%.3fs",stalled ? 1:0,restored ? 1:0,updates,post,worst))
        let audio=item.tracks.filter{$0.isEnabled && $0.assetTrack?.mediaType == .audio}
        print(String(format:"enabled audio tracks=%d decoded frames=%d maximum frame-to-player clock gap=%.3fs",audio.count,decoded,maxDiff))
        guard !audio.isEmpty,decoded>=50,maxDiff<0.15 else{throw Failure.playback}
        guard stalled else{throw Failure.noStall}
        guard restored,post>90 else{throw Failure.noRecovery}
        print("Automatic same-position realignments:",watch.realignments)
        guard worst<0.16,watch.realignments==1,player.requests.count==1,
              let request=player.requests.first,abs(request.0-request.1)<0.05,
              request.2==0,request.3==0,player.currentTime().seconds>request.1+4 else{throw Failure.clockError}
        print(String(format:"Actual AVPlayer seek from %.4fs to %.4fs, zero tolerance; playback advanced to %.3fs",
                     request.0,request.1,player.currentTime().seconds))
    }
}
