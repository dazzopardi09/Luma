import Foundation

// One indirect touch can wrap at the edge of the pad. On tvOS this
// appeared as a single 1,400 point jump among 38 point samples. Drop
// the discontinuity and any stale velocity, without losing reversals.
enum ScrubSample {
    static func velocity(points:Double,velocity:Double,width:Double)->Double? {
        guard points.isFinite, velocity.isFinite, width.isFinite, width>0,
              points != 0, abs(points)<=width/3 else{return nil}
        return points.sign==velocity.sign ? velocity:0
    }
}

// All timeline positions are in source seconds, including after a keyframe restart.
struct SeekGesture {
    let anchor:Double
    private(set) var target:Double
    let manual:Bool
    private(set) var repeats=0
    private(set) var heldRight:Bool?
    // Leave enough time for the press recogniser to distinguish a hold
    // from a tap. Some TV remotes send repeats without a release event.
    static let holdThreshold=0.26
    static let tapWindow:UInt64=320_000_000
    static let repeatWindow:UInt64=260_000_000
    static func stride(for count:Int)->Double {
        // Slow corrections at first, then a gradual ramp. At 8 Hz the old
        // final step moved eight minutes in a single second.
        let n=Double(min(max(count,1),33)-1)
        return min(30,2+(n*n/32).rounded(.down))
    }
    init(position:Double,manual:Bool=false) {
        anchor=position;target=position;self.manual=manual
    }
    mutating func step(right:Bool, duration:Double, forward:Int, backward:Int, held:Int) {
        let distance:Double
        if held>0 { distance=Self.stride(for:held) }
        else { distance = manual ? 5 : Double(right ? forward:backward) }
        heldRight=held>0 ? right:nil
        repeats=held
        target=Self.bound(target+(right ? distance : -distance),duration)
    }
    // A slow sweep gives fine control. A flick covers up to 1/6 of a
    // feature per screen width. Accumulate deltas, including reversals.
    mutating func slide(points:Double,velocity:Double,width:Double,duration:Double) {
        guard manual,points.isFinite,velocity.isFinite,width.isFinite,width>0,
              duration.isFinite,duration>1 else{return}
        let speed=min(1,max(0,(abs(velocity)/width-0.12)/1.3))
        let fine=min(90,duration/5)
        let coarse=max(fine,min(1200,duration/6))
        let seconds=points/width*(fine+(coarse-fine)*speed*speed)
        guard seconds.isFinite else{return}
        target=Self.bound(target+seconds,duration)
        repeats=0;heldRight=nil
    }
    static func bound(_ value:Double,_ duration:Double)->Double {
        guard duration.isFinite,duration>1,value.isFinite else{return 0}
        return min(duration-1,max(0,value))
    }
    // Only a completed seek at the requested source time can advance a bookmark.
    static func landed(finished:Bool,elapsed:Double,origin:Double,target:Double)->Bool {
        finished && elapsed.isFinite && elapsed>=0 && origin.isFinite && target.isFinite
            && target>=0 && abs((elapsed+origin)-target)<0.6
    }
    static func localTime(target:Double,origin:Double,loaded:[Range<Double>],seekable:[Range<Double>])->Double? {
        let t=target-origin
        guard t.isFinite,t>=0,loaded.contains(where:{$0.contains(t) && $0.upperBound-t>0.3}),
              seekable.contains(where:{$0.contains(t)}) else{return nil}
        return t
    }
}
// AVPlayer times are relative to the current on-device playlist. Plex
// bookmarks and scrub targets are relative to the full original file.
struct WindowSeek {
    let local:Double
    let buffered:Bool
    init?(target:Double,origin:Double,loaded:[Range<Double>],seekable:[Range<Double>]) {
        let t=target-origin
        guard target.isFinite,target>=0,origin.isFinite,t.isFinite,t>=0 else{return nil}
        if let ready=SeekGesture.localTime(target:target,origin:origin,loaded:loaded,seekable:seekable) {
            local=ready;buffered=true
        } else {
            // A complete segment can still be on this TV even if AVPlayer
            // has evicted it. Skip both edges of the rolling window.
            guard seekable.contains(where:{
                $0.lowerBound.isFinite && $0.upperBound.isFinite &&
                t-$0.lowerBound>=1 && $0.upperBound-t>=1
            }) else{return nil}
            local=t;buffered=false
        }
    }
}

// A request to play does not guarantee that AVPlayer has advanced.
// Accept a little clock jitter, but never save a jump to the live HLS edge.
struct ResumeCheck {
    let anchor:Double
    private(set) var first:Double?
    func canPlayNow(local:Double,origin:Double,loaded:[Range<Double>])->Bool {
        guard local.isFinite,local>=0,origin.isFinite,anchor.isFinite,
              abs(local+origin-anchor)<0.6 else{return false}
        return loaded.contains{$0.contains(local) && $0.upperBound.isFinite && $0.upperBound-local>=0.75}
    }
    mutating func advanced(to time:Double,after elapsed:Double)->Bool {
        let delta=time-anchor
        guard delta.isFinite,delta >= -0.6,delta<=max(0,elapsed)+1 else{return false}
        // A seek can land a fraction ahead of the requested time. A single
        // callback at that frame is still a stationary player.
        guard let first else{first=time;return false}
        return time-max(anchor,first)>=0.35
    }
}
struct PlaybackOptions {
    static let forwardChoices=[10,15,30,60],backChoices=[5,10,15,30]
    let forward:Int,back:Int,autoNext:Bool
    init(_ prefs:UserDefaults,_ scope:String) {
        let f=prefs.integer(forKey:scope+"forward"),b=prefs.integer(forKey:scope+"back")
        forward=Self.forwardChoices.contains(f) ? f:30
        back=Self.backChoices.contains(b) ? b:10
        autoNext=prefs.bool(forKey:scope+"autoNext")
    }
}
enum EpisodeOrder {
    static func next(after title:Title,in queue:[Title])->Title? {
        guard title.type=="episode",title.parent.numericKey,
              let index=queue.firstIndex(where:{$0.id==title.id}),index+1<queue.count else{return nil}
        let next=queue[index+1]
        return next.type=="episode" && (next.parent==title.parent || EpisodeRules.crosses(title,next)) && next.id != title.id ? next:nil
    }
}

