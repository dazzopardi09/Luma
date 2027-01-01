import SwiftUI
import AVKit

struct SubtitleCue {
    let id=UUID()
    let start:Double,end:Double,text:String,pictures:[Picture]
    struct Picture:Identifiable {
        let id=UUID(),image:UIImage,x:Double,y:Double,w:Double,h:Double
        init?(_ d:Object){
            let width=d.i("w"),height=d.i("h")
            guard width>0,height>0,d.i("cw")>0,d.i("ch")>0,let data=d["pixels"] as? Data,
                  let provider=CGDataProvider(data:data as CFData),
                  let bitmap=CGImage(width:width,height:height,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:width*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.premultipliedLast.rawValue),provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent) else{return nil}
            image=UIImage(cgImage:bitmap);x=Double(d.i("x"))/Double(d.i("cw"));y=Double(d.i("y"))/Double(d.i("ch"))
            w=Double(width)/Double(d.i("cw"));h=Double(height)/Double(d.i("ch"))
        }
    }
    static func clean(_ text:String)->String{
        text.replacingOccurrences(of:"\\N",with:"\n").replacingOccurrences(of:"\\n",with:"\n")
            .replacingOccurrences(of:"\\{\\\\[^}]+\\}|</?[biuf][^>]*>",with:"",options:.regularExpression)
            .trimmingCharacters(in:.whitespacesAndNewlines)
    }
    static func read(_ data:Data)->[SubtitleCue] {
        guard data.count<=8_000_000,let source=String(data:data,encoding:.utf8) else{return []}
        func seconds(_ time:String)->Double?{
            let t=time.replacingOccurrences(of:",",with:".").split(separator:":").compactMap{Double($0)}
            guard (2...3).contains(t.count) else{return nil}
            return t.reduce(0){60*$0+$1}
        }
        var cues=[SubtitleCue]()
        for block in source.replacingOccurrences(of:"\r",with:"").components(separatedBy:"\n\n"){
            let parts=block.components(separatedBy:"\n")
            guard let idx=parts.firstIndex(where:{$0.contains(" --> ")}),idx+1<parts.count else{continue}
            let bounds=parts[idx].components(separatedBy:" --> ")
            guard bounds.count==2,let a=seconds(bounds[0]), let b=seconds(String(bounds[1].prefix{$0 != " "})),b>a else{continue}
            cues.append(SubtitleCue(start:a,end:b,text:clean(parts[(idx+1)...].joined(separator:"\n")),pictures:[]))
        }
        return cues.sorted{$0.start<$1.start}
    }
}
@MainActor final class Screening:ObservableObject,Identifiable {
    let id=UUID(),api:PlexAPI,player=AVPlayer()
    @Published var info:SceneDetail
    @Published var position:Double
    @Published var busy=true
    @Published var destination:Double?
    @Published var queuedJump:Double?
    @Published var paused=false
    @Published var controls=false
    @Published var selected=0
    @Published var panel:SheetMenu?
    @Published var tuning=PlaybackTuning()
    @Published var tuningPanel:TuningPanel?
    @Published var showingInfo=false
    var tuningScope:String {"plex."+api.server.scope+"."}
    private func loadTuning(){
        tuning=PlaybackTuning(.standard,scope:tuningScope,part:info.file?.part ?? "")
    }
    func applyTuning(_ value:PlaybackTuning) {
        guard let file=info.file else{return}
        let reopen=tuning.audio != value.audio
        tuning=value
        if !muteTest {value.save(.standard,scope:tuningScope,part:file.part)}
        if reopen {open(position)}
        else {updateSubtitle(position);reveal()}
    }
    private func updateSubtitle(_ time:Double) {
        let cue=cues.current(tuning.cueTime(time))
        if subtitle?.id != cue?.id {subtitle=cue}
    }
    @Published var subtitle:SubtitleCue?
    @Published var scrub:SeekGesture?
    var seek:Double? {scrub?.target}
    @Published var buttons=false
    @Published var countdown:Int?
    var commitTask:Task<Void,Never>?
    private var seekTimeout:Task<Void,Never>?,countdownTask:Task<Void,Never>?
    private var bufferedSeek:UUID?
    private var openingItem=false
    let options:PlaybackOptions
    @Published var path=""
    @Published var issue:String?
    @Published var ended=false
    var onClose:((Double,Bool,String?)->Void)?
    @Published var queue=[Title]()
    var restore:((Title)throws->SceneDetail)?
    var commit:((SceneDetail,Double,Bool)->Void)?
    private var queueTask:Task<Void,Never>?
    var onSeason:((Title,[Title])->Void)?
    var hidePreviews:Bool {
        title.type=="episode" && !title.watched && UserDefaults.standard.bool(forKey:tuningScope+"spoilers")
    }
    func visibleEpisode(_ t:Title)->Title{LibraryShelves.clean(t,UserDefaults.standard.bool(forKey:tuningScope+"spoilers"))}
    private func loadQueue(){
        let seed=title,prior=queue
        guard seed.type=="episode",seed.parent.numericKey else{return}
        let more = !UserDefaults.standard.bool(forKey:tuningScope+"stayInSeason")
        queueTask=Task{[weak self,api] in
            var row=prior.filter{$0.parent==seed.parent && $0.type=="episode" && $0.seriesID==seed.seriesID}
            if row.isEmpty {row=((try? await api.children(seed.parent)) ?? []).filter{$0.type=="episode" && $0.parent==seed.parent && $0.seriesID==seed.seriesID}}
            guard !Task.isCancelled,let self,!self.closed,self.title.id==seed.id else{return}
            self.queue=row
            guard more,seed.seriesID.numericKey,let seasons=try? await api.children(seed.seriesID),
                let season=EpisodeRules.nextSeason(after:seed,in:seasons),
                let next=try? await api.children(season.id),!Task.isCancelled,!self.closed,self.title.id==seed.id else{return}
            self.queue=row+next.filter{$0.parent==season.id && EpisodeRules.crosses(seed,$0)}.sorted{$0.number<$1.number}
        }
    }
    private var sessionID=UUID()
    private var stream:Stream?
    private var generation=UUID()
    private var setup:Task<Void,Never>?,updates:Task<Void,Never>?
    var hide:Task<Void,Never>?
    private let clock=PlaybackClock()
    private var observer:NSObjectProtocol?
    private var status:NSKeyValueObservation?
    private var cues=CaptionTimeline(\SubtitleCue.start,\SubtitleCue.end)
    private var announced=false
    private(set) var closed=false
    private var last=0.0
    private var played=0.0
    private var floor=0.0
    private var lastTick=Date()
    @Published private(set) var recovery=ResumeRecovery.normal
    private var resumeCheck:ResumeCheck?
    @Published private(set) var waitingForData=false
    private var resumeTask:Task<Void,Never>?,reconnectTimeout:Task<Void,Never>?
    private var muteTest=false
    private var spatialTrack:String?
    var title:Title {info.title}
    var duration:Double{max(1,title.duration)}
    init(api:PlexAPI,detail:SceneDetail,at:Double){
        self.api=api;info=detail;position=at
        options=PlaybackOptions(.standard,"plex."+api.server.scope+".")
        player.automaticallyWaitsToMinimizeStalling=true
        #if LUMA_REVIEW
        muteTest=ProcessInfo.processInfo.environment["LUMA_MUTED"]=="1"
        #endif
        player.isMuted=muteTest;loadTuning()
    }
    #if LUMA_REVIEW
    func snapshot(stopped:Bool=false){
        guard muteTest && !closed else {return}
        let item=player.currentItem
        let count=item?.tracks.filter{$0.isEnabled && $0.assetTrack?.mediaType == .audio}.count ?? -1
        let session=AVAudioSession.sharedInstance()
        let age=item?.currentTime().seconds ?? -1
        let available=(try? FileManager.default.contentsOfDirectory(atPath:stream?.folder.path ?? "").count) ?? -1
        Review.note(["stage":stopped ? "timeout":"progress","position":position,"elapsed":played,
                     "audio":count,"busy":busy,"paused":paused,"muted":player.isMuted,
                     "clock":age.isFinite ? age : -1,"item":item?.status.rawValue ?? -1,
                     "status":player.timeControlStatus.rawValue,"waiting":player.reasonForWaitingToPlay?.rawValue ?? "",
                     "files":available,"path":stream?.source.audioPath ?? "", "channels":stream?.source.channels ?? 0,
                     "port":session.currentRoute.outputs.first?.portType.rawValue ?? ""])
    }
    func armSpatialProbe(_ track:Track)->Bool {
        guard muteTest, player.isMuted, info.audio?.id==track.id, track.codec=="truehd",
              AVAudioSession.sharedInstance().currentRoute.outputs.contains(where:{$0.portType == .HDMI}) else {return false}
        player.allowsExternalPlayback=false
        spatialTrack=track.id
        return true
    }
    #endif
    func begin(){
        guard !closed && stream==nil else{return}
        loadQueue()
        open(position)
    }
    func jump(_ target:Title){
        guard !closed,target.id != title.id,let restore else{return}
        resetCountdown()
        queueTask?.cancel()
        queueTask=Task{[weak self,api] in
            do{
                let item=try await api.detail(target.id)
                try Task.checkCancellation()
                guard let self,!self.closed,item.type=="episode",item.id==target.id,item.guid==target.guid,
                      item.seriesID==self.title.seriesID,self.queue.contains(where:{$0.id==item.id && $0.guid==item.guid}),
                      item.parent==self.title.parent || EpisodeRules.crosses(self.title,item) else{throw PlexProblem.missing}
                let switched=item.parent != self.title.parent
                let next=try restore(item)
                self.report("stopped")
                self.save()
                self.spatialTrack=nil;self.info=next;self.sessionID=UUID();self.announced=false;self.destination=nil;self.queuedJump=nil
                self.played=0;self.last=0;self.selected=0;self.paused=false
                if switched {
                    self.queue=self.queue.filter{$0.parent==item.parent}
                    self.onSeason?(item,self.queue)
                    self.loadQueue()
                }
                self.loadTuning();self.open(item.offset)
            }catch{
                guard !Task.isCancelled,let self,!self.closed else{return}
                self.panel=SheetMenu(title:"Episode unavailable",items:[Choice("Back to playback"){}])
            }
        }
    }
    func queueMenu(){
        let all=queue.isEmpty ? [title]:queue
        let index=all.firstIndex{$0.id==title.id} ?? 0
        let entries=all.map{ t in Choice(t.badge+"   "+visibleEpisode(t).name,t.id==title.id ? "play.fill":"film"){[weak self] in self?.jump(t)}}
        panel=SheetMenu(title:"Play queue",items:entries,cursor:index)
    }
    func save(){
        guard !muteTest,let time=PlaybackBookmark.value(confirmed:announced,seconds:position,finished:ended) else{return}
        commit?(info,time,ended)
    }
    func cancelResumeCheck(){
        clock.cancelRecovery()
        resumeTask?.cancel();resumeTask=nil;resumeCheck=nil
        if waitingForData {waitingForData=false}
    }
    private func ranges(_ times:[NSValue])->[Range<Double>] {
        times.compactMap{v in
            let a=v.timeRangeValue.start.seconds,b=v.timeRangeValue.end.seconds
            guard a.isFinite,b.isFinite,a<b else{return nil}
            return a..<b
        }
    }
    private func resumeBuffered(_ check:ResumeCheck)->Bool {
        guard let origin=stream?.source.origin,UIApplication.shared.applicationState == .active else{return false}
        return check.playBuffered(player,origin:origin)
    }
    private func reconnect(){
        // Save the confirmed media time, never an unverified HLS live edge.
        destination=position
        open(position,reconnecting:true)
    }
    private func offerRetry(){
        // Retire the failed item before showing Retry. A late error or
        // end notification from it must not dismiss the controls.
        let menu=panel,edit=tuningPanel,infoVisible=showingInfo
        stopStream();destination=nil;queuedJump=nil;busy=false
        panel=menu;tuningPanel=edit;showingInfo=infoVisible
        recovery = .needsRetry
        paused=true;report("paused")
        buttons=false;selected=0
        issue=Self.retryMessage;reveal()
    }
    func resumePlayback(){
        guard !closed,!busy,!ended,!paused,scrub==nil else{return}
        if recovery.needsFreshItem {reconnect();return}
        cancelResumeCheck()
        let check=ResumeCheck(anchor:position),token=generation
        resumeCheck=check;lastTick=Date()
        let immediate=resumeBuffered(check)
        if !immediate {player.play()}
        waitingForData=player.timeControlStatus != .playing
        guard resumeCheck != nil else{return}
        resumeTask=Task { [weak self] in
            var restarted=immediate
            var activeTime=0.0
            var previous=check.elapsed
            while !Task.isCancelled {
                do {try await Task.sleep(for:.milliseconds(100))}catch{return}
                guard let self,!Task.isCancelled,self.generation==token,
                      !self.closed,!self.paused,!self.ended,!self.busy,self.scrub==nil else{return}
                let elapsed=check.elapsed
                defer {previous=elapsed}
                guard UIApplication.shared.applicationState == .active else{continue}
                // Don't count time spent suspended or waiting on a busy main actor.
                activeTime+=min(0.25,max(0,elapsed-previous))
                if let origin=self.stream?.source.origin,
                   let sample=ResumeCheck.sample(self.player,origin:origin,onlyPlaying:self.resumeCheck != nil) {
                    self.tick(sample,polled:true)
                }else if self.resumeCheck != nil,!restarted {
                    restarted=self.resumeBuffered(check)
                }
                // If the observer is still silent, keep sampling for the
                // timeline and captions, without running the timeout again.
                guard self.resumeCheck != nil else{continue}
                // Normal resumes always keep their item. Only replace a stream
                // after eight active seconds without confirmed progress.
                if activeTime>=8 {
                    if self.recovery.canReconnect,self.panel==nil,self.tuningPanel==nil,!self.showingInfo {
                        self.reconnect()
                    }else{self.offerRetry()}
                    return
                }
            }
        }
    }
    func stopStream(){
        reconnectTimeout?.cancel();reconnectTimeout=nil
        cancelResumeCheck()
        resetCountdown();commitTask?.cancel();commitTask=nil;scrub=nil;tuningPanel=nil;showingInfo=false;panel=nil
        openingItem=false;bufferedSeek=nil;seekTimeout?.cancel();seekTimeout=nil;buttons=false
        generation=UUID()
        setup?.cancel();setup=nil;hide?.cancel()
        status?.invalidate();status=nil
        clock.stop()
        if let observer {NotificationCenter.default.removeObserver(observer);self.observer=nil}
        player.pause();player.replaceCurrentItem(with:nil)
        stream?.stop();stream=nil;subtitle=nil;cues.clear()
    }
    private static let retryMessage="Couldn’t resume playback. Press OK to reconnect."
    private func beginOpening(reconnecting:Bool){
        stopStream();busy=true;issue=nil;panel=nil;selected=0;ended=false;controls=false
        recovery=reconnecting ? .reconnecting:.normal
        guard reconnecting else{return}
        // Bound the whole replacement, including a playlist or player item
        // that never becomes ready and therefore never starts a seek timer.
        let token=generation
        reconnectTimeout=Task{[weak self] in
            do {try await Task.sleep(for:.seconds(20))}catch{return}
            guard let self,!Task.isCancelled,!self.closed,self.generation==token,
                  self.busy,self.recovery == .reconnecting else{return}
            self.offerRetry()
        }
    }
    func open(_ at:Double,reconnecting:Bool=false) {
        guard let file=info.file,!closed else{return}
        beginOpening(reconnecting:reconnecting)
        let token=generation
        // position remains the last confirmed playhead until the new stream lands.
        let start=SeekGesture.bound(at,duration),src=MediaSource()
        if let id=spatialTrack, let audio=info.audio, id==audio.id, audio.codec=="truehd" {
            src.renderTrueHD=true
        }
        src.offsetMS=Int32(tuning.audio)
        let endpoint=api.server
        if endpoint.tlsName != nil {src.plexCredential={space in endpoint.validatedCredential(space)}}
        src.plexToken=api.server.token;src.plexClient=api.server.client
        if let idx=info.audio?.index {src.requestedAudio=Int32(clamping:idx)}
        let policy=LanguagePolicy(prefs:.standard,scope:tuningScope)
        let automatic=info.automaticSubtitles
        let candidate=automatic ? policy.candidate(file):info.subtitle
        if automatic && candidate != nil {src.includeSubtitle=policy.decision(file:file)}
        if let t=candidate,let idx=t.index,t.key.isEmpty {src.requestedSubtitle=Int32(clamping:idx)}
        src.caption={ [weak self] begin,end,text,parts in
            let cue=SubtitleCue(start:begin,end:end,text:SubtitleCue.clean(text),pictures:parts.compactMap(SubtitleCue.Picture.init))
            Task{@MainActor in
                guard let self,self.generation==token else{return}
                self.cues.append(cue)
            }
        }
        let job:Stream
        do {
            src.fileURL=try api.server.url(file.path)
            job=try Stream(source:src,key:"",path:"")
        } catch {fail(token,"Couldn’t prepare that local file.");return}
        stream=job;job.server.start()
        Task.detached(priority:.userInitiated){ [weak self] in
            let problem=src.play("",folder:job.folder.path,hdrOnly:false,start:start)
            if !problem.isEmpty {await self?.fail(token,problem)}
        }
        setup=Task { [weak self] in
            guard let self else{return}
            if automatic {
                if candidate != nil {
                    for _ in 0..<550 {
                        guard generation==token,!Task.isCancelled else{return}
                        if src.subtitleDecision != 0 {break}
                        try? await Task.sleep(for:.milliseconds(80))
                    }
                    guard generation==token,!Task.isCancelled else{return}
                    guard src.subtitleDecision != 0 else{fail(token,"Couldn’t identify the audio track.");return}
                }
                info.subtitle=src.subtitleDecision==1 ? candidate:nil
            }
            if let t=info.subtitle,!t.key.isEmpty,t.key.hasPrefix("/library/streams/"){
                do{
                    let bytes=try await api.data(t.key,headers:["Accept":"text/plain"])
                    let loaded=await Task.detached{SubtitleCue.read(bytes)}.value
                    guard generation==token else{return}
                    if loaded.isEmpty {throw PlexProblem.invalid}
                    cues.load(loaded)
                }catch{fail(token,"Couldn’t load this subtitle file. Choose another track or turn subtitles off.");return}
            }
            for _ in 0..<300 {
                guard generation==token,!Task.isCancelled else{return}
                let ready=await Task.detached{
                    Rendition.prepare(folder:job.folder,split:false,picture:src.picture,language:src.audioLanguage,width:src.videoWidth,height:src.videoHeight,fps:src.frameRate)
                }.value
                guard generation==token else{return}
                if ready == .ready,let url=job.playbackURL {
                    attach(url,token:token,source:src,target:start)
                    return
                }
                try? await Task.sleep(nanoseconds:180_000_000)
            }
            fail(token,"The server took too long to start this file.")
        }
    }
    func fail(_ token:UUID,_ reason:String){
        guard token==generation,!closed else{return}
        guard recovery == .reconnecting else{close(reason);return}
        offerRetry()
    }
    private func positionNewItem(_ token:UUID,target:Double,origin:Double,attempt:Int=0){
        guard token==generation,!closed,openingItem else{return}
        let gap=max(0,target-origin)
        if gap<=0.25 && SeekGesture.landed(finished:true,elapsed:player.currentTime().seconds,origin:origin,target:target) {
            ready(token,at:target);return
        }
        let stamp=UUID()
        bufferedSeek=stamp
        seekTimeout=Task { [weak self] in
            do {try await Task.sleep(nanoseconds:8_000_000_000)}catch{return}
            guard let self,self.generation==token,self.bufferedSeek==stamp else{return}
            self.fail(token,"Seeking timed out. Reopen the title to resume.")
        }
        player.seek(to:CMTime(seconds:gap,preferredTimescale:600),toleranceBefore:.zero,toleranceAfter:.zero){[weak self] finished in
            Task{@MainActor in
                guard let self,self.generation==token,self.bufferedSeek==stamp,!self.closed else{return}
                self.seekTimeout?.cancel();self.bufferedSeek=nil
                if SeekGesture.landed(finished:finished,elapsed:self.player.currentTime().seconds,origin:origin,target:target) {
                    self.ready(token,at:target)
                } else if attempt==0 {
                    // Allow the new HLS window to fill. Never retry a superseded seek.
                    do{try await Task.sleep(nanoseconds:600_000_000)}catch{return}
                    guard self.bufferedSeek==nil else{return}
                    self.positionNewItem(token,target:target,origin:origin,attempt:1)
                } else {
                    self.fail(token,"Couldn’t reach that position. Reopen the title to resume.")
                }
            }
        }
    }
    // A rolling playlist can lose a segment between inspecting the
    // seekable range and AVPlayer fetching it. Reopen only an in-place
    // jump. The replacement has openingItem set and cannot loop here.
    private func retryWindowJump()->Bool {
        guard !closed,busy,!openingItem,bufferedSeek != nil,let target=destination else{return false}
        open(target)
        return true
    }
    func attach(_ url:URL,token:UUID,source:MediaSource,target:Double){
        openingItem=true
        let item=AVPlayerItem(url:url);item.preferredForwardBufferDuration=PlaybackClock.bufferSeconds
        path=source.audioPath
        let origin=source.origin,rendering=source.renderTrueHD
        status=item.observe(\.status,options:[.initial,.new]){[weak self] item,_ in
            Task{@MainActor in
                guard let self,self.generation==token else{return}
                if item.status == .failed {
                    if self.retryWindowJump(){return}
                    self.fail(token,rendering ? "This output declined 7.1.4 playback. Reopen for standard audio." : "The Apple TV player could not open this track. Try another audio track.")
                }
                if item.status == .readyToPlay,self.openingItem,self.bufferedSeek==nil {
                    self.positionNewItem(token,target:target,origin:origin)
                }
            }
        }
        observer=NotificationCenter.default.addObserver(forName:AVPlayerItem.didPlayToEndTimeNotification,object:item,queue:.main){[weak self] _ in
            Task{@MainActor in
                guard let self,self.generation==token else{return}
                if self.retryWindowJump(){return}
                if self.busy {self.fail(token,"The stream ended during a seek. Reopen the title to resume.");return}
                if self.position+8<self.title.duration {self.fail(token,"The file ended early. Reopen it to resume.");return}
                self.position=self.duration;self.report("stopped");self.announced=false
                self.stopStream();self.ended=true
                self.info.title.watched=true;self.info.title.offset=0
                self.save()
                self.busy=false;self.controls=true;self.selected=0;self.startCountdown()
            }
        }
        clock.start(player,item:item,origin:origin,mayRecover:{[weak self] in
            guard let self,self.generation==token,self.announced,!self.busy,!self.paused,!self.closed,!self.ended,
                  self.scrub==nil,self.resumeCheck==nil,self.bufferedSeek==nil,self.position+5<self.duration,
                  self.panel==nil,self.tuningPanel==nil,!self.showingInfo else{return false}
            return UIApplication.shared.applicationState == .active
        }){[weak self] time in
            guard let self,self.generation==token,!self.busy,!self.closed,time>origin else{return}
            self.tick(time)
        }
        player.replaceCurrentItem(with:item)
    }
    func ready(_ token:UUID,at target:Double){
        guard token==generation,!closed else{return}
        reconnectTimeout?.cancel();reconnectTimeout=nil
        openingItem=false;position=target;floor=target
        if destination != nil {announced=true;last=played}
        busy=false;destination=nil;lastTick=Date()
        // Land the first jump before consuming new taps. Keep the last
        // confirmed time and pause intent through any playlist fallback.
        if let queued=queuedJump {
            queuedJump=nil
            if abs(queued-target)>=0.1 {
                seekTo(queued,quickSkip:true)
                return
            }
        }
        if paused {
            updateSubtitle(target);reveal()
            if announced {report("paused")}
        }else if announced {
            // Every confirmed seek (including Play pressed mid-seek) uses
            // the same progress check as a direct Play/Pause press.
            resumePlayback()
        }else{player.play()}
    }
    func tick(_ sec:Double,polled:Bool=false){
        guard !paused,scrub==nil,sec+0.3>=floor else{return}
        let state=player.timeControlStatus
        // Reflect an interruption initiated by tvOS as well as a remote click.
        // A just-issued resume can briefly remain paused until its first frame.
        if state == .paused,resumeCheck==nil,announced,sec+1<duration {
            cancelResumeCheck();paused=true;report("paused");reveal()
            return
        }
        let waiting=state != .playing
        if waitingForData != waiting {waitingForData=waiting}
        if let elapsed=resumeCheck?.elapsed {
            guard state == .playing,resumeCheck?.advanced(to:sec,after:elapsed)==true else{return}
            if polled {resumeCheck=nil}else{cancelResumeCheck()}
            if recovery != .normal {recovery = .normal}
            last=played-10
        }else if !polled,resumeTask != nil {
            // The periodic observer is delivering again.
            resumeTask?.cancel();resumeTask=nil
        }
        floor=0
        // Refresh captions at the media clock rate. Avoid rebuilding the full
        // player view on every sample when neither text nor timeline changed.
        if abs(sec-position)>=0.18 {position=sec}
        updateSubtitle(sec)
        guard player.timeControlStatus == .playing else{return}
        let now=Date()
        played+=min(1,now.timeIntervalSince(lastTick));lastTick=now
        if !announced || played-last>=10 {announced=true;last=played;report("playing")}
        #if LUMA_REVIEW
        if muteTest && played > (spatialTrack == nil ? 5 : 16) && player.isMuted {
            Review.note(["stage":"played","elapsed":played,"muted":true,"position":position,"channels":stream?.source.channels ?? 0,"picture":stream?.source.picture ?? 0,"path":path])
            close()
        }
        #endif
    }
    func report(_ state:String){
        guard !muteTest,let start=PlaybackBookmark.value(confirmed:announced,seconds:position),let edition=info.file else{return}
        let before=updates,api=self.api,t=title,sid=sessionID.uuidString
        updates=Task {
            await before?.value
            do {try await api.timeline(t,edition:edition,seconds:start,state:state,session:sid)}
            catch {if !self.closed && self.issue != Self.retryMessage {self.issue="Plex progress sync is unavailable"}}
        }
    }
    func close(_ message:String?=nil){
        guard !closed else{return}
        closed=true;queuedJump=nil;queueTask?.cancel();report("stopped");save();stopStream();panel=nil
        onClose?(muteTest || !announced ? 0:position,ended,message)
    }
    func reveal(){
        controls=true;hide?.cancel()
        if !paused && !ended && scrub==nil {
            hide=Task{[weak self] in
                do{try await Task.sleep(nanoseconds:5_000_000_000)}catch{return}
                guard let self,self.panel==nil,self.tuningPanel==nil,!self.showingInfo,self.seek==nil else{return}
                self.controls=false;self.selected=0;self.buttons=false
            }
        }
    }
    func toggle(){
        guard !busy,!closed else{return}
        resetCountdown()
        if ended{paused=false;sessionID=UUID();last=0;played=0;open(0);return}
        if paused || (player.timeControlStatus == .paused && resumeCheck==nil) {
            paused=false
            resumePlayback()
        }else{
            cancelResumeCheck()
            paused=true;player.pause()
            // The displayed timeline is throttled. Anchor each pause to the
            // rendered frame, including a quick second click after resuming.
            if let source=stream?.source,let item=player.currentItem {
                let exact=item.currentTime().seconds+source.origin
                if exact.isFinite,exact>=0,abs(exact-position)<0.6 {
                    position=exact;updateSubtitle(exact)
                }
            }
            report("paused")
        }
        if !busy {reveal()}
    }
    func resetCountdown(){
        countdownTask?.cancel();countdownTask=nil;countdown=nil
    }
    func startCountdown(){
        resetCountdown()
        guard !muteTest,options.autoNext,let next=nextEpisode else{return}
        selected=1;countdown=10
        countdownTask=Task{[weak self] in
            for remaining in (0..<10).reversed(){
                do{try await Task.sleep(nanoseconds:1_000_000_000)}catch{return}
                guard let self,!Task.isCancelled,self.ended,!self.closed,self.panel==nil,
                      self.nextEpisode?.id==next.id,UIApplication.shared.applicationState == .active else{
                    self?.resetCountdown();return
                }
                self.countdown=remaining
            }
            self?.jump(next)
        }
    }
    func seekTo(_ goal:Double,quickSkip:Bool=false){
        guard !closed,!busy,goal.isFinite else{return}
        cancelResumeCheck()
        recovery = .normal
        if issue==Self.retryMessage {issue=nil}
        let target=SeekGesture.bound(goal,duration)
        destination=target
        selected=0;buttons=false
        guard let item=player.currentItem,item.status == .readyToPlay,let source=stream?.source,
              let jump=WindowSeek(target:target,origin:source.origin,
                                  loaded:ranges(item.loadedTimeRanges),seekable:ranges(item.seekableTimeRanges)) else{
            open(target);return
        }
        let origin=source.origin
        player.pause();hide?.cancel();busy=true;controls=false;subtitle=nil
        let stamp=UUID();bufferedSeek=stamp
        seekTimeout=Task{[weak self] in
            do {try await Task.sleep(for:.milliseconds(jump.buffered ? 2500:1200))}catch{return}
            guard let self,self.bufferedSeek==stamp else{return}
            self.open(target)
        }
        // Tap skips can land close to the target. Explicit scrubs and
        // chapter jumps retain frame-accurate requests.
        let tolerance=quickSkip ? CMTime(value:1,timescale:8):CMTime.zero
        player.seek(to:CMTime(seconds:jump.local,preferredTimescale:600),toleranceBefore:tolerance,toleranceAfter:tolerance){[weak self] ok in
            Task{@MainActor in
                guard let self,self.bufferedSeek==stamp,!self.closed else{return}
                self.seekTimeout?.cancel();self.bufferedSeek=nil
                let actual=self.player.currentTime().seconds
                guard SeekGesture.landed(finished:ok,elapsed:actual,origin:origin,target:target) else{self.open(target);return}
                self.ready(self.generation,at:quickSkip ? max(0,actual+origin):target)
            }
        }
    }
    func track(_ kind:Int){
        guard let file=info.file else{return}
        let choices=file.streams.filter{$0.type==kind && $0.usable}
        var items=([nil as Track?]+choices.map{Optional($0)}).map{t in
            let on=(kind==2 ? info.audio:info.subtitle)?.id==t?.id && (kind != 2 || spatialTrack==nil) && (kind != 3 || !info.automaticSubtitles)
            return Choice(t?.menuLabel(in:file.streams) ?? (kind==2 ? "Automatic · prefer original":"Off"),on ? "checkmark":"circle"){[weak self] in
                guard let self else{return}
                if kind==2 {self.spatialTrack=nil;self.info.audio=t}else{self.info.automaticSubtitles=false;self.info.subtitle=t}
                SeriesTracks(prefs:.standard,scope:self.tuningScope).save(t,type:kind,item:self.title,file:file,series:false)
                self.open(self.position)
            }
        }
        if kind==3 {
            let name=info.automaticSubtitles ? "Automatic · "+(info.subtitle?.menuLabel ?? "Off"):"Automatic · use language settings"
            items.insert(Choice(name,info.automaticSubtitles ? "checkmark":"circle"){[weak self] in
                guard let self else{return}
                SeriesTracks(prefs:.standard,scope:self.tuningScope).useAutomatic(self.title,file)
                self.info.automaticSubtitles=true;self.open(self.position)
            },at:0)
        }
        if title.type=="episode",title.seriesID.numericKey {
            items.append(Choice("Remember for this series","rectangle.stack"){[weak self] in
                guard let self else{return}
                let candidates=[nil as Track?]+choices.filter{!$0.language.isEmpty}.map{Optional($0)}
                self.panel=SheetMenu(title:"Series preference",items:candidates.map{t in
                    Choice(t?.menuLabel(in:file.streams) ?? (kind==2 ? "Automatic · prefer original":"Off"),"globe"){[weak self] in
                        guard let self else{return}
                        SeriesTracks(prefs:.standard,scope:self.tuningScope).save(t,type:kind,item:self.title,file:file,series:true)
                        if kind==2 {self.spatialTrack=nil;self.info.audio=t}else{self.info.automaticSubtitles=false;self.info.subtitle=t}
                        self.open(self.position)
                    }
                })
            })
        }
        if kind==2, #available(tvOS 26.0, *),
           AVAudioSession.sharedInstance().currentRoute.outputs.contains(where:{$0.portType == .HDMI}) {
            for track in choices where track.codec=="truehd" && track.label.localizedCaseInsensitiveContains("Atmos") {
                items.append(Choice("Try 7.1.4 render · "+track.label,spatialTrack==track.id ? "checkmark":"circle"){[weak self] in
                    guard let self else{return}
                    // Per viewing only. Do not replace the saved audio preference.
                    self.info.audio=track;self.spatialTrack=track.id;self.open(self.position)
                })
            }
        }
        panel=SheetMenu(title:kind==2 ? "Audio":"Subtitles",items:items)
    }

}
private struct FilmLayer:UIViewControllerRepresentable {
    let player:AVPlayer
    func makeUIViewController(context:Context)->AVPlayerViewController{
        let controller=AVPlayerViewController()
        controller.showsPlaybackControls=false
        controller.appliesPreferredDisplayCriteriaAutomatically=true
        controller.player=player
        controller.view.isUserInteractionEnabled=false
        return controller
    }
    func updateUIViewController(_ c:AVPlayerViewController,context:Context){}
    static func dismantleUIViewController(_ c:AVPlayerViewController,coordinator:()){c.player=nil}
}
private struct TimelinePicture:View {
    let api:PlexAPI,images:ScrubImages,chapter:Chapter?
    @State private var picture:(key:String,image:UIImage)?
    var body:some View {
        ZStack {
            if let picture,picture.key==images.timed || picture.key==images.chapter {
                ZStack(alignment:.bottomLeading) {
                    Image(uiImage:picture.image).resizable().scaledToFill().frame(width:320,height:180).clipped()
                    if picture.key==images.chapter,let chapter {
                        Text("Chapter start   "+DisplayTime.format(chapter.seconds))
                            .font(.system(size:20,weight:.semibold)).monospacedDigit()
                            .padding(.horizontal,12).padding(.vertical,6)
                            .background(.black.opacity(0.82),in:Capsule()).padding(10)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius:14))
                .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(.white.opacity(0.8),lineWidth:2))
                .shadow(color:.black.opacity(0.6),radius:14,y:6)
            }
        }
        .frame(width:320,height:180)
        .task(id:images) {
            // Avoid a request per movement event. Loading never gates a seek.
            do {try await Task.sleep(nanoseconds:100_000_000)} catch {return}
            let result=await images.firstAvailable { key -> UIImage? in
                guard let data=try? await api.data(key,headers:["Accept":"image/jpeg"]),
                      !Task.isCancelled,data.count<=4_194_304,let image=UIImage(data:data) else{return nil}
                return await image.byPreparingThumbnail(ofSize:CGSize(width:480,height:270))
            }
            if !Task.isCancelled {picture=result}
        }
    }
}
struct PlaybackCaptions:View {
    let cue:SubtitleCue,tuning:PlaybackTuning,controls:Bool,limit:Double
    var belowMenu=false
    var body:some View {
        let top=(cue.pictures.map{$0.y}.min() ?? 0)*1080
        let bottom=(cue.pictures.map{$0.y+$0.h}.max() ?? 0)*1080
        let lift=controls ? CaptionPlacement.lift(top:top,bottom:bottom,limit:limit):0
        let scale=belowMenu ? min(1,178/max(1,bottom-top)):1
        let offset=belowMenu ? 1010-bottom*scale:-lift
        ZStack {
            ForEach(cue.pictures){p in
                Image(uiImage:p.image).resizable().frame(width:p.w*1920*scale,height:p.h*1080*scale)
                    .position(x:960+(p.x+p.w/2-0.5)*1920*scale,y:(p.y+p.h/2)*1080*scale+offset)
            }
            if !cue.text.isEmpty {
                Text(cue.text).multilineTextAlignment(.center).font(.system(size:tuning.textSize,weight:.semibold))
                    .foregroundStyle(tuning.textColour).padding(10).background(.black.opacity(0.72))
                    .minimumScaleFactor(belowMenu ? 0.62:1)
                    .frame(width:1620,height:belowMenu ? 178:920,alignment:.bottom)
                    .offset(y:belowMenu ? 381:limit-1000)
            }
        }.frame(width:1920,height:1080).allowsHitTesting(false)
    }
}

