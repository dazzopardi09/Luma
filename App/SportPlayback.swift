import AVFoundation
import Foundation

// A session belongs to one viewing only. Never use the tuner's shared channel stop.
@MainActor final class SportPlayback {
    let player=AVPlayer()
    private var lease:SportSession?
    private var startTask:Task<Void,Never>?
    private var watchdog:Task<Void,Never>?
    private var reporting:Task<Void,Never>?
    private var observations=[NSObjectProtocol]()
    private var finished=false
    private var connection:URLSession=PlexAPI.session

    func start(_ channel:SportChannel,feed:SportsFeed,prepared:(()->Void)?=nil,finish:@escaping (Bool)->Void) {
        guard startTask==nil,!finished else{return}
        connection=feed.tuner
        player.allowsExternalPlayback=false
        #if LUMA_REVIEW || os(macOS)
        player.isMuted=true
        player.volume=0
        #endif
        startTask=Task { [weak self] in
            do {
                let session=try await feed.tune(channel)
                guard let self,!self.finished,!Task.isCancelled else {
                    Task.detached {await session.close(using:feed.tuner)}
                    return
                }
                self.lease=session
                self.play(session.playlist,finish:finish)
                prepared?()
            }catch {
                guard let self,!self.finished,!Task.isCancelled else{return}
                self.stop();finish(true)
            }
        }
    }
    private func play(_ url:URL,finish:@escaping (Bool)->Void) {
        let item=AVPlayerItem(url:url)
        for name in [AVPlayerItem.didPlayToEndTimeNotification,AVPlayerItem.failedToPlayToEndTimeNotification] {
            observations.append(NotificationCenter.default.addObserver(forName:name,object:item,queue:.main){[weak self] _ in
                Task {@MainActor in
                    guard let self,!self.finished else{return}
                    self.stop();finish(name==AVPlayerItem.failedToPlayToEndTimeNotification)
                }
            })
        }
        player.replaceCurrentItem(with:item)
        player.play()
        if let timeline=lease?.timeline {
            reporting=Task { [weak self] in
                var previous:PlexLiveTimeline.State?
                var next=0.0
                while !Task.isCancelled,let sample=self?.liveSample() {
                    let now=ProcessInfo.processInfo.systemUptime
                    if previous != sample.state || now>=next {
                        previous=sample.state
                        next=now+9
                        await timeline.send(sample.state,seconds:sample.seconds)
                    }
                    do {try await Task.sleep(nanoseconds:500_000_000)} catch {return}
                }
            }
        }
        watchdog=Task { [weak self] in
            var waiting=0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds:500_000_000)
                guard let self,!Task.isCancelled,!self.finished else{return}
                let p=self.player
                waiting = p.timeControlStatus == .waitingToPlayAtSpecifiedRate || item.status == .unknown ? waiting+1:0
                if p.status == .failed || item.status == .failed || waiting>=56 {
                    self.stop();finish(true);return
                }
            }
        }
    }
    private func liveSample()->(state:PlexLiveTimeline.State,seconds:Double)? {
        guard !finished,let item=player.currentItem else{return nil}
        let state:PlexLiveTimeline.State
        switch player.timeControlStatus {
        case .playing:state = .playing
        case .paused:state = .paused
        default:state = .buffering
        }
        return (state,item.currentTime().seconds)
    }
    func stop(){
        guard !finished else{return}
        let finalTime=player.currentTime().seconds
        let pending=reporting
        pending?.cancel();reporting=nil
        finished=true
        startTask?.cancel();watchdog?.cancel()
        observations.forEach{NotificationCenter.default.removeObserver($0)}
        observations.removeAll()
        player.pause()
        player.replaceCurrentItem(with:nil)
        if let session=lease {
            lease=nil
            let client=connection
            Task.detached {
                // No in-flight playing report may run after stopped. Keep the
                // final report scoped to the consumer that made this tune.
                if let pending,let timeline=session.timeline {
                    await pending.value
                    await timeline.send(.stopped,seconds:finalTime)
                }
                await session.close(using:client)
            }
        }
    }
}

#if os(tvOS)
import SwiftUI
import AVKit

struct LiveSportPlayer:View {
    let channel:SportChannel,api:PlexAPI
    let finish:(Bool)->Void
    @Environment(\.scenePhase) var phase
    @State private var loading=true
    var body:some View {
        ZStack {
            LiveSportSurface(channel:channel,api:api,finish:finish,prepared:{loading=false})
            if loading {
                ZStack {
                    Color.ink
                    VStack(spacing:24) {
                        Image(systemName:"sportscourt.fill").font(.system(size:64)).foregroundStyle(Color.amber)
                        Text("Opening "+channel.label).font(.system(size:42,weight:.bold))
                        Text("Press Back to cancel").font(.system(size:25)).foregroundStyle(Color.amber)
                    }.foregroundStyle(.white)
                }.allowsHitTesting(false)
            }
        }
            .onExitCommand {finish(false)}
            .onChange(of:phase){_,p in if p == .background {finish(false)}}
    }
}

private struct LiveSportSurface:UIViewControllerRepresentable {
    let channel:SportChannel,api:PlexAPI
    let finish:(Bool)->Void
    let prepared:()->Void
    func makeCoordinator()->SportPlayback {SportPlayback()}
    func makeUIViewController(context:Context)->AVPlayerViewController {
        let vc=AVPlayerViewController()
        vc.allowsPictureInPicturePlayback=false
        vc.player=context.coordinator.player
        guard let feed=try? SportsFeed.configured(api) else{DispatchQueue.main.async{finish(true)};return vc}
        context.coordinator.start(channel,feed:feed,prepared:prepared,finish:finish)
        return vc
    }
    func updateUIViewController(_ vc:AVPlayerViewController,context:Context){}
    static func dismantleUIViewController(_ vc:AVPlayerViewController,coordinator:SportPlayback){
        coordinator.stop();vc.player=nil
    }
}
#endif