// A confirmed zero is a real rewind. nil means no playback or seek was confirmed
// for this title, so leaving it must preserve its previous library bookmark.
enum PlaybackBookmark {
    static func value(confirmed:Bool,seconds:Double,finished:Bool=false)->Double? {
        if finished {return 0}
        guard confirmed,seconds.isFinite,seconds>=0 else{return nil}
        return seconds
    }
    static func applying(_ seconds:Double,to title:Title,finished:Bool)->Title {
        var updated=title
        if let value=value(confirmed:true,seconds:seconds,finished:finished) {
            updated.offset=value
            if finished {updated.watched=true}
        }
        return updated
    }
}

// Keep the preview tied to the selected part of this title. A chapter still
// describes the chapter start, never an arbitrary instant in that chapter.
struct ScrubImages:Equatable {
    let timed:String?
    let chapter:String?
    init(file:Edition,seconds:Double,at current:Chapter?) {
        if file.hasPreviews,seconds.isFinite,seconds>=0,seconds<1_000_000_000 {
            timed="/library/parts/\(file.part)/indexes/sd/\(Int(seconds)*1000)"
        } else {timed=nil}
        let prefix="/library/media/\(file.id)/chapterImages/"
        if let current,file.id.numericKey,current.seconds>=0,current.seconds<=seconds,
           current.thumb.hasPrefix(prefix),String(current.thumb.dropFirst(prefix.count)).numericKey {
            chapter=current.thumb
        } else {chapter=nil}
    }

    func firstAvailable<Image>(_ load:(String) async ->Image?) async ->(key:String,image:Image)? {
        for key in [timed,chapter].compactMap({$0}) {
            guard !Task.isCancelled else{return nil}
            if let image=await load(key),!Task.isCancelled {return (key,image)}
        }
        return nil
    }
}

struct PlaybackTuning:Equatable {
    var audio=0,caption=0,size=1,tone=0
    static let sizes=[39,47,56,66]
    static let tones=["White","Soft grey","Warm yellow"]
    init() {}
    init(_ prefs:UserDefaults,scope:String,part:String){
        let root=scope+"timing."+part+"."
        audio=max(-1000,min(1000,prefs.integer(forKey:root+"audio")))
        caption=max(-10000,min(10000,prefs.integer(forKey:root+"captions")))
        if let saved=prefs.object(forKey:scope+"textSize") as? Int, Self.sizes.indices.contains(saved) {size=saved}
        let c=prefs.integer(forKey:scope+"textColour")
        if Self.tones.indices.contains(c) {tone=c}
    }
    func save(_ prefs:UserDefaults,scope:String,part:String){
        let root=scope+"timing."+part+"."
        prefs.set(audio,forKey:root+"audio");prefs.set(caption,forKey:root+"captions")
        prefs.set(size,forKey:scope+"textSize");prefs.set(tone,forKey:scope+"textColour")
    }
    // Earlier audio is implemented by delaying the picture. Keep captions
    // aligned with the picture, then apply the user's separate caption offset.
    func cueTime(_ clock:Double)->Double {
        clock-Double(max(0,-audio)+caption)/1000
    }
    static func label(_ n:Int)->String {
        n==0 ? "In sync":String(abs(n))+" ms "+(n<0 ? "earlier":"later")
    }
}
struct TuningPanel {
    var draft:PlaybackTuning
    var cursor=0
    var rows:[(String,String)] {
        [("Audio",PlaybackTuning.label(draft.audio)),
         ("Subtitles",PlaybackTuning.label(draft.caption)),
         ("Text size",["Small","Standard","Large","Extra large"][draft.size]),
         ("Text colour",PlaybackTuning.tones[draft.tone]),
         ("Reset timing",""),("Apply","")]
    }
    mutating func move(_ d:Direction,held:Int) {
        switch d {
        case .up:cursor=max(0,cursor-1)
        case .down:cursor=min(rows.count-1,cursor+1)
        case .left,.right:
            let step=d == .left ? -1:1
            switch cursor {
            case 0:draft.audio=max(-1000,min(1000,draft.audio+step*50))
            case 1:draft.caption=max(-10000,min(10000,draft.caption+step*(held>5 ? 500:100)))
            case 2:draft.size=max(0,min(PlaybackTuning.sizes.count-1,draft.size+step))
            case 3:draft.tone=max(0,min(PlaybackTuning.tones.count-1,draft.tone+step))
            default:break
            }
        }
    }
}

// tvOS uses a 1920 x 1080-point canvas. Keep multi-part bitmap captions
// together and leave top-positioned signs at their authored coordinates.
enum CaptionPlacement {
    static func bottom(controls:Bool,scrubbing:Bool,preview:Bool,issue:Bool)->Double {
        guard controls else{return 1000}
        let limit=preview ? 478.0:scrubbing ? 665.0:740.0
        return limit-(issue ? 70:0)
    }
    static func lift(top:Double,bottom:Double,limit:Double)->Double {
        guard top.isFinite,bottom.isFinite,limit.isFinite,bottom>top else{return 0}
        return min(max(0,top-50),max(0,bottom-limit))
    }
}
