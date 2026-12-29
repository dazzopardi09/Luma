import SwiftUI
import AVKit

extension Catalog {
    func showTrailers(_ title:Title) {
        guard !restricted else{return}
        let directory=TrailerDirectory(api:api)
        run("Finding trailers") {
            let menu=try await directory.menu(title)
            try Task.checkCancellation()
            self.trailers=menu
        }
    }
    func chooseTrailer(_ menu:TrailerMenu,open:@escaping @MainActor (URL)async->Bool = {await Catalog.openYouTube($0)}) {
        guard menu.scan == nil else{trailers?.scan=nil;return}
        switch menu.rows[menu.cursor] {
        case .preview(let clip):
            navigationSound.stop()
            trailers=nil
            trailerPlayer=clip
        case .youtube(let link):launchTrailer(link.url,open)
        // A successful app launch does not mean the TV app performed a search.
        // Keep search in the panel. Only hand off an identified watch video.
        case .phoneSearch(let url):trailers?.scan=url
        }
    }
    private func launchTrailer(_ url:URL,_ open:@escaping @MainActor (URL)async->Bool) {
        run("Opening YouTube") {
            try Task.checkCancellation()
            let success=await open(url)
            try Task.checkCancellation()
            // Leave the original details/sources page selected when the user returns.
            if success { self.trailers=nil }
            else { self.trailers?.scan=url }
        }
    }
    static func openYouTube(_ url:URL) async -> Bool {
        guard TrailerDirectory.watchID(url) != nil else{return false}
        let app=UIApplication.shared
        if await app.open(url,options:[.universalLinksOnly:true]) {return true}
        guard !Task.isCancelled,UIApplication.shared.applicationState == .active,
              var parts=URLComponents(url:url,resolvingAgainstBaseURL:false) else{return false}
        parts.scheme="youtube"
        guard let deep=parts.url,app.canOpenURL(deep) else{return false}
        return await app.open(deep)
    }
    func finishTrailer(_ clip:TrailerClip,failed:Bool) {
        guard trailerPlayer?.id==clip.id else{return}
        trailerPlayer=nil
        if failed {error="This trailer couldn’t play. Open Trailers and try YouTube."}
    }
}

struct TrailerPanel:View {
    let menu:TrailerMenu
    var body:some View {
        ZStack {
            Color.black.opacity(0.83)
            VStack(alignment:.leading,spacing:24) {
                Label("TRAILERS",systemImage:"film").font(.system(size:22,weight:.bold)).tracking(2).foregroundStyle(Color.amber)
                Text(menu.title).font(.system(size:46,weight:.bold)).lineLimit(2).minimumScaleFactor(0.75)
                if let scan=menu.scan {
                    Text(menu.scanTerm == nil ? "Watch on your phone" : "Search YouTube on your phone").font(.system(size:31,weight:.semibold))
                    if let qr=WatchView.code(scan) {
                        Image(uiImage:qr).interpolation(.none).resizable().frame(width:336,height:336)
                            .padding(30).background(.white,in:RoundedRectangle(cornerRadius:16))
                    }
                    if let term=menu.scanTerm {
                        Text(term).font(.system(size:25,weight:.medium)).lineLimit(2).minimumScaleFactor(0.8)
                    }
                    Text(menu.scanTerm == nil ? "YouTube couldn’t open this trailer. Press Back for options." : "Scan with your camera to see results. Press Back to return.")
                        .font(.system(size:25)).foregroundStyle(.secondary)
                } else {
                    if menu.rows.count==1 {
                        Text("No verified trailer was found for this title.").font(.system(size:26))
                    }
                    ForEach(menu.rows.indices,id:\.self) { i in
                        let row=menu.rows[i],hot=i==menu.cursor
                        HStack(spacing:22) {
                            Image(systemName:row.icon).font(.system(size:32)).frame(width:45)
                            VStack(alignment:.leading,spacing:6) {
                                Text(row.name).font(.system(size:31,weight:.semibold))
                                Text(row.detail).font(.system(size:24)).opacity(0.84).lineLimit(1).minimumScaleFactor(0.76)
                            }
                            Spacer()
                            Image(systemName:"chevron.right").font(.system(size:21,weight:.bold))
                        }.padding(.horizontal,26).frame(height:112)
                         .background(hot ? Color.white:Color.white.opacity(0.09),in:RoundedRectangle(cornerRadius:18))
                         .foregroundStyle(hot ? Color.ink:Color.white)
                    }
                    if menu.rows.contains(where:{if case .youtube = $0 {return true};return false}) {
                        Text("YouTube opens separately. Return to Luma for this title.").font(.system(size:24)).foregroundStyle(.secondary)
                    }
                }
            }.frame(width:860,alignment:.leading).padding(52)
             .background(Color(red:0.1,green:0.12,blue:0.16),in:RoundedRectangle(cornerRadius:30))
        }.foregroundStyle(.white)
    }
}

// A trailer never creates a library Screening, reports a Plex timeline or starts a queue.
struct TrailerPlayer:UIViewControllerRepresentable {
    let clip:TrailerClip
    let finish:(Bool)->Void
    func makeCoordinator()->TrailerPlayback {TrailerPlayback()}
    func makeUIViewController(context:Context)->AVPlayerViewController {
        let vc=AVPlayerViewController()
        vc.allowsPictureInPicturePlayback=false
        vc.player=context.coordinator.player
        context.coordinator.start(clip,finish:finish)
        return vc
    }
    func updateUIViewController(_ vc:AVPlayerViewController,context:Context){}
    static func dismantleUIViewController(_ vc:AVPlayerViewController,coordinator:TrailerPlayback){
        coordinator.stop()
        vc.player=nil
    }
}
