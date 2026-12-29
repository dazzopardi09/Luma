import AVFoundation

// The trailer has its own player and no connection to the feature's playback state.
@MainActor final class TrailerPlayback {
    let player=AVPlayer()
    private var status:NSKeyValueObservation?
    private var end=[NSObjectProtocol]()
    private var timeout:Task<Void,Never>?
    private var finished=false

    func start(_ clip:TrailerClip,finish:@escaping (Bool)->Void) {
        guard player.currentItem==nil,!finished else{return}
        let item=AVPlayerItem(url:clip.url)
        #if LUMA_REVIEW || os(macOS)
        player.isMuted=true
        #endif
        status=item.observe(\.status,options:[.initial,.new]){[weak self] item,_ in
            if item.status == .failed {Task { @MainActor in self?.close(true,finish) }}
        }
        for name in [AVPlayerItem.didPlayToEndTimeNotification,AVPlayerItem.failedToPlayToEndTimeNotification] {
            let failed=name==AVPlayerItem.failedToPlayToEndTimeNotification
            end.append(NotificationCenter.default.addObserver(forName:name,object:item,queue:.main){[weak self] _ in
                Task { @MainActor in self?.close(failed,finish) }
            })
        }
        timeout=Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds:18_000_000_000)
            guard !Task.isCancelled,let self,self.player.timeControlStatus == .waitingToPlayAtSpecifiedRate,
                  !(self.player.currentTime().seconds>0) else{return}
            self.close(true,finish)
        }
        player.replaceCurrentItem(with:item)
        player.play()
    }

    private func close(_ failed:Bool,_ finish:(Bool)->Void) {
        guard !finished else{return}
        stop()
        finish(failed)
    }
    func stop(){
        guard !finished else{return}
        finished=true
        timeout?.cancel()
        status?.invalidate()
        end.forEach{NotificationCenter.default.removeObserver($0)}
        end.removeAll()
        player.pause()
        player.replaceCurrentItem(with:nil)
    }
}
