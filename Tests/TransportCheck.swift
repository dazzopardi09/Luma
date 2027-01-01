import Foundation

// Exercise the actual controller extension. Substitute only the platform player
// and side effects, keeping taps, gestures, menus, timers and decisions intact.
@MainActor final class FakePlayer {
    var playing=true
    func play(){playing=true}
    func pause(){playing=false}
}
@MainActor final class Screening {
    var info:SceneDetail
    var title:Title{info.title}
    func visibleEpisode(_ t:Title)->Title{t}
    var duration:Double{title.duration}
    let player=FakePlayer(),options=PlaybackOptions(.standard,"Luma42.fixture.")
    var controls=false,buttons=false,selected=0,busy=false,closed=false,ended=false,paused=false
    var destination:Double?,queuedJump:Double?,quick=[Bool]()
    var position=25.0,scrub:SeekGesture?,commitTask:Task<Void,Never>?,hide:Task<Void,Never>?
    var seek:Double? {scrub?.target}
    var panel:SheetMenu?,queue=[Title](),countdown:Int?
    var path="local", jumps=[String](),commits=[Double]()
    var openedQueue=false,tracks=[Int]()
    var tuning=PlaybackTuning(),tuningPanel:TuningPanel?,showingInfo=false
    func applyTuning(_ value:PlaybackTuning){tuning=value;reveal()}
    struct Server { let name="Example" }
    struct API { let server=Server() }
    let api=API()
    init(_ t:Title){info=SceneDetail(title:t)}
    var reports=[String]()
    func report(_ state:String){reports.append(state)}
    func resetCountdown(){countdown=nil}
    func jump(_ t:Title){jumps.append(t.id)}
    func reveal(){controls=true}
    func seekTo(_ goal:Double,quickSkip:Bool=false){quick.append(quickSkip);commits.append(goal);position=goal;if !paused {player.play()}}
    func track(_ kind:Int){tracks.append(kind)}
    func cancelResumeCheck(){}
    func resumePlayback(){player.play();report("playing")}
    func toggle(){paused.toggle();if paused {player.pause()}else{resumePlayback()};reveal()}
    var reloads=[Double]()
    func open(_ sec:Double){reloads.append(sec)}
    func queueMenu(){openedQueue=true}
    func close(){closed=true}
}
@main struct TransportCheck {
    @MainActor static func main()async{
        func episode(_ n:Int,_ parent:Int=23)->Title{
            Title(["type":"episode","ratingKey":n,"parentRatingKey":parent,"title":"Fixture","duration":600000,
                   "thumb":"/library/a","grandparentThumb":"/library/b",
                   "Marker":[["type":"intro","startTimeOffset":3000,"endTimeOffset":9000],
                             ["type":"credits","startTimeOffset":570000,"endTimeOffset":600000],
                             ["type":"intro","startTimeOffset":-100,"endTimeOffset":30],
                             ["type":"bad","startTimeOffset":12,"endTimeOffset":133]]])!
        }
        let t=episode(1)
        let normal=CaptionPlacement.bottom(controls:false,scrubbing:false,preview:false,issue:false)
        let raised=CaptionPlacement.bottom(controls:true,scrubbing:false,preview:false,issue:false)
        let seek=CaptionPlacement.bottom(controls:true,scrubbing:true,preview:false,issue:false)
        let preview=CaptionPlacement.bottom(controls:true,scrubbing:true,preview:true,issue:false)
        let error=CaptionPlacement.bottom(controls:true,scrubbing:true,preview:true,issue:true)
        precondition(normal==1000 && normal>raised && raised>seek && seek>preview && preview>error)
        precondition(CaptionPlacement.lift(top:800,bottom:1024,limit:raised)==1024-raised)
        precondition(CaptionPlacement.lift(top:100,bottom:250,limit:preview)==0)
        precondition(CaptionPlacement.lift(top:90,bottom:900,limit:preview)==40)
        precondition(CaptionPlacement.lift(top:0,bottom:.nan,limit:raised)==0)
        print("PASS caption placement, original position, scrubs, overlays and bitmap bounds")
        func fixture(_ key:Int,_ kind:String, _ title:String="The Sea",_ guid:String="fixture")->Title {
            Title(["type":kind,"ratingKey":key,"title":title,"parentRatingKey":kind=="season" ? 31:42,
                   "grandparentRatingKey":31,"guid":guid])!
        }
        let a=fixture(50,"episode"),b=fixture(51,"episode","The Boat")
        let film=fixture(52,"movie","The Sea"),show=fixture(31,"show","The Sea Shore")
        let season=fixture(42,"season")
        let ranked=Discovery.rank([show,b,film,a,b,season],term:"The Sea")
        precondition(ranked.map{$0.id}==["52","50","31","51"])
        let located=try! Discovery.locate(a,show:show,seasons:[fixture(32,"season"),season],episodes:[b,a])
        precondition(located.focusedEpisode?.id=="50" && located.season==1 && located.line==2)
        precondition((try? Discovery.locate(a,show:fixture(19,"show"),seasons:[season],episodes:[a]))==nil)
        precondition((try? Discovery.locate(a,show:show,seasons:[season],episodes:[b]))==nil)
        var list=PersonalList(nil);list.toggle(a);list.toggle(film);list.toggle(show);list.toggle(season)
        list=PersonalList(list.data)
        precondition(list.resolve([a,film,show,b]).map{$0.id}==["31","52","50"])
        precondition(list.resolve([fixture(52,"movie","The Sea","another"),fixture(50,"movie"),b]).isEmpty)
        list.toggle(film);precondition(!list.contains(film) && list.contains(a))
        precondition(PersonalList(Data([1,2])).refs.isEmpty)
        print("PASS episode search order, season focus, exact identity, My List persistence, duplicate titles and stale IDs")
        var browse=Browse(key:"mine",heading:"My List")
        browse.grid([a,b,film]);_=browse.move(.right);browse.grid([a,film])
        precondition(browse.selected?.id==film.id)
        browse.grid([]);precondition(browse.selected==nil)
        var home=Browse(key:"home",heading:"Home")
        home.set([Rail("Continue Watching",[film]),Rail("New",[a,b])])
        _=home.move(.down);_=home.move(.right)
        home.set([Rail("Continue Watching",[film]),Rail("My List",[b]),Rail("New",[a,b])])
        precondition(home.row==2 && home.column==1 && home.selected?.id==b.id)
        print("PASS adjacent selection after removal, empty grid, repeated titles across Home and My List")
        var editor=TuningPanel(draft:PlaybackTuning())
        for _ in 1...30 {editor.move(.left,held:1)}
        precondition(editor.draft.audio == -1000 && editor.draft.cueTime(10)==9)
        editor.move(.down,held:0)
        for _ in 1...24 {editor.move(.right,held:12)}
        precondition(editor.draft.caption==10000 && editor.draft.cueTime(20)==9)
        editor.move(.down,held:0);editor.move(.right,held:0)
        editor.move(.down,held:0);editor.move(.right,held:0)
        precondition(editor.draft.size==2 && editor.draft.tone==1)
        let player=Screening(a);player.paused=true;player.player.pause()
        player.move(.down);for _ in 0..<4 {player.move(.right)}
        precondition(player.actions==["Play","Seek","Audio","Subtitles","More"])
        player.select()
        precondition(player.panel?.items.map(\.name)==["Sync","Info","Resync playback","Close playback"])
        player.select();player.move(.right);player.move(.down);player.move(.left)
        precondition(player.tuningPanel?.draft.audio==50 && player.tuningPanel?.draft.caption == -100)
        player.back();precondition(player.tuning.audio==0 && player.tuning.caption==0 && player.selected==4)
        player.select();player.select();player.move(.left);player.select()
        precondition(player.tuning.audio == -50 && !player.player.playing)
        player.select();player.select();for _ in 0..<4 {player.move(.down)};player.select()
        precondition(player.tuningPanel?.draft.audio==0 && player.tuning.audio == -50)
        player.move(.down);player.select();precondition(player.tuning.audio==0)
        player.select();player.move(.down);player.select();player.move(.left)
        precondition(player.showingInfo && player.selected==4)
        player.back();precondition(!player.showingInfo && player.selected==4 && player.buttons)
        player.select();player.back()
        precondition(player.buttons && player.selected==4 && player.panel==nil && !player.closed)
        player.move(.left);player.select();player.move(.left);player.select()
        precondition(player.tracks==[3,2])
        for paused in [true,false] {
            let r=Screening(t)
            r.paused=paused;r.position=19.625;r.tuning.caption=250
            if paused {r.player.pause()}
            let before=r.tuning
            r.move(.down);for _ in 0..<4 {r.move(.right)}
            r.select();r.move(.down);r.move(.down);r.select()
            precondition(r.reloads==[19.625] && r.tuning==before && r.paused==paused && !r.closed && r.panel==nil)
            precondition(r.commits.isEmpty && r.reports.isEmpty)
        }
        print("PASS Resync playback keeps time, pause state and offsets without a seek or progress write")
        let richer=Screening(t)
        richer.queue=[t,episode(2)]
        richer.info.title.chapters=[Chapter(title:"One",seconds:0,thumb:""),Chapter(title:"Two",seconds:20,thumb:"")]
        richer.move(.down)
        for _ in 0..<4 {richer.move(.right)}
        richer.select()
        precondition(richer.panel?.items.map(\.name)==["Sync","Info","Chapters","Play queue","Resync playback","Close playback"])
        richer.move(.down);richer.move(.down);richer.select()
        precondition(richer.panel?.title=="Chapters" && richer.panel?.cursor==1)
        richer.move(.up);richer.select()
        precondition(richer.commits==[0])
        richer.select();for _ in 0..<3 {richer.move(.down)};richer.select()
        precondition(richer.openedQueue && !richer.closed)
        richer.move(.right);richer.select()
        precondition(richer.jumps==["2"] && !richer.closed)
        richer.queue=[];richer.select()
        precondition(!richer.closed && richer.jumps==["2"])
        richer.move(.left);richer.select();for _ in 0..<8 {richer.move(.down)};richer.select()
        precondition(richer.closed)
        print("PASS compact playback controls, tracks, chapter focus, queue, Next and explicit close")
        print("PASS subtitle clock, timing limits, style, draft isolation, apply/reset/cancel, Info and paused state")
        precondition(t.still=="/library/a" && t.poster=="/library/b" && t.markers.count==2)
        func edition(_ indexed:Bool)->Edition {
            Edition(["id":21,"Part":[["id":123,"key":"/library/parts/123/file",
                                       "indexes":indexed ? "sd":""]]])!
        }
        func chapter(_ key:String)->Chapter {Chapter(title:"Three",seconds:75,thumb:key)}
        let thumb="/library/media/21/chapterImages/3",bif="/library/parts/123/indexes/sd/93000"
        func images(_ indexed:Bool,_ key:String)->ScrubImages {
            ScrubImages(file:edition(indexed),seconds:93.456,at:chapter(key))
        }
        let withBoth=images(true,thumb)
        precondition(withBoth.chapter==thumb && withBoth.timed==bif)
        var calls=[String]()
        let frame=await withBoth.firstAvailable {path in calls.append(path);return 7}
        precondition(frame?.key==bif && frame?.image==7 && calls==[bif])
        calls=[]
        let fallback=await withBoth.firstAvailable {path -> Int? in calls.append(path);return path==thumb ? 3:nil}
        precondition(fallback?.key==thumb && fallback?.image==3 && calls==[bif,thumb])
        let absent=await withBoth.firstAvailable {_ -> Int? in nil}
        precondition(absent==nil)
        precondition(images(false,thumb).timed==nil && images(false,thumb).chapter==thumb)
        precondition(ScrubImages(file:edition(true),seconds:74.9,at:chapter(thumb)).chapter==nil)
        precondition(ScrubImages(file:edition(true),seconds:.nan,at:nil).timed==nil)
        for bad in ["/library/media/22/chapterImages/3",thumb+"/../4",thumb+"?test",thumb+"#","https://example.invalid/",""] {
            precondition(images(false,bad).chapter==nil)
        }
        print("PASS part-specific timed preview, chapter fallback, no image, invalid and wrong-edition thumbnails")
        var sample=SeekGesture(position:600,manual:true)
        func pan(_ dx:Double,_ velocity:Double) {
            if let v=ScrubSample.velocity(points:dx,velocity:velocity,width:1920) {
                sample.slide(points:dx,velocity:v,width:1920,duration:7100)
            }
        }
        pan(-1390,-30002);precondition(sample.target==600)
        pan(38,-22025);precondition(sample.target>600 && sample.target<602)
        pan(38,1885);let right=sample.target;precondition(right>602)
        pan(-38,-1885);let left=sample.target;precondition(left<right)
        pan(1420,13558);pan(0,13558);pan(.nan,1);precondition(sample.target==left)
        print("PASS clickpad edge jumps ignored, stale velocity rejected, deliberate reversal preserved")
        let pending=Screening(t)
        pending.busy=true;pending.destination=201;pending.player.pause()
        pending.playPause();precondition(pending.paused && !pending.player.playing)
        pending.playPause();precondition(!pending.paused && !pending.player.playing)
        pending.playPause();precondition(pending.paused && pending.commits.isEmpty)
        print("PASS last Play/Pause intent wins while a seek is in flight")
        let clicks=Screening(t)
        clicks.busy=true;clicks.move(.right);precondition(clicks.queuedJump==nil)
        clicks.destination=120
        clicks.move(.right);clicks.move(.right);clicks.move(.left)
        clicks.move(.down);clicks.move(.right,held:1)
        precondition(clicks.queuedJump==170 && clicks.commits.isEmpty && clicks.position==25)
        clicks.back();precondition(clicks.queuedJump==nil && !clicks.closed)
        clicks.move(.right);for _ in 1...3 {clicks.move(.left)}
        precondition(clicks.queuedJump==nil)
        clicks.destination=4;clicks.move(.left);precondition(clicks.queuedJump==0)
        clicks.back();clicks.destination=598;clicks.move(.right);precondition(clicks.queuedJump==599)
        print("PASS taps during loading accumulate without starting parallel seeks, respect bounds and cancel with Back")
        let buffer=ResumeCheck(anchor:120)
        precondition(buffer.canPlayNow(local:20,origin:100,loaded:[18..<20.75]))
        precondition(buffer.canPlayNow(local:20,origin:100,loaded:[18..<20.12,20.8..<24]))
        precondition(!buffer.canPlayNow(local:20,origin:100,loaded:[18..<20,20.8..<24]))
        precondition(!buffer.canPlayNow(local:20,origin:50,loaded:[18..<140]))
        precondition(!buffer.canPlayNow(local:20,origin:100,loaded:[]))
        precondition(!buffer.canPlayNow(local:.nan,origin:100,loaded:[18..<140]))
        precondition(!buffer.canPlayNow(local:20,origin:100,loaded:[18..<Double.infinity]))
        print("PASS buffered resume requires matching origin, playhead and playable media at the paused frame")
        var check=ResumeCheck(anchor:120)
        precondition(!check.advanced(to:120,after:4))
        precondition(!check.advanced(to:220,after:0.5))
        precondition(!check.advanced(to:.nan,after:1))
        precondition(check.advanced(to:120.4,after:0.5))
        var landing=ResumeCheck(anchor:120)
        precondition(!landing.advanced(to:120.55,after:0))
        precondition(!landing.advanced(to:120.55,after:3.8))
        precondition(landing.advanced(to:121,after:3.9))
        var noObserver=ResumeCheck(anchor:120)
        precondition(!noObserver.advanced(to:120.1,after:0.1))
        precondition(noObserver.advanced(to:120.2,after:0.2))
        var stuck=ResumeCheck(anchor:120)
        for n in 0...90 {
            precondition(!stuck.advanced(to:120,after:Double(n)/10))
            precondition(!stuck.advanced(to:180,after:Double(n)/10))
        }
        precondition(ResumeRecovery.normal.canReconnect && !ResumeRecovery.normal.needsFreshItem)
        precondition(!ResumeRecovery.reconnecting.canReconnect && !ResumeRecovery.reconnecting.needsFreshItem)
        precondition(!ResumeRecovery.needsRetry.canReconnect && ResumeRecovery.needsRetry.needsFreshItem)
        print("PASS resume samples, stationary clock, jumps and bounded reconnect policy")
        let route=Screening(t)
        for i in 1...20 {
            if i % 3 == 0 {route.playPause()} else {route.select()}
            precondition(route.controls && route.paused==(i%2==1) && route.player.playing != route.paused)
            precondition(route.position==25 && route.scrub==nil && route.commits.isEmpty && route.reloads.isEmpty)
        }
        route.select();route.back()
        precondition(!route.controls && route.paused)
        route.select();precondition(!route.paused && route.player.playing)
        route.move(.down);route.move(.up)
        precondition(!route.buttons && route.scrub==nil && route.player.playing)
        route.select();precondition(route.paused && !route.player.playing)
        route.move(.up);route.select()
        precondition(!route.paused && route.player.playing && route.scrub==nil && route.commits.isEmpty)
        route.move(.up);route.select()
        precondition(!route.paused && route.player.playing && route.scrub==nil && route.commits.isEmpty)
        route.playPause();route.move(.up);route.move(.right);route.playPause()
        precondition(route.commits==[30] && route.player.playing && !route.paused && route.scrub==nil)
        route.playPause();route.move(.up);route.move(.right);route.select()
        precondition(route.commits==[30,35] && !route.paused && route.player.playing)
        route.playPause();route.move(.right);route.playPause()
        try? await Task.sleep(nanoseconds:530_000_000)
        precondition(route.commits==[30,35,65] && !route.paused && route.player.playing)
        route.playPause();route.busy=true;route.playPause();precondition(!route.paused && !route.player.playing)
        route.select();precondition(!route.paused)
        route.destination=90;route.select();precondition(route.paused && !route.player.playing)
        route.select();precondition(!route.paused && !route.player.playing && route.commits.count==3)
        route.busy=false;route.paused=true;route.panel=SheetMenu(title:"Audio",items:[])
        route.playPause();precondition(!route.paused && route.player.playing && route.panel?.title=="Audio")
        route.close();route.playPause();route.select();precondition(!route.paused)
        print("PASS one-click pause and resume, hidden timeline, rapid taps, unchanged and moved previews, busy seeks and menus")
        let s=Screening(t)
        s.move(.up);precondition(s.scrub?.manual==true && !s.player.playing)
        s.slide(192,0,1920);precondition(s.seek==34)
        s.move(.right);precondition(s.seek==39)
        s.move(.left);precondition(s.seek==34)
        try? await Task.sleep(nanoseconds:540_000_000)
        precondition(s.commits.isEmpty && s.seek==34 && s.position==25)
        s.back();precondition(s.seek==nil && s.commits.isEmpty && s.position==25 && s.player.playing)
        precondition(s.reports==["paused","playing"])
        print("PASS Up opens preview, drag, fine nudge, confirmation required and Back cancels")
        s.move(.up);s.move(.right);s.select()
        precondition(s.commits==[30] && s.scrub==nil)
        s.move(.right);s.move(.right);s.move(.left)
        try? await Task.sleep(nanoseconds:570_000_000)
        precondition(s.commits==[30,80] && s.quick==[false,true])
        s.move(.left);s.back()
        try? await Task.sleep(nanoseconds:570_000_000)
        precondition(s.commits==[30,80])
        print("PASS automatic 30s forward and 10s back, coalescing and pending skip cancellation")
        s.paused=true;s.player.pause();s.move(.up)
        s.move(.left,held:19);precondition(s.seek==68)
        s.move(.left,held:38);precondition(s.seek==38)
        s.move(.left,held:39);s.move(.left,held:40);precondition(s.seek==0)
        s.slide(50000,1900,100);precondition(s.seek==599)
        s.slide(.nan,0,1);precondition(s.seek==599)
        s.back();precondition(!s.player.playing)
        s.move(.down);s.move(.right);s.select()
        precondition(s.scrub?.manual==true);s.move(.down)
        precondition(s.scrub==nil && s.buttons && !s.player.playing)
        s.move(.up);precondition(!s.buttons && s.scrub==nil && !s.player.playing)
        s.move(.up);precondition(s.scrub?.manual==true)
        print("PASS pause preservation, hold acceleration, bounds, clickpad and controls focus")
        s.back();s.back();s.position=4
        precondition(s.shortcut=="Skip intro")
        s.select();precondition(s.scrub==nil && !s.paused && s.player.playing)
        s.back();s.move(.up)
        precondition(s.commits.last==9 && s.shortcut==nil)
        s.position=577;s.queue=[t,episode(2,34)];precondition(s.shortcut==nil)
        s.queue=[t,episode(2)];precondition(s.shortcut=="Next episode")
        s.move(.up);precondition(s.jumps==["2"])
        s.ended=true;s.countdown=9;s.back();precondition(s.countdown==nil && !s.closed)
        s.move(.right);s.select();precondition(s.jumps==["2","2"])
        print("PASS validated skip markers, unmixed stills, next episode bounds and countdown cancellation")
        precondition(SeekGesture.landed(finished:true,elapsed:2.08,origin:28,target:30))
        precondition(!SeekGesture.landed(finished:false,elapsed:2,origin:28,target:30))
        precondition(!SeekGesture.landed(finished:true,elapsed:0,origin:28,target:30))
        precondition(!SeekGesture.landed(finished:true,elapsed:.nan,origin:28,target:30))
        precondition(!SeekGesture.landed(finished:true,elapsed:30,origin:28,target:30))
        precondition(SeekGesture.landed(finished:true,elapsed:0,origin:0,target:0))
        print("PASS resume verification rejects cancelled, non-finite or inaccurate player time")
        var old=t;old.offset=380
        let zero=PlaybackBookmark.value(confirmed:true,seconds:0)
        precondition(zero==0 && PlaybackBookmark.value(confirmed:false,seconds:0)==nil)
        precondition(PlaybackBookmark.value(confirmed:false,seconds:380)==nil)
        precondition(PlaybackBookmark.value(confirmed:true,seconds:.nan)==nil)
        precondition(PlaybackBookmark.applying(zero!,to:old,finished:false).offset==0)
        precondition(!PlaybackBookmark.applying(zero!,to:old,finished:false).watched)
        precondition(PlaybackBookmark.applying(100,to:old,finished:false).offset==100)
        precondition(PlaybackBookmark.applying(600,to:old,finished:true).watched)
        precondition(PlaybackBookmark.value(confirmed:false,seconds:600,finished:true)==0)
        print("PASS confirmed rewind to zero, unconfirmed new title and completion remain distinct")
        let ranges=[1.0..<15.0]
        precondition(SeekGesture.localTime(target:50,origin:40,loaded:ranges,seekable:ranges)==10)
        precondition(SeekGesture.localTime(target:50,origin:40,loaded:[],seekable:ranges)==nil)
        precondition(SeekGesture.localTime(target:60,origin:40,loaded:ranges,seekable:ranges)==nil)
        precondition(SeekGesture.localTime(target:4,origin:40,loaded:ranges,seekable:ranges)==nil)
        print("PASS buffered local seek and out-of-window restart decisions")
        let window=WindowSeek(target:55,origin:45,loaded:ranges,seekable:ranges)
        precondition(window?.local==10 && window?.buffered==true)
        let unbuffered=WindowSeek(target:55,origin:45,loaded:[],seekable:ranges)
        precondition(unbuffered?.local==10 && unbuffered?.buffered==false)
        for bad in [-1.0,44,46.25,59.5,62,.nan,.infinity] {
            precondition(WindowSeek(target:bad,origin:45,loaded:[],seekable:ranges)==nil)
        }
        precondition(WindowSeek(target:55,origin:.nan,loaded:ranges,seekable:ranges)==nil)
        precondition(WindowSeek(target:55,origin:45,loaded:ranges,seekable:[])==nil)
        precondition(WindowSeek(target:55,origin:45,loaded:[],seekable:[1..<9,11..<25])==nil)
        print("PASS current playlist seeks exclude holes, moving edges and invalid targets")
        precondition(Double(SeekGesture.tapWindow)/1e9 > SeekGesture.holdThreshold)
        let distances=(1...80).map{SeekGesture.stride(for:$0)}
        precondition(distances==distances.sorted() && distances.first==2 && distances.last==30)
        let hold=Screening(t)
        hold.move(.right,held:1);hold.move(.right,held:2)
        hold.finishHold(.left,false);precondition(hold.seek==29 && hold.commits.isEmpty)
        hold.finishHold(.right,false);precondition(hold.commits==[29] && hold.quick==[true])
        try? await Task.sleep(for:.milliseconds(360))
        precondition(hold.commits==[29] && hold.player.playing)
        hold.move(.left,held:1);hold.finishHold(.left,true)
        precondition(hold.seek==nil && hold.player.playing && hold.commits==[29])
        hold.move(.right,held:1);hold.move(.left,held:1)
        hold.finishHold(.right,false);precondition(hold.seek==29)
        hold.finishHold(.left,false);precondition(hold.commits==[29] && hold.player.playing)
        hold.move(.up);hold.move(.right,held:1);hold.finishHold(.right,false)
        precondition(hold.scrub?.manual==true && hold.seek==31 && hold.commits==[29])
        hold.back();precondition(hold.seek==nil && hold.player.playing && hold.position==29)
        hold.playPause();hold.move(.left,held:1)
        try? await Task.sleep(for:.milliseconds(390))
        precondition(hold.commits==[29,27] && hold.paused && !hold.player.playing)
        hold.finishHold(.left,false);precondition(hold.commits==[29,27])
        print("PASS progressive hold, immediate release, reversal, cancel, manual Back and no-release fallback")
    }
}
