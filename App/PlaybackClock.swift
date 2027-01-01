import Foundation
import AVFoundation

// A request to play does not guarantee that AVPlayer has advanced.
// Accept a little clock jitter, but never save a jump to the live HLS edge.
struct ResumeCheck {
    let anchor:Double
    private let started=ProcessInfo.processInfo.systemUptime
    var elapsed:Double {ProcessInfo.processInfo.systemUptime-started}

    // Take an independent reading while waiting for the player observer.
    // A requested rate, a loaded range or an advancing wall clock is not proof.
    @MainActor static func sample(_ player:AVPlayer,origin:Double,onlyPlaying:Bool=true)->Double? {
        guard let item=player.currentItem,item.status == .readyToPlay,
              (!onlyPlaying || player.timeControlStatus == .playing),origin.isFinite else{return nil}
        let local=item.currentTime().seconds
        guard local.isFinite,local>=0,(local+origin).isFinite else{return nil}
        return local+origin
    }
    private(set) var first:Double?
    func canPlayNow(local:Double,origin:Double,loaded:[Range<Double>])->Bool {
        guard local.isFinite,local>=0,origin.isFinite,anchor.isFinite,
              abs(local+origin-anchor)<0.6 else{return false}
        return loaded.contains{$0.contains(local) && $0.upperBound.isFinite && $0.upperBound>local}
    }
    // Take the fast path only at the current playhead. A normal toggle
    // never seeks or swaps items, even when the buffer is temporarily dry.
    @MainActor func playBuffered(_ player:AVPlayer,origin:Double)->Bool {
        guard let item=player.currentItem,item.status == .readyToPlay,!item.isPlaybackBufferEmpty else{return false}
        let ranges=item.loadedTimeRanges.compactMap { value -> Range<Double>? in
            let span=value.timeRangeValue
            let start=span.start.seconds,end=span.end.seconds
            guard start.isFinite,end.isFinite,start<end else{return nil}
            return start..<end
        }
        guard canPlayNow(local:item.currentTime().seconds,origin:origin,loaded:ranges) else{return false}
        player.playImmediately(atRate:1)
        return true
    }
    mutating func advanced(to time:Double,after elapsed:Double)->Bool {
        let delta=time-anchor
        guard delta.isFinite,delta >= -0.6,delta<=max(0,elapsed)+1 else{return false}
        // A seek can land a fraction ahead of the requested time. A single
        // callback at that frame is still a stationary player.
        guard let first else{first=time;return false}
        return time-max(anchor,first)>=0.04
    }
}
// One automatic reconnect per unconfirmed resume. Only an intentional
// new seek, a different stream or verified progress resets the budget.
enum ResumeRecovery {
    case normal, reconnecting, needsRetry
    var canReconnect:Bool {self == .normal}
    var needsFreshItem:Bool {self == .needsRetry}
}

// Wait for an actual mid-playback interruption, then realign once when
// the player has buffered the same spot. Wall time qualifies the interruption
// only. It is never added to a media timestamp or a stored timing preference.
struct StallRecovery {
    private var lastPlaying:Double?
    private var waiting:(start:Double,position:Double)?
    private var resumed:Double?
    private var blockedUntil=0.0
    private(set) var attempts=0
    mutating func cancel(){
        lastPlaying=nil;waiting=nil;resumed=nil
    }
    mutating func sample(at position:Double,uptime:Double,playing:Bool,eligible:Bool,
                         stalled:Bool,buffered:()->Bool)->Bool {
        guard eligible,position.isFinite,position>=0,uptime.isFinite,uptime>=blockedUntil else {
            cancel();return false
        }
        if stalled {
            if waiting==nil,lastPlaying != nil {waiting=(uptime,position)}
            return false
        }
        guard playing else{cancel();return false}
        lastPlaying=position
        guard let wait=waiting else{return false}
        let advance=position-wait.position
        guard advance >= -0.05,advance<3 else {cancel();return false}
        // A stall notification can arrive before the player's state changes.
        // Do not seek into a buffer which has not started moving again.
        guard advance>=0.015 else{return false}
        if resumed==nil {resumed=uptime}
        guard let resumed,resumed-wait.start>=1.0,uptime-resumed<2 else {cancel();return false}
        guard buffered() else{return false}
        cancel();blockedUntil=uptime+60;attempts+=1
        return true
    }
}

