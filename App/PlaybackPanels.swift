import SwiftUI

extension PlaybackTuning {
    var textSize:CGFloat {CGFloat(Self.sizes[size])}
    var textColour:Color {
        switch tone {
        case 1:return Color(white:0.74)
        case 2:return Color(red:1,green:0.88,blue:0.50)
        default:return .white
        }
    }
}

struct SyncView:View {
    let panel:TuningPanel
    var body:some View {
        ZStack {
            HStack(spacing:68) {
                VStack(alignment:.leading,spacing:16) {
                    Text("PLAYBACK").tracking(4).font(.system(size:20,weight:.bold)).foregroundStyle(Color.amber)
                    Text("Sync & subtitles").font(.system(size:49,weight:.bold)).padding(.bottom,8)
                    ForEach(panel.rows.indices,id:\.self){i in
                        let pair=panel.rows[i]
                        let active=i==panel.cursor
                        HStack {
                            Text(pair.0)
                            Spacer()
                            if i<4 {
                                if active {Image(systemName:"chevron.left")}
                                Text(pair.1).monospacedDigit().frame(minWidth:248)
                                if active {Image(systemName:"chevron.right")}
                            } else {
                                Image(systemName:i==4 ? "arrow.counterclockwise":"checkmark")
                            }
                        }.font(.system(size:29,weight:.semibold)).padding(.horizontal,24).frame(height:67)
                            .background(active ? Color.white:.white.opacity(0.07),in:RoundedRectangle(cornerRadius:15))
                            .foregroundStyle(active ? Color.ink:Color.white)
                    }
                    Text("← →  Adjust     ·     Select to apply     ·     Back to cancel")
                        .font(.system(size:24,weight:.medium)).foregroundStyle(.white.opacity(0.85)).padding(.top,14)
                }.frame(width:715)
                VStack(alignment:.leading,spacing:20) {
                    Text("Subtitle preview").font(.system(size:30,weight:.semibold))
                    Text("A little later…").font(.system(size:panel.draft.textSize,weight:.semibold))
                        .foregroundStyle(panel.draft.textColour).lineLimit(1).minimumScaleFactor(0.75)
                        .frame(width:520,height:145).background(.black,in:RoundedRectangle(cornerRadius:18))
                    Text("Timing is saved for this file. Audio changes briefly reload playback.").padding(.top,14)
                    Text("Size and colour apply to text subtitles across your library.").foregroundStyle(.white.opacity(0.76))
                }.font(.system(size:27)).lineSpacing(5).frame(width:520)
            }.padding(36).background(Color.ink,in:RoundedRectangle(cornerRadius:32))
        }
    }
}

struct PlaybackInfo:View {
    @ObservedObject var session:Screening
    @State private var signal="Checking receiver…"
    var body:some View {
        let t=session.visibleEpisode(session.title)
        ZStack {
            VStack(alignment:.leading,spacing:14) {
                HStack{
                    Text("NOW PLAYING").tracking(4).foregroundStyle(Color.amber)
                    Spacer()
                    Text("From "+session.api.server.name).lineLimit(1).foregroundStyle(.white.opacity(0.75))
                }.font(.system(size:24,weight:.semibold))
                Text(t.display).font(.system(size:50,weight:.bold)).lineLimit(1).minimumScaleFactor(0.65)
                if !t.caption.isEmpty {Text(t.caption).font(.system(size:31,weight:.medium)).foregroundStyle(Color.amber).lineLimit(1)}
                if !t.summary.isEmpty {Text(t.summary).lineSpacing(6).lineLimit(3).frame(maxWidth:.infinity,alignment:.leading)}
                Divider()
                row("film",session.info.file?.quality ?? "Original file")
                row("speaker.wave.2",session.path.isEmpty ? session.info.audio?.label ?? "Automatic":session.path)
                if HandoffRoom.saved(for:session.api.server) != nil {row("hifispeaker.2","Denon input    "+signal)}
                row("captions.bubble",session.info.subtitle?.label ?? "Subtitles off")
                if let next=session.nextEpisode {row("forward.end.fill","Up next    "+next.badge+"   "+session.visibleEpisode(next).name)}
                Text("Back to playback").font(.system(size:24)).foregroundStyle(.white.opacity(0.75))
            }.font(.system(size:28)).frame(width:1200,alignment:.leading)
                .padding(40).background(Color.ink,in:RoundedRectangle(cornerRadius:32))
        }.task(id:t.id){
            signal="Checking receiver…"
            guard let room=HandoffRoom.saved(for:session.api.server) else{return}
            let io=HandoffNetwork(api:session.api,room:room)
            while !Task.isCancelled {
                let reading=try? await io.liveSignal()
                guard !Task.isCancelled else{return}
                signal=reading ?? "Unavailable on this input"
                do{try await Task.sleep(nanoseconds:4_000_000_000)}catch{return}
            }
        }
    }
    func row(_ icon:String,_ text:String)->some View {
        HStack(spacing:17){
            Image(systemName:icon).frame(width:38).foregroundStyle(Color.amber)
            Text(text).lineLimit(1).minimumScaleFactor(0.76)
        }
    }
}
