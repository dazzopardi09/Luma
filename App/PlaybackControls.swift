import Foundation

@MainActor extension Screening {
    var nextEpisode:Title? {EpisodeOrder.next(after:title,in:queue)}
    var actions:[String] {
        [paused ? "Play":"Pause","Seek","Audio","Subtitles","More"]+(nextEpisode==nil ? []:["Next episode"])
    }
    var controlIcons:[String] {
        [paused ? "play.fill":"pause.fill","timeline.selection","waveform","captions.bubble","ellipsis","forward.end.fill"]
    }
    private func moreControls(){
        var options=[
            Choice("Sync","slider.horizontal.3"){[weak self] in
                guard let self else{return}
                self.tuningPanel=TuningPanel(draft:self.tuning)
            },
            Choice("Info","info.circle"){[weak self] in self?.showingInfo=true}
        ]
        let chapters=visibleEpisode(title).chapters
        if !chapters.isEmpty {
            options.append(Choice("Chapters","list.number"){[weak self] in
                let items=chapters.map{part in
                    Choice(part.title+"   "+DisplayTime.format(part.seconds)){[weak self] in self?.seekTo(part.seconds)}
                }
                let current=chapters.lastIndex{$0.seconds <= (self?.position ?? 0)} ?? 0
                self?.panel=SheetMenu(title:"Chapters",items:items,cursor:current)
            })
        }
        if queue.count>1 {
            options.append(Choice("Play queue","list.bullet"){[weak self] in self?.queueMenu()})
        }
        options.append(Choice("Resync playback","arrow.triangle.2.circlepath"){[weak self] in
            // Recreate the decoder and timeline at the last confirmed position.
            // Don't store timing offsets for a transient loss of sync.
            guard let self,!self.closed,!self.busy,!self.ended,self.scrub==nil else{return}
            self.open(self.position)
        })
        options.append(Choice("Close playback","xmark"){[weak self] in self?.close()})
        panel=SheetMenu(title:"More",items:options)
    }
    var marker:TimeMarker? {
        title.markers.first{$0.contains(position) && ($0.end<duration-1 || ($0.kind=="credits" && nextEpisode != nil))}
    }
    var shortcut:String? {
        guard let marker else{return nil}
        if marker.kind=="credits" && marker.end>=duration-1 {return "Next episode"}
        return marker.kind=="intro" ? "Skip intro" : marker.kind=="commercial" ? "Skip ads":"Skip credits"
    }
    func playPause(){
        guard !closed else{return}
        // A seek is asynchronous. Carry the request through to ready().
        if busy {
            // A second press during a jump must be able to pause again.
            if destination != nil {paused.toggle()}
            else if paused {paused=false}
            return
        }
        if scrub != nil {
            paused=false
            commitSeek()
            return
        }
        toggle()
    }
    func beginScrub(){
        guard !busy,!closed,!ended,duration>1, panel==nil else{return}
        cancelResumeCheck();commitTask?.cancel();commitTask=nil;player.pause();buttons=false;selected=0
        if !paused {report("paused")}
        scrub=SeekGesture(position:position,manual:true)
        reveal()
    }
    func slide(_ dx:Double,_ velocity:Double,_ width:Double){
        guard var active=scrub,active.manual,!busy,!closed,!ended,panel==nil else{return}
        active.slide(points:dx,velocity:velocity,width:width,duration:duration)
        scrub=active
    }
    func cancelGesture(){
        commitTask?.cancel();commitTask=nil;scrub=nil
        hide?.cancel()
        if !paused && !closed && !ended && !busy {resumePlayback()}
    }
    func skip(right:Bool,held:Int){
        guard !busy,!closed,!ended,duration>1 else{return}
        commitTask?.cancel()
        if scrub==nil {cancelResumeCheck();player.pause()}
        var gesture=scrub ?? SeekGesture(position:position)
        gesture.step(right:right,duration:duration,forward:options.forward,backward:options.back,held:held)
        scrub=gesture;selected=1;reveal()
        guard !gesture.manual else{return}
        commitTask=Task{[weak self] in
            do {try await Task.sleep(nanoseconds:held==0 ? SeekGesture.tapWindow:SeekGesture.repeatWindow)}catch{return}
            guard !Task.isCancelled else{return}
            self?.commitSeek()
        }
    }
    func finishHold(_ direction:Direction,_ cancelled:Bool){
        guard let gesture=scrub,!gesture.manual,!busy,!closed,
              direction == .left || direction == .right,
              gesture.heldRight==(direction == .right) else{return}
        if cancelled {cancelGesture();buttons=false;selected=0;reveal()}
        else {commitSeek()}
    }
    func commitSeek(){
        guard let gesture=scrub,!busy,!closed else{return}
        commitTask?.cancel();commitTask=nil;scrub=nil
        let goal=gesture.target
        if abs(goal-position)<0.1 {cancelGesture();buttons=false;selected=0;reveal();return}
        seekTo(goal,quickSkip:!gesture.manual)
    }
    func move(_ d:Direction,held:Int=0){
        guard !closed else{return}
        if busy {
            // A player seek or a new playlist may take longer than the
            // gap between clicks. Accumulate one target, not a task per tap.
            guard let destination,!ended,duration>1,held==0,d == .left || d == .right else{return}
            var next=SeekGesture(position:queuedJump ?? destination)
            next.step(right:d == .right,duration:duration,forward:options.forward,backward:options.back,held:0)
            queuedJump=abs(next.target-destination)<0.1 ? nil:next.target
            return
        }
        resetCountdown()
        if tuningPanel != nil {tuningPanel?.move(d,held:held);return}
        if showingInfo {return}
        if panel != nil {panel?.move(d);return}
        if ended {
            if d == .left {selected=max(0,selected-1)}
            if d == .right {selected=min(endActions.count-1,selected+1)}
            return
        }
        if d == .up && held==0 && !controls, let marker,shortcut != nil {
            if marker.end>=duration-1,let next=nextEpisode {jump(next)}else{seekTo(marker.end)}
            return
        }
        if d == .up || d == .down {
            if held>0 {return}
            if d == .up && scrub?.manual==true {return}
            if d == .up {
                // Up from the button row focuses the live timeline without
                // stopping playback. A further Up explicitly starts a preview.
                if buttons && scrub==nil {buttons=false;selected=0;reveal()}
                else {beginScrub()}
                return
            }
            if scrub != nil {cancelGesture()}
            buttons=true;selected=0;reveal();return
        }
        if !controls || !buttons || scrub != nil {
            skip(right:d == .right,held:held);return
        }
        selected=min(actions.count-1,max(0,selected+(d == .left ? -1:1)))
        reveal()
    }
    var endActions:[String] {["Play again"]+(nextEpisode==nil ? []:["Next episode"])+(queue.count>1 ? ["Queue"]:[])}
    func select(){
        guard !closed else{return}
        if busy {
            // Never convert a click during initial loading into a jump.
            if destination != nil {playPause()}
            return
        }
        if var edit=tuningPanel {
            if edit.cursor==4 {
                edit.draft.audio=0;edit.draft.caption=0;tuningPanel=edit;return
            }
            tuningPanel=nil;applyTuning(edit.draft);return
        }
        if showingInfo {showingInfo=false;reveal();return}
        if let m=panel {panel=nil;if m.items.indices.contains(m.cursor){m.items[m.cursor].act()};if !busy && !closed {reveal()};return}
        resetCountdown()
        if ended {
            if selected==0 {toggle()}
            else if selected==1,let next=nextEpisode {jump(next)}
            else {queueMenu()}
            return
        }
        // Only explicit movement can create a seek. An untouched preview
        // is already frozen, so OK plays from the same frame.
        if scrub != nil || !controls || !buttons {playPause();return}
        reveal()
        switch selected {
        case 0:toggle()
        case 1:beginScrub()
        case 2:track(2)
        case 3:track(3)
        case 4:moreControls()
        case 5:if let next=nextEpisode {jump(next)}
        default:return
        }
    }
    func back(){
        if busy,queuedJump != nil {queuedJump=nil;return}
        if tuningPanel != nil {tuningPanel=nil;reveal()}
        else if showingInfo {showingInfo=false;reveal()}
        else if panel != nil {panel=nil;reveal()}
        else if countdown != nil {resetCountdown();selected=0}
        else if seek != nil {cancelGesture();buttons=false;selected=0;reveal()}
        else if controls && !ended {controls=false;buttons=false;selected=0}
        else{close()}
    }
}