/// Read the current item's media time at delivery. A callback queued before a
/// stall or seek can carry an old timestamp, even on the main queue.
@MainActor final class PlaybackClock {
    static let bufferSeconds:TimeInterval=18
    private weak var player:AVPlayer?
    private var periodic:Any?
    private var state:NSKeyValueObservation?
    private var observers=[NSObjectProtocol]()
    private var ticket=UUID()
    private var recovery=StallRecovery()
    var realignments:Int {recovery.attempts}
    func cancelRecovery(){recovery.cancel()}

    func stop(){
        ticket=UUID();recovery=StallRecovery()
        state?.invalidate();state=nil
        if let periodic {player?.removeTimeObserver(periodic)}
        periodic=nil
        for observer in observers {NotificationCenter.default.removeObserver(observer)}
        observers.removeAll()
        player=nil
    }

    func start(_ player:AVPlayer,item:AVPlayerItem,origin:Double,
               mayRecover:@escaping @MainActor ()->Bool,
               deliver:@escaping @MainActor (Double)->Void){
        stop()
        self.player=player
        let id=ticket
        let refresh:@MainActor (Bool)->Void = { [weak self,weak player,weak item] didStall in
            guard let self,self.ticket==id,let player,let item,
                  player.currentItem===item,item.status == .readyToPlay else{return}
            let instant=item.currentTime(),status=player.timeControlStatus
            let now=instant.seconds
            guard now.isFinite,now>=0,origin.isFinite else{return}
            let eligible=status != .paused && mayRecover()
            let realign=self.recovery.sample(at:now,uptime:ProcessInfo.processInfo.systemUptime,
                playing:status == .playing,eligible:eligible,
                stalled:didStall || status == .waitingToPlayAtSpecifiedRate){
                func holds(_ value:NSValue)->Bool {
                    let range=value.timeRangeValue
                    return range.containsTime(instant) && CMTimeRangeGetEnd(range).seconds-now>1
                }
                return item.loadedTimeRanges.contains(where:holds) && item.seekableTimeRanges.contains(where:holds)
            }
            deliver(now+origin)
            if realign,self.ticket==id,player.currentItem===item,player.timeControlStatus == .playing,mayRecover() {
                // Flush and re-prime both decoders at one exact media time.
                // No delayed play command: pause and subsequent user seeks win.
                let sameFrame=item.currentTime()
                guard sameFrame.isNumeric,abs(sameFrame.seconds-now)<0.1 else{return}
                player.seek(to:sameFrame,toleranceBefore:.zero,toleranceAfter:.zero)
            }
        }
        // The periodic callback runs on the main queue. Keep status and jump
        // observers on the same actor, including the first frame after a wait.
        periodic=player.addPeriodicTimeObserver(forInterval:CMTime(value:40,timescale:600),queue:.main){_ in
            MainActor.assumeIsolated {refresh(false)}
        }
        state=player.observe(\.timeControlStatus,options:[.new]){_,_ in
            Task { @MainActor in refresh(false) }
        }
        for name in [AVPlayerItem.timeJumpedNotification,AVPlayerItem.playbackStalledNotification] {
            observers.append(NotificationCenter.default.addObserver(forName:name,object:item,queue:.main){_ in
                MainActor.assumeIsolated {refresh(name==AVPlayerItem.playbackStalledNotification)}
            })
        }
    }
}

/// Embedded cues can arrive out of order across decoder callbacks. Sidecar files
/// can contain thousands of entries. Select in source time for both paths.
struct CaptionTimeline<Cue> {
    private let start:KeyPath<Cue,Double>,end:KeyPath<Cue,Double>
    private var cues=[Cue]()
    init(_ start:KeyPath<Cue,Double>,_ end:KeyPath<Cue,Double>){self.start=start;self.end=end}
    private func upperBound(_ t:Double)->Int{
        var a=0,b=cues.count
        while a<b {
            let mid=a+(b-a)/2
            if cues[mid][keyPath:start]<=t { a=mid+1 } else { b=mid }
        }
        return a
    }
    mutating func load(_ sorted:[Cue]){
        cues=sorted.filter{$0[keyPath:start].isFinite && $0[keyPath:end].isFinite}
    }
    mutating func append(_ cue:Cue){
        let t=cue[keyPath:start]
        guard t.isFinite,cue[keyPath:end].isFinite else{return}
        cues.insert(cue,at:upperBound(t))
        if cues.count>220 {cues.removeFirst(50)}
    }
    mutating func clear(){cues.removeAll()}
    func current(_ t:Double)->Cue?{
        guard t>=0,t.isFinite else{return nil}
        let next=upperBound(t)
        guard next>0,cues[next-1][keyPath:end]>t else{return nil}
        return cues[next-1]
    }
}