struct Theatre:View {
    @ObservedObject var session:Screening
    var dragTimeline:((Double,Double,Double)->Void)? {
        guard session.scrub?.manual==true else{return nil}
        return {dx,velocity,width in session.slide(dx,velocity,width)}
    }
    func playKey(){session.playPause()}
    @Environment(\.scenePhase) var phase
    var body:some View{
        ZStack{
            Color.black
            FilmLayer(player:session.player).allowsHitTesting(false)
            RemoteSurface(back:session.back,move:{session.move($0)},select:session.select,play:playKey,allowHold:!session.busy,repeatMove:{session.move($0,held:$1)},slide:dragTimeline,holdEnded:session.finishHold){
                ZStack{
                    Color.black.opacity(0.001)
                    let hasMenu=session.panel != nil || session.tuningPanel != nil || session.showingInfo
                    if session.busy,session.recovery == .reconnecting {
                        Text(session.paused ? "Paused · Reconnecting…" : "Reconnecting…")
                            .font(.system(size:29,weight:.semibold))
                    }
                    else if session.busy {VStack(spacing:29){ProgressView();Text(session.title.display).font(.system(size:39,weight:.semibold));Text((session.queuedJump ?? session.destination).map{"Jumping to "+DisplayTime.format($0)} ?? "Opening original file").font(.system(size:25))}}
                    else if hasMenu {
                        // One sheet at a time. Leave a clear strip below it for
                        // dialogue, even between cues so controls stay still.
                        ZStack {
                            Color.black.opacity(0.76)
                            Group {
                                if let edit=session.tuningPanel {SyncView(panel:edit)}
                                else if session.showingInfo {PlaybackInfo(session:session)}
                                else if let p=session.panel {
                                    MenuView(menu:p,playback:true).accessibilityElement(children:.ignore)
                                        .accessibilityLabel(Text(verbatim:FocusLabels.menu(p)))
                                }
                            }.frame(width:1920,height:850).offset(y:-100)
                        }
                    }
                    else if session.ended {finish}
                    else if session.controls {overlay}
                    else if let label=session.shortcut {
                        HStack(spacing:16){Image(systemName:"forward.end.fill");Text(label);Text("·  ↑").opacity(0.7)}
                            .font(.system(size:28,weight:.semibold)).padding(.horizontal,29).frame(height:68)
                            .foregroundStyle(Color.ink).background(Color.white,in:Capsule())
                            .frame(width:1720,height:880,alignment:.bottomTrailing)
                    }
                    if !session.busy,!session.ended,let cue=session.subtitle {
                        let limit=CaptionPlacement.bottom(controls:session.controls,scrubbing:session.scrub != nil,
                            preview:timelineImages != nil,issue:session.issue != nil)
                        let shortcut = !session.controls && session.shortcut != nil
                        PlaybackCaptions(cue:cue,tuning:session.tuning,controls:session.controls || shortcut,
                                         limit:shortcut ? 882:limit,belowMenu:hasMenu)
                    }
                }.foregroundStyle(.white)
            }
        }.ignoresSafeArea().onAppear{session.begin()}.onDisappear{session.close()}
            .onChange(of:phase){_,p in
                if p != .active {
                    session.resetCountdown()
                    if session.scrub != nil {
                        session.paused=true;session.cancelGesture();session.reveal()
                    }
                }
                if p == .background {session.close()}
            }
    }
    @ViewBuilder var finish:some View {
        VStack(spacing:28){
            Text(session.title.display).font(.system(size:56,weight:.bold)).lineLimit(1)
            if let raw=session.nextEpisode {
                let next=session.visibleEpisode(raw)
                Artwork(api:session.api,key:next.still.isEmpty ? next.art:next.still,still:true)
                    .frame(width:480,height:270).clipShape(RoundedRectangle(cornerRadius:18))
                Text("Up next   ·   "+next.badge+"   "+next.name).font(.system(size:34,weight:.medium)).lineLimit(1)
            }
            HStack(spacing:22){
                ForEach(session.endActions.indices,id:\.self){i in
                    Text(session.endActions[i]).font(.system(size:29,weight:.semibold)).padding(24)
                        .foregroundStyle(session.selected==i ? Color.ink:Color.white)
                        .background(session.selected==i ? Color.white:.white.opacity(0.2),in:Capsule())
                }
            }
            if let seconds=session.countdown {
                Text("Starting in \(seconds)s   ·   Back to cancel").foregroundStyle(Color.amber)
            }else{Text("Back to library").foregroundStyle(.secondary)}
        }.font(.system(size:27,weight:.medium)).frame(width:1600)
    }
    var overlay:some View{
        let pos=session.seek ?? session.position
        let ratio=min(1,max(0,pos/session.duration))
        let left=DisplayTime.format(max(0,session.duration-pos))
        let chapter=session.visibleEpisode(session.title).chapters.last{$0.seconds<=pos}
        let manual=session.scrub?.manual==true
        return VStack(alignment:.leading,spacing:20){
            Text(session.title.display).font(.system(size:52,weight:.bold)).lineLimit(1)
            if session.title.type=="episode" {
                Text(session.visibleEpisode(session.title).caption).foregroundStyle(Color.amber).font(.system(size:30)).lineLimit(1)
            }
            Spacer()
            if let issue=session.issue {Text(issue).foregroundStyle(Color.amber)}
            HStack {
                if let scrub=session.scrub {
                    let delta=scrub.target-scrub.anchor
                    if abs(delta)>=0.1 {
                        Image(systemName:delta<0 ? "backward.fill":"forward.fill")
                        Text((delta<0 ? "−":"+")+DisplayTime.format(abs(delta))).foregroundStyle(Color.amber)
                    } else {
                        Image(systemName:"pause.fill").foregroundStyle(Color.amber)
                    }
                    Text(scrub.manual ? "OK to play here    ·    Back to cancel":"Release to jump   ·   Back to cancel")
                } else {
                    Label(session.paused ? "Paused" : session.waitingForData ? "Buffering" : "Playing",
                          systemImage:session.paused ? "pause.fill" : session.waitingForData ? "hourglass" : "play.fill")
                        .font(.system(size:29,weight:.bold)).foregroundStyle(Color.amber)
                    if session.buttons {
                        Text("↑  Timeline")
                    } else {
                        Text(session.recovery.needsFreshItem ? "OK to reconnect" : session.paused ? "OK to resume" : "OK to pause")
                        Text("↑  Scrub    ↓  Controls").foregroundStyle(.white.opacity(0.8))
                    }
                }
                Spacer()
                if let chapter {Text(chapter.title).foregroundStyle(.white.opacity(0.88)).lineLimit(1).layoutPriority(-1)}
            }.font(.system(size:27,weight:.medium))
            if session.scrub != nil {
                GeometryReader{g in
                    let center=ratio*g.size.width
                    VStack(spacing:10) {
                        if let images=timelineImages {
                            TimelinePicture(api:session.api,images:images,chapter:chapter)
                                .offset(x:max(0,min(g.size.width-320,center-160)))
                                .frame(width:g.size.width,alignment:.leading)
                        }
                        Text(DisplayTime.format(pos)).font(.system(size:30,weight:.bold,design:.monospaced))
                            .foregroundStyle(Color.ink).frame(width:194,height:56).background(Color.white,in:RoundedRectangle(cornerRadius:14))
                            .offset(x:max(0,min(g.size.width-194,center-97)))
                            .frame(width:g.size.width,alignment:.leading)
                    }.frame(width:g.size.width,height:g.size.height,alignment:.bottom)
                }.frame(height:timelineImages != nil ? 246:56)
            }
            GeometryReader{ g in
                ZStack(alignment:.leading){
                    Capsule().fill(.white.opacity(0.3)).frame(height:9)
                    Capsule().fill(Color.amber).frame(width:ratio*g.size.width,height:9)
                    ForEach(session.title.chapters.indices,id:\.self){i in
                        let t=session.title.chapters[i].seconds
                        if t>0 && t<session.duration {
                            Rectangle().fill(.black.opacity(0.85)).frame(width:3,height:10).offset(x:g.size.width*t/session.duration)
                        }
                    }
                    if let scrub=session.scrub {
                        Circle().stroke(.white.opacity(0.85),lineWidth:3).frame(width:16,height:16)
                            .offset(x:g.size.width*min(1,max(0,scrub.anchor/session.duration))-8)
                    }
                    Circle().fill(.white).frame(width:26,height:26).offset(x:g.size.width*ratio-13)
                }.frame(height:24)
            }.frame(height:24)
            HStack{Text(DisplayTime.format(session.scrub?.anchor ?? pos));Spacer();Text("−"+left+"   /   "+DisplayTime.format(session.duration))}
                .font(.system(size:27,weight:.medium,design:.monospaced))
            HStack(spacing:16){
                ForEach(session.actions.indices,id:\.self){i in
                    let hot=session.buttons && i==session.selected
                    Label(session.actions[i],systemImage:session.controlIcons[i])
                        .font(.system(size:26,weight:.semibold)).lineLimit(1).padding(.horizontal,25).frame(height:66)
                        .background(hot ? Color.white:.white.opacity(0.17),in:Capsule()).foregroundStyle(hot ? Color.ink:.white)
                }
            }.opacity(session.buttons && session.scrub==nil ? 1:0)
             .accessibilityElement(children:.ignore)
             .accessibilityLabel(Text(verbatim:FocusLabels.control(session.actions,selected:session.selected)))
             .accessibilityHidden(!session.buttons || session.scrub != nil)
        }.padding(96).background(LinearGradient(stops:[.init(color:.black.opacity(0.92),location:0),.init(color:.clear,location:manual ? 0.29:0.38),.init(color:.black.opacity(0.89),location:manual ? 0.48:0.77),.init(color:.black,location:1)],startPoint:.top,endPoint:.bottom))
    }
    // Avoid a blank preview slot when Plex has no stills for this edition.
    // Keep time and captions steady while an eligible image is in flight.
    private var timelineImages:ScrubImages? {
        guard let scrub=session.scrub,scrub.manual,!session.hidePreviews,let file=session.info.file else{return nil}
        let chapter=session.visibleEpisode(session.title).chapters.last{$0.seconds<=scrub.target}
        let images=ScrubImages(file:file,seconds:scrub.target,at:chapter)
        return images.timed != nil || images.chapter != nil ? images:nil
    }
}
