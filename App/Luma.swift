import SwiftUI
import AVKit

@main struct LumaTVApp:App {
    init(){ PlaybackCache.shared.removePreviousSessions() }
    var body:some Scene { WindowGroup { Portal() } }
}
struct Shelf:View {
    @StateObject private var model=Library()
    @State private var search=""
    @Environment(\.scenePhase) private var phase
    let mint=Color(red:0.48,green:0.92,blue:0.83)
    var body:some View {
        ZStack {
            Color(red:0.03,green:0.05,blue:0.08).ignoresSafeArea()
            RadialGradient(colors:[Color(red:0.07,green:0.29,blue:0.33),.clear],center:.topTrailing,startRadius:10,endRadius:1350).ignoresSafeArea()
            VStack(alignment:.leading,spacing:28) {
                HStack {
                    Image(systemName:"circle.lefthalf.filled").foregroundStyle(mint)
                    Text("LUMA").fontWeight(.bold).tracking(7)
                    Spacer()
                    Label(AVPlayer.eligibleForHDRPlayback ? "HDR available":"Standard display",systemImage:"tv").foregroundStyle(.secondary)
                }.font(.system(size:31))
                if let warning=model.warning {
                    Text(warning).foregroundStyle(.orange).font(.system(size:26)).lineLimit(2)
                }
                if let busy=model.busy {
                    Spacer()
                    HStack(spacing:30) {ProgressView();Text(busy);Spacer();Button("Cancel"){model.back()}}
                    Spacer()
                } else if let film=model.selected {
                    details(film)
                } else if let directory=model.directory {
                    browser(directory)
                } else {
                    if model.links {directLink} else {login}
                }
            }.padding(.horizontal,60).padding(.vertical,24)
        }
        .environment(\.colorScheme,.dark)
        .onChange(of:model.directory){_,_ in search=""}
        .onChange(of:phase){_,state in if state == .background { model.close() }}
        .fullScreenCover(item:$model.current) { stream in
            Watch(job:stream,model:model).ignoresSafeArea()
        }
    }
    var directLink:some View {
        VStack(alignment:.leading,spacing:38){
            Spacer()
            Text("Open a video link").font(.system(size:65,weight:.bold))
            Text("Paste a direct HTTPS link using your phone’s keyboard. MKV requires byte-range support. MP4, M4V, MOV and HLS open in the system player.")
                .font(.system(size:30)).foregroundStyle(.secondary)
            TextField("https://",text:$model.address).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            HStack(spacing:32){
                Button("Open"){model.openLink()}
                Button("Use a shared folder"){model.address="";model.links=false;model.warning=nil}
            }
            Spacer()
        }.onExitCommand {model.address="";model.links=false;model.warning=nil}
    }
    var login:some View {
        HStack(alignment:.center,spacing:100) {
            VStack(alignment:.leading,spacing:28){
                Text("NETWORK LIBRARY").tracking(4).font(.system(size:25,weight:.bold)).foregroundStyle(mint)
                Text("Connect to your movies").font(.system(size:76,weight:.bold)).lineLimit(3).minimumScaleFactor(0.75)
                Text("Use an SMB account with read access. The Apple TV plays files directly from your server.").font(.system(size:31)).foregroundStyle(.secondary)
                Button("Open a video link"){model.links=true;model.warning=nil}.font(.system(size:30))
            }.frame(width:610,alignment:.leading)
            VStack(alignment:.leading,spacing:16){
                TextField("Server name or local IP",text:Binding(get:{model.access.host},set:{newValue in
                        if newValue != model.access.host {model.access.password=""; model.access.user=""}
                        model.access.host=newValue
                    }))
                HStack(spacing:26){
                    TextField("Share",text:$model.access.share)
                    TextField("Folder (optional)",text:$model.access.path)
                }
                TextField("User name",text:Binding(get:{model.access.user},set:{newValue in
                        if newValue != model.access.user {model.access.password=""}
                        model.access.user=newValue
                    }))
                SecureField("Password",text:$model.access.password)
                Toggle("Remember on this Apple TV",isOn:$model.remember).font(.system(size:28))
                HStack(spacing:32){
                    Button("Connect"){
                        model.access.path=model.access.path.trimmingCharacters(in:CharacterSet(charactersIn:"/"))
                        model.browse(model.access.path,signingIn:true)
                    }
                    Button("Forget account"){
                        Access.forget();model.access.user="";model.access.password="";model.remember=false
                    }
                }.padding(.top,10)
            }.textInputAutocapitalization(.never).autocorrectionDisabled().font(.system(size:30))
        }.frame(maxHeight:.infinity)
    }
    func browser(_ path:String)->some View {
        VStack(alignment:.leading,spacing:20){
            HStack(spacing:30){
                Button {model.back()}label:{Image(systemName:"chevron.left")}
                Text(path.split(separator:"/").last.map(String.init) ?? model.access.share)
                    .font(.system(size:46,weight:.semibold)).lineLimit(1)
                Spacer()
                Button("Refresh"){model.browse(path)}
                Button("Account"){model.directory=nil;model.warning=nil}
            }
            TextField("Filter this folder",text:$search).autocorrectionDisabled()
            let matches=search.isEmpty ? model.entries : model.entries.filter{$0.name.localizedCaseInsensitiveContains(search)}
            if matches.isEmpty {Text("No matching folders or movies.").foregroundStyle(.secondary)}
            ScrollView{
                LazyVStack(spacing:14){
                    ForEach(matches){entry in
                        Button{model.open(entry)}label:{
                            HStack(spacing:24){
                                Image(systemName:entry.folder ? "folder.fill":"film").frame(width:42)
                                Text(entry.name).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Image(systemName:entry.folder ? "chevron.right":"play.fill")
                            }.font(.system(size:30,weight:.medium))
                        }
                    }
                }.padding(.horizontal,32).padding(.vertical,22)
            }
        }.onExitCommand{model.back()}
    }
    func details(_ entry:Entry)->some View {
        VStack(alignment:.leading,spacing:28){
            Spacer()
            Text("LOCAL PLAYBACK").tracking(4).font(.system(size:25,weight:.bold)).foregroundStyle(mint)
            Text((entry.name as NSString).deletingPathExtension).font(.system(size:58,weight:.bold)).minimumScaleFactor(0.65).lineLimit(2)
            HStack(spacing:36){
                if model.canResume {Button("Resume at \(Int(model.progress)/60)m \(Int(model.progress)%60)s"){model.play(resume:true)}}
                Button(model.canResume ? "Play from start":"Play"){model.play(resume:false)}
                Button("Back"){model.back()}
            }.padding(.vertical,12)
            HStack(spacing:32){
                Button("Check audio"){model.checkAudio()}.font(.system(size:28))
                Text(model.audioDetails.isEmpty ? "Check the selected soundtrack silently." : model.audioDetails)
                    .font(.system(size:25)).lineLimit(3).foregroundStyle(.secondary)
            }.onChange(of:model.compatible){_,_ in model.audioDetails=""}
            Divider()
            HStack(spacing:40){
                Toggle("HDR10 for Profile 7",isOn:$model.hdr)
                Toggle("Prefer compatible audio",isOn:$model.compatible)
            }.font(.system(size:30))
            Text("Original language comes first. Compatible audio favours Dolby Digital Plus Atmos in that language.").font(.system(size:26)).foregroundStyle(.secondary)
            HStack(spacing:24) {
                Text("Audio timing").font(.system(size:31,weight:.medium))
                Button("Earlier"){model.offset=max(-1000,model.offset-50)}
                Text("\(model.offset) ms").monospacedDigit().frame(width:175)
                Button("Later"){model.offset=min(1000,model.offset+50)}
                Button("Reset"){model.offset=0}
            }.font(.system(size:29))
            Spacer()
        }.onExitCommand{model.back()}
    }
}
struct Watch:UIViewControllerRepresentable {
    let job:Stream
    let model:Library
    final class Coordinator {
        var stream:Stream?
        var status:NSKeyValueObservation?
        var end:[NSObjectProtocol]=[]
        var time:Any?
    }
    func makeCoordinator()->Coordinator {Coordinator()}
    func makeUIViewController(context:Context)->AVPlayerViewController {
        let view=AVPlayerViewController()
        context.coordinator.stream=job
        guard let url=job.playbackURL else {
            DispatchQueue.main.async {
                if model.current?.id==job.id {model.close()}
            }
            return view
        }
        let item=AVPlayerItem(url:url)
        item.preferredForwardBufferDuration=12
        view.appliesPreferredDisplayCriteriaAutomatically=true
        let player=AVPlayer(playerItem:item)
        if job.nativeURL != nil {
            let criteria=AVPlayerMediaSelectionCriteria(principalMediaCharacteristics:[.isOriginalContent],
                preferredLanguages:nil,preferredMediaCharacteristics:[.isMainProgramContent])
            player.setMediaSelectionCriteria(criteria,forMediaCharacteristic:.audible)
        }
        view.player=player
        let c=context.coordinator
        c.status=item.observe(\.status,options:[.initial,.new]){ item,_ in
            if item.status == .failed {
                DispatchQueue.main.async {
                    model.playerFailed(job)
                }
            }
        }
        if job.source.separateAudio {
            c.end.append(NotificationCenter.default.addObserver(forName:AVPlayerItem.playbackStalledNotification,
                                                                object:item,queue:.main){ [weak player] _ in
                Task { @MainActor [weak player, weak job] in
                    guard let start=player?.currentTime().seconds,start.isFinite else {return}
                    try? await Task.sleep(nanoseconds:20_000_000_000)
                    guard let job,model.current?.id==job.id,let player,
                          player.timeControlStatus == .waitingToPlayAtSpecifiedRate,
                          abs(player.currentTime().seconds-start)<0.1 else {return}
                    model.playerFailed(job)
                }
            })
        }
        c.time=player.addPeriodicTimeObserver(forInterval:CMTime(seconds:3,preferredTimescale:600),queue:.main){t in
            Task { @MainActor in model.rememberTime(job,t.seconds) }
        }
        c.end.append(NotificationCenter.default.addObserver(forName:AVPlayerItem.timeJumpedNotification,
                                                            object:item,queue:.main){_ in
            Task { @MainActor in
                guard !job.key.isEmpty,model.current?.id==job.id else {return}
                job.resumeSession.observe(item.currentTime().seconds)
            }
        })
        for name in [AVPlayerItem.didPlayToEndTimeNotification,AVPlayerItem.failedToPlayToEndTimeNotification]{
            c.end.append(NotificationCenter.default.addObserver(forName:name,object:item,queue:.main){_ in
                Task { @MainActor in
                    guard model.current?.id==job.id else{return}
                    if name==AVPlayerItem.failedToPlayToEndTimeNotification {
                        if job.source.separateAudio {model.playerFailed(job);return}
                        model.warning="Playback stopped. Check your server and resume."
                    }
                    else {model.finished(job,item.currentTime().seconds)}
                    model.close()
                }
            })
        }
        do {
            let session=AVAudioSession.sharedInstance()
            try session.setCategory(.playback,mode:.moviePlayback)
            try session.setSupportsMultichannelContent(true)
            try session.setActive(true)
        } catch {
            DispatchQueue.main.async {
                if model.current?.id==job.id {model.warning="tvOS could not configure multichannel audio. Check your output device."}
            }
        }
        player.play()
        return view
    }
    func updateUIViewController(_ uiViewController:AVPlayerViewController,context:Context){}
    static func dismantleUIViewController(_ view:AVPlayerViewController,coordinator:Coordinator){
        coordinator.status?.invalidate()
        coordinator.end.forEach{NotificationCenter.default.removeObserver($0)}
        if let time=coordinator.time { view.player?.removeTimeObserver(time) }
        view.player?.pause();view.player=nil
        // SwiftUI may already have cleared the cover binding. Stop only the
        // stream this controller owns, even if a new movie is opening.
        coordinator.stream?.stop()
        coordinator.stream=nil
    }
}
