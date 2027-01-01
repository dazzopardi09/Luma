import SwiftUI
import UIKit
import CoreImage

final class ImagePool:@unchecked Sendable {
    static let shared=ImagePool()
    let cache=NSCache<NSString,UIImage>()
    init(){cache.totalCostLimit=72*1024*1024;cache.countLimit=120}
    func warm(_ t:Title,api:PlexAPI)async{
        guard !t.poster.isEmpty else{return}
        let ref=api.server.scope+(t.online ? ".web.":".local.")+t.poster+".small"
        _=await get(ref,api:api,art:t.poster,wide:false,still:false,online:t.online)
    }
    func get(_ key:String,api:PlexAPI,art:String,wide:Bool,still:Bool,online:Bool) async ->UIImage? {
        if let hit=cache.object(forKey:key as NSString){return hit}
        let image:UIImage
        if online {
            guard let url=Discover.artwork(art,wide:wide),
                  let (data,reply)=try? await PlexAPI.session.data(from:url),
                  (reply as? HTTPURLResponse)?.statusCode==200,reply.mimeType?.hasPrefix("image/")==true,
                  data.count<=12_000_000,!Task.isCancelled,
                  let src=CGImageSourceCreateWithData(data as CFData,nil),
                  let thumb=CGImageSourceCreateThumbnailAtIndex(src,0,[
                    kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:wide ? 1440:650,
                    kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceShouldCacheImmediately:true
                  ] as CFDictionary) else{return nil}
            image=UIImage(cgImage:thumb)
        }else{
            guard let data=try? await api.image(art,width:wide ? 1440:still ? 480:400,height:wide ? 810:still ? 270:600),!Task.isCancelled,
                  let img=UIImage(data:data),let ready=await img.byPreparingForDisplay(),!Task.isCancelled else{return nil}
            image=ready
        }
        cache.setObject(image,forKey:key as NSString,cost:Int(image.size.width*image.size.height)*4);return image
    }
}
struct Artwork:View {
    let api:PlexAPI,key:String
    var wide=false
    var still=false
    var online=false
    var revision=0
    var fullCover=false
    var fallbackArt=""
    var unavailable:((String)->Void)?=nil
    @State private var loaded:(String,UIImage)?
    var body:some View {
        let ref=api.server.scope+(online ? ".web.":".local.")+key+(wide ? ".large":still ? ".still":".small")+(revision>0 ? ".revision"+String(revision):"")
        let request=ref+(fullCover ? "|cover":"")+"|"+fallbackArt
        GeometryReader{box in
            ZStack{
                if !wide {
                    Color.white.opacity(0.07)
                    Image(systemName:"film").foregroundStyle(.white.opacity(0.18))
                }
                if let loaded,loaded.0==request {
                    let image=Image(uiImage:loaded.1).resizable()
                    if wide && (fullCover || !fallbackArt.isEmpty) && loaded.1.size.height > loaded.1.size.width {
                        // Home has room for the whole poster above the first shelf.
                        // Fill the edges with its colours without cropping the title.
                        image.scaledToFill().frame(width:box.size.width,height:box.size.height)
                            .clipped().blur(radius:54,opaque:true).brightness(-0.24)
                        image.scaledToFit().frame(width:258,height:387)
                            .clipShape(RoundedRectangle(cornerRadius:14))
                            .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(Color.white.opacity(0.2)))
                            .shadow(color:.black.opacity(0.62),radius:22,y:9)
                            .position(x:box.size.width*0.58,y:box.size.height*0.51)
                    }else if (fullCover || still) && box.size.width>box.size.height && loaded.1.size.height > loaded.1.size.width {
                        image.scaledToFill().frame(width:box.size.width,height:box.size.height)
                            .clipped().blur(radius:16,opaque:true).brightness(-0.20)
                        image.scaledToFit().frame(width:box.size.width,height:max(0,box.size.height-14))
                            .padding(.bottom,14)
                            .shadow(color:.black.opacity(0.40),radius:8)
                    }else{
                        image.scaledToFill().frame(width:box.size.width,height:box.size.height).clipped()
                    }
                }
            }.frame(width:box.size.width,height:box.size.height)
        }.task(id:request){
            if wide {try? await Task.sleep(nanoseconds:160_000_000)}
            guard !Task.isCancelled else{return}
            if !key.isEmpty,let image=await ImagePool.shared.get(ref,api:api,art:key,wide:wide && !fullCover,still:still,online:online),!Task.isCancelled {
                loaded=(request,image)
            }else if !Task.isCancelled,!fallbackArt.isEmpty,fallbackArt != key,
                     let backup=await ImagePool.shared.get(request,api:api,art:fallbackArt,wide:false,still:fullCover,online:online),!Task.isCancelled {
                loaded=(request,backup)
            }else if !Task.isCancelled {unavailable?(key)}
        }
    }
}
struct RemoteStyle:ButtonStyle {
    func makeBody(configuration:Configuration)->some View {configuration.label}
}
struct RemoteSurface<Content:View>:View {
    var back:(()->Void)?
    let move:(Direction)->Void,select:()->Void,play:()->Void
    var allowHold=true
    var menuAction:(()->Void)?=nil
    var repeatMove:((Direction,Int)->Void)?
    var slide:((Double,Double,Double)->Void)?
    var holdEnded:((Direction,Bool)->Void)?=nil
    @Environment(\.scenePhase) private var phase
    @StateObject private var holds=RemoteHold()
    @ViewBuilder let content:()->Content
    var body:some View{
        GeometryReader {geo in
            let surface=Button(action:{if holds.canSelect {select()}}){
                content().frame(width:1920,height:1080).contentShape(Rectangle())
                    .scaleEffect(min(geo.size.width/1920,geo.size.height/1080))
                    .frame(width:geo.size.width,height:geo.size.height)
            }.buttonStyle(RemoteStyle()).onMoveCommand{d in
                guard holds.singleAllowed else{return}
                let direction:Direction
                switch d {case .up:direction = .up;case .down:direction = .down;case .left:direction = .left;case .right:direction = .right;default:return}
                // SwiftUI can send a move just before UIKit begins the same pan.
                // Let the recognizer claim it before applying a five-second tap.
                if slide != nil && (direction == .left || direction == .right) {
                    DispatchQueue.main.async { [weak holds,move] in
                        guard let holds,holds.slide != nil,holds.singleAllowed else{return}
                        move(direction)
                    }
                } else {move(direction)}
            }
            // Omit the handler entirely at the root. A disabled command can
            // consume Menu instead of passing it up to the tvOS Home Screen.
            // Keep the window gestures on one stable parent. A transparent
            // Group can replace its anchor when Back passes through to tvOS,
            // leaving the next hold to be delivered as a single tap.
            ZStack {
                if let back {surface.onExitCommand {
                    if holdEnded != nil {holds.stop()}
                    back()
                }}
                else {surface}
            }.onPlayPauseCommand(perform:play)
            .background(HoldAttachment(handler:holds,enabled:allowHold && phase == .active,step:{direction,repeatIndex in
                if let repeatMove {repeatMove(direction,repeatIndex)}else{move(direction)}
            },slide:slide,options:menuAction,holdEnded:holdEnded))
        }.ignoresSafeArea()
    }
}
struct MenuView:View {
    let menu:SheetMenu
    var playback=false
    var body:some View{
        if let group=menu.currentGroup {
            ZStack {
                Color.black.opacity(0.74)
                SettingsPanel(menu:menu,group:group)
            }
        }else if let prompt=menu.advisorPrompt {
            ZStack {
                Color.ink.ignoresSafeArea()
                HStack(spacing:88) {
                    VStack(alignment:.leading,spacing:22) {
                        Text("Ask Claude or Codex").font(.system(size:46,weight:.bold))
                        Text("Scan to copy the text. Review it, then paste into your own chat. Choose its suggestion on the right.").font(.system(size:26)).lineSpacing(4)
                        if let image=Self.code(prompt) {
                            Image(decorative:image,scale:1).interpolation(.none).resizable().scaledToFit()
                                .frame(width:440,height:440).padding(34).background(.white,in:RoundedRectangle(cornerRadius:19))
                        }else {Text("Take a photo of this screen to share your choices.")}
                        Text("Only the genres and numbered shortlist are in the code. Luma sends nothing automatically.").font(.system(size:23)).foregroundStyle(.secondary)
                    }.frame(width:610,alignment:.leading)
                    choices
                }
            }.foregroundStyle(.white)
        }else{
            ZStack {if !playback {Color.black.opacity(0.72)};choices}
        }
    }
    static func code(_ prompt:String)->CGImage? {
        guard let filter=CIFilter(name:"CIQRCodeGenerator") else{return nil}
        filter.setValue(Data(prompt.utf8),forKey:"inputMessage")
        filter.setValue("M",forKey:"inputCorrectionLevel")
        guard let image=filter.outputImage else{return nil}
        let scaled=image.transformed(by:CGAffineTransform(scaleX:5,y:5))
        return CIContext().createCGImage(scaled,from:scaled.extent)
    }
    var choices:some View{
        let limit=playback ? 7:(menu.note==nil ? 9:7)
        let lo=max(0,min(menu.cursor-limit/2,menu.items.count-limit))
        return ZStack{
            VStack(alignment:.leading,spacing:11){
                HStack{Text(menu.title).font(.system(size:42,weight:.bold)).lineLimit(2).minimumScaleFactor(0.68);Spacer()
                    if !menu.isIndex && menu.items.count>limit {Text("\(menu.cursor+1) / \(menu.items.count)").font(.system(size:25)).foregroundStyle(.secondary)}
                }.padding(.bottom,22)
                if menu.isIndex {
                    let width=SheetMenu.width
                    let top=max(0,min(menu.cursor/width-2,(menu.items.count-1)/width-4))
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:12),count:width),spacing:12){
                        ForEach(top*width..<min((top+5)*width,menu.items.count),id:\.self){i in
                            Text(menu.items[i].name).font(.system(size:35,weight:.semibold))
                                .frame(maxWidth:.infinity).frame(height:76)
                                .foregroundStyle(menu.cursor==i ? Color.ink:Color.white)
                                .background(menu.cursor==i ? Color.white:Color.white.opacity(0.08),in:RoundedRectangle(cornerRadius:14))
                        }
                    }
                    Text(menu.indexTitles[menu.cursor]).font(.system(size:27,weight:.semibold)).foregroundStyle(Color.amber)
                        .lineLimit(1).padding(.top,19)
                }else{
                if let note=menu.note {Text(note).font(.system(size:27)).lineSpacing(6).foregroundStyle(.white.opacity(0.82)).fixedSize(horizontal:false,vertical:true)}
                ForEach(lo..<min(lo+limit,menu.items.count),id:\.self){i in
                    HStack(spacing:22){
                        Image(systemName:menu.items[i].icon).frame(width:39)
                        Text(menu.items[i].name).lineLimit(1).minimumScaleFactor(0.66)
                        Spacer()
                    }.font(.system(size:29,weight:.medium)).padding(.horizontal,20).frame(height:67)
                        .background(menu.cursor==i ? Color.white:Color.clear,in:RoundedRectangle(cornerRadius:14))
                        .foregroundStyle(menu.cursor==i ? Color.ink:Color.white)
                }
                }
            }.frame(width:810).padding(44).background(Color(red:0.1,green:0.12,blue:0.16),in:RoundedRectangle(cornerRadius:28))
        }.foregroundStyle(.white)
    }
}
// A full page for "More like this". The focused match shows its artwork and
// synopsis above one row of posters, so nobody has to choose from names alone.
struct SimilarView:View {
    let menu:SheetMenu
    let api:PlexAPI
    var revisions=[String:Int]()
    static let posterWidth:CGFloat=220
    static let gap:CGFloat=29
    private var selected:Title? {menu.titles.indices.contains(menu.cursor) ? menu.titles[menu.cursor]:nil}
    var body:some View {
        ZStack(alignment:.topLeading) {
            Color.ink
            if let t=selected {
                Artwork(api:api,key:t.art,wide:true,online:t.online)
                    .frame(width:1216,height:684)
                    .overlay(LinearGradient(stops:[.init(color:.ink,location:0),.init(color:.ink.opacity(0.75),location:0.14),.init(color:.clear,location:0.50)],startPoint:.leading,endPoint:.trailing))
                    .overlay(LinearGradient(stops:[.init(color:.clear,location:0.45),.init(color:.ink,location:0.99)],startPoint:.top,endPoint:.bottom))
                    .offset(x:704)
                description(t).offset(x:90,y:150)
            }
            VStack(alignment:.leading,spacing:6) {
                Text(menu.title).font(.system(size:38,weight:.bold)).lineLimit(1).minimumScaleFactor(0.7)
                if let note=menu.note {
                    Text(note).font(.system(size:24,weight:.medium)).foregroundStyle(.white.opacity(0.76))
                }
            }.shadow(color:.black.opacity(0.6),radius:5,y:2)
                .frame(width:1100,alignment:.leading).offset(x:90,y:48)
            HStack(alignment:.top,spacing:Self.gap) {
                ForEach(menu.titles.indices,id:\.self) {i in poster(menu.titles[i],hot:i==menu.cursor)}
            }.offset(x:90,y:624)
        }.frame(width:1920,height:1080,alignment:.topLeading).foregroundStyle(.white)
    }
    private func description(_ t:Title)->some View {
        VStack(alignment:.leading,spacing:16) {
            Text(t.display).font(.system(size:62,weight:.heavy)).lineLimit(2).minimumScaleFactor(0.6)
            Text(menu.facts(t)).font(.system(size:27,weight:.semibold)).foregroundStyle(Color.amber)
                .lineLimit(1).minimumScaleFactor(0.76)
            Text(t.summary.isEmpty ? "Plex has no description for this title.":t.summary)
                .font(.system(size:28)).lineSpacing(5).lineLimit(6).foregroundStyle(.white.opacity(0.88))
        }.shadow(color:.black.opacity(0.55),radius:5,y:2)
            .frame(width:900,height:440,alignment:.topLeading)
    }
    private func poster(_ t:Title,hot:Bool)->some View {
        VStack(alignment:.leading,spacing:14) {
            Artwork(api:api,key:t.libraryPoster,online:t.online,revision:revisions[t.id] ?? 0,fullCover:true,fallbackArt:t.art)
                .frame(width:Self.posterWidth,height:Self.posterWidth*1.5)
                .clipShape(RoundedRectangle(cornerRadius:14))
                .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(.white.opacity(0.10)))
                .overlay(RoundedRectangle(cornerRadius:19).inset(by:-5).stroke(hot ? Color.white:.clear,lineWidth:5))
            Text(t.display).font(.system(size:25,weight:hot ? .bold:.medium))
                .foregroundStyle(hot ? Color.amber:Color.white.opacity(0.88))
                .lineLimit(2).minimumScaleFactor(0.84)
        }.frame(width:Self.posterWidth,alignment:.leading)
    }
}
private struct SettingsPanel:View {
    let menu:SheetMenu
    let group:SettingsGroup
    var body:some View {
        VStack(alignment:.leading,spacing:26) {
            HStack(alignment:.firstTextBaseline) {
                Text("Settings").font(.system(size:46,weight:.bold))
                Spacer()
                if let build=menu.settingsBuild {
                    Text("Luma "+build).font(.system(size:25,weight:.medium)).foregroundStyle(.white.opacity(0.72))
                }
            }
            Divider().overlay(.white.opacity(0.13))
            HStack(alignment:.top,spacing:32) {
                VStack(spacing:8) {
                    ForEach(menu.groups.indices,id:\.self) {i in
                        groupLabel(menu.groups[i],active:i==menu.groupIndex)
                    }
                }.frame(width:385)
                Divider().overlay(.white.opacity(0.13))
                VStack(spacing:8) {
                    ForEach(group.rows,id:\.self) {i in
                        row(menu.items[i],focused:!menu.onGroups && menu.cursor==i)
                    }
                }.frame(width:773)
            }.frame(height:448,alignment:.top)
            Label(menu.onGroups ? "Choose a setting":"Jump to a group",
                  systemImage:menu.onGroups ? "arrow.right.circle":"arrow.left.circle")
                .font(.system(size:25,weight:.medium)).foregroundStyle(.white.opacity(0.75))
        }
        .frame(width:1224)
        .padding(.horizontal,48).padding(.vertical,40)
        .foregroundStyle(.white)
        .background(Color(red:0.085,green:0.105,blue:0.14),in:RoundedRectangle(cornerRadius:32))
    }
    private func groupLabel(_ section:SettingsGroup,active:Bool)->some View {
        let focused=menu.onGroups && active
        return HStack(spacing:16) {
            Image(systemName:section.icon).frame(width:36)
            Text(section.name).lineLimit(1).minimumScaleFactor(0.85)
            Spacer(minLength:0)
        }
        .font(.system(size:29,weight:.semibold))
        .padding(.horizontal,18).frame(height:68)
        .foregroundStyle(focused ? Color.ink:(active ? Color.amber:Color.white.opacity(0.8)))
        .background(focused ? Color.white:(active ? Color.amber.opacity(0.12):Color.clear),
                    in:RoundedRectangle(cornerRadius:15))
    }
    private func row(_ entry:Choice,focused:Bool)->some View {
        HStack(spacing:18) {
            Image(systemName:entry.icon).frame(width:38)
            Text(entry.name).lineLimit(1).minimumScaleFactor(0.78)
            Spacer(minLength:0)
            if let value=entry.value {
                Text(value).foregroundStyle(focused ? Color.ink.opacity(0.77):Color.amber)
                    .font(.system(size:27,weight:.semibold)).lineLimit(1)
            }
        }
        .font(.system(size:29,weight:.medium))
        .padding(.horizontal,20).frame(height:68)
        .foregroundStyle(focused ? Color.ink:Color.white)
        .background(focused ? Color.white:Color.clear,in:RoundedRectangle(cornerRadius:15))
    }
}

private struct ClaudeKeyEntry:View {
    let owner:String
    @ObservedObject var model:Catalog
    @State private var value=""
    @State private var warning=""
    @Environment(\.scenePhase) private var phase
    private func cancel(){value="";model.claudeSetup=nil}
    private func save(){
        do{try model.storeClaude(value,owner:owner);value=""}
        catch {value="";warning=(error as? ClaudeError)?.message ?? PlanError.storage.message}
    }
    var body:some View {
        ZStack {
            Color.ink.ignoresSafeArea()
            VStack(alignment:.leading,spacing:30){
                Brand()
                Text("Connect Claude").font(.system(size:55,weight:.bold))
                Text("Create a developer API key in Claude Console. Enter it here once using the Apple TV keyboard. Keep passwords and sign-in codes out of this field.")
                SecureField("Claude API key",text:$value)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Text("The key stays in Keychain on this Apple TV and goes only to Anthropic when you ask Claude. Anyone using this profile can make requests. API charges may apply.")
                    .foregroundStyle(.secondary)
                if !warning.isEmpty {Text(warning).foregroundStyle(Color.amber)}
                HStack(spacing:38){
                    Button("Save key",action:save).disabled(value.isEmpty)
                    Button("Cancel",action:cancel)
                }
            }.font(.system(size:29)).frame(width:1160)
        }.onExitCommand(perform:cancel)
         .onChange(of:phase){_,current in if current == .background {cancel()}}
         .onDisappear{value=""}
    }
}
struct SearchBox:View {
    @Environment(\.dismiss) var dismiss
    @State var query:String
    var streaming=false
    var collection=false
    var matching=false
    let submit:(String)->Void
    @FocusState var focused:Bool
    var body:some View {
        ZStack{
            Color.ink.ignoresSafeArea()
            VStack(alignment:.leading,spacing:42){
                Brand()
                Text(matching ? "Search Plex for a movie match":collection ? "Name your collection":streaming ? "Search your libraries and streaming":"Search your libraries").font(.system(size:58,weight:.bold))
                if streaming {Text("Search terms go to your server and Plex Discover.").font(.system(size:27)).foregroundStyle(.secondary)}
                TextField(matching ? "Movie title":collection ? "Collection name":"Movie, series, episode or year",text:$query).focused($focused).onSubmit{submit(query)}
                HStack {
                    Button(collection ? "Create":"Search"){submit(query)}.disabled(query.trimmingCharacters(in:.whitespaces).isEmpty)
                    Button("Cancel"){dismiss()}
                }
            }.frame(width:1100)
        }.onAppear{focused=true}
    }
}
struct Cinema:View {
    @StateObject var model:Catalog
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.scenePhase) var phase
    @State var loaded=false
    let chooseProfile:(PlexServer)->Void
    let welcome:Bool
    init(server:PlexServer,welcome:Bool=false,chooseProfile:@escaping (PlexServer)->Void,disconnect:@escaping ()->Void,files:@escaping ()->Void){
        self.welcome=welcome;self.chooseProfile=chooseProfile
        _model=StateObject(wrappedValue:Catalog(server,disconnect,files))
    }
    var body:some View{
        RemoteSurface(back:model.canExit ? nil:{model.back()},move:model.move,select:{model.select()},play:{model.select(quick:true)},allowHold:model.claudeSetup==nil && !model.homeInputActive && !model.editingMatch && model.repair?.confirming != true && model.sportsCode==nil && model.sportPlayer==nil && !model.keyboard && model.play==nil && model.trailerPlayer==nil && model.pending==nil && model.error==nil && !model.naming && !model.switching,menuAction:holdAction){
            ZStack{
                Color.ink
                if let d=model.detail {
                    DetailBackdrop(api:model.api,title:model.safe(d.title),soft:model.soft)
                    TitlePage(model:model,scene:LibraryShelves.visible(d,model.spoilers))
                }else{
                    if let ask=model.ask {AskView(flow:ask,api:model.api,services:model.preferred)}
                    else if model.isHome {spotlight}
                    else if model.tabbed {libraryPage}
                    else if model.isSports {SportsPage(model:model)}
                    else {
                        backdrop
                        page.offset(x:75)
                    }
                    if model.ask==nil {navigationOverlay}
                }
                if let provider=model.sportsCode {SportScan(provider:provider)}
                if let message=model.feedback,!model.isSports {
                    VStack{Spacer();Text(message).font(.system(size:25,weight:.semibold)).padding(.vertical,17).padding(.horizontal,30)
                        .background(Color.ink,in:Capsule()).overlay(Capsule().stroke(Color.amber,lineWidth:2)).padding(.bottom,55)}
                }
                if let editor=model.sidebarEditor {SidebarEditorView(editor:editor)}
                if let w=model.watch {WatchView(watch:w,api:model.api,sections:model.sections,listed:model.personal.contains(w.title))}
                if let panel=model.panel {
                    if panel.isPosters {SimilarView(menu:panel,api:model.api,revisions:model.artworkRevision)}
                    else {MenuView(menu:panel)}
                }
                if let sheet=model.synopsis {SynopsisView(content:sheet,api:model.api)}
                if let menu=model.trailers {TrailerPanel(menu:menu)}
                if let menu=model.repair {RepairView(menu:menu,api:model.api)}
                if let note=model.pending ?? model.error {
                    ZStack{
                        Color.black.opacity(0.65)
                        VStack(spacing:28){
                            if model.pending != nil{ProgressView()}
                            Text(note).font(.system(size:34,weight:.semibold)).multilineTextAlignment(.center)
                            Text((model.savingWatch || model.savingRepair || model.savingRecording) ? "Waiting for Plex to confirm" : model.sentToPlayer ? "Back ends automatic return only" : (model.pending != nil ? "Back to cancel":"Select to return")).foregroundStyle(Color.amber).font(.system(size:25))
                        }.frame(width:740).padding(54).background(Color.ink,in:RoundedRectangle(cornerRadius:28))
                    }
                }
            }.foregroundStyle(.white).accessibilityElement(children:.ignore).accessibilityLabel(accessibilityName)
                .accessibilityHint(Text(verbatim:model.posterSummary ?? ""))
        }
        .disabled(model.homeInputActive)
        .overlay {
            // A real text field must be the sole focus target for tvOS
            // dictation. Never nest it inside the remote's catch-all button.
            if model.homeInputActive,let picker=model.homePicker {
                GeometryReader {geo in
                    ZStack(alignment:.topLeading) {
                        Color.clear.allowsHitTesting(false)
                        HomeVoiceControl(model:model,picker:picker)
                            .frame(width:1315,height:72).offset(x:505,y:122)
                    }
                    .frame(width:1920,height:1080)
                    .scaleEffect(min(geo.size.width/1920,geo.size.height/1080))
                    .frame(width:geo.size.width,height:geo.size.height)
                }.ignoresSafeArea()
            }
        }
        .task(id:model.markerQuery){ [query=model.markerQuery] in await model.loadListingMarkers(query) }
        .onAppear{if !loaded{loaded=true;model.home(welcome:welcome);model.checkVersion()
            #if LUMA_REVIEW
            Task{await Review.inspect(model)}
            #endif
        }}
        .onChange(of:phase){_,p in
            if p != .active {model.navigationSound.stop();model.leaveUpdates();model.versionNotice=nil;model.leftApp()}
            else if loaded && !model.switching {model.resumedApp();model.checkVersion()}
        }
        .task {
            while !Task.isCancelled {
                do {try await Task.sleep(for:.seconds(15))}catch{return}
                if phase == .active && model.play==nil && model.pending==nil && model.trailerPlayer==nil && model.sportPlayer==nil {
                    model.syncList()
                }
            }
        }
        .onChange(of:model.screen.selected?.id){_,_ in model.prefetch()}
        .onDisappear {model.pauseWarmup();model.leaveUpdates()}
        .task(id:model.versionNotice) {
            guard let version=model.versionNotice else{return}
            for _ in 0..<40 {
                if model.pending==nil {break}
                do {try await Task.sleep(for:.milliseconds(250))}catch{return}
            }
            guard !Task.isCancelled,phase == .active,model.posterReady,model.isHome,!model.restricted else{return}
            if !model.browsedSinceLaunch && !welcome {
                model.versionNotice=nil
                model.versionMenu()
                model.panel?.cursor=1 // Later is safe if a click was already on its way.
            } else {model.showFeedback("Luma "+String(version)+" available · Settings → Profile & AI → Software updates")}
        }
        .fullScreenCover(isPresented:$model.settingUpRoom,onDismiss:{model.setup()}){RoomSetup(model:model)}
        .fullScreenCover(item:$model.claudeSetup){setup in ClaudeKeyEntry(owner:setup.id,model:model)}
        .fullScreenCover(isPresented:$model.editingMatch){SearchBox(query:model.repair?.query ?? "",matching:true,submit:model.searchMatch)}
        .fullScreenCover(isPresented:$model.naming){SearchBox(query:"",collection:true,submit:model.createGroup)}
        .fullScreenCover(isPresented:$model.switching){FamilyPicker(server:model.api.server,sections:model.sections,manage:model.managePeople,choose:chooseProfile)}
        .fullScreenCover(isPresented:$model.keyboard){
            if let ask=model.ask {
                AskField(words:ask.words,source:ask.request.service,services:model.preferred){model.submitAsk($0,words:$1)}
            }else{
                SearchBox(query:model.isStreaming ? model.screen.query:model.originalSearch,streaming:model.isStreaming,submit:model.search)
            }
        }
        .fullScreenCover(item:$model.trailerPlayer){clip in
            TrailerPlayer(clip:clip){failed in model.finishTrailer(clip,failed:failed)}.ignoresSafeArea()
        }
        .fullScreenCover(item:$model.sportPlayer){channel in
            LiveSportPlayer(channel:channel,api:model.api){failed in
                model.sportPlayer=nil
                if failed {model.error="This channel couldn’t start or stopped streaming. Try again or choose another channel."}
            }.ignoresSafeArea()
        }
        .fullScreenCover(item:$model.play){session in Theatre(session:session).interactiveDismissDisabled()}
    }
    private var holdAction:(()->Void)? {
        if model.canEditSidebar {return {model.editSidebar()}}
        if model.canSaveSport {return {model.saveSport()}}
        if model.canHoldEpisode {return {model.episodeOptions()}}
        if model.posterReady {return {model.quickMenu()}}
        return nil
    }
    var accessibilityName:String {
        if let text=model.pending ?? model.error{return text}
        if let editor=model.sidebarEditor {return editor.announcement}
        if let repair=model.repair {return repair.selection}
        if let provider=model.sportsCode {return "Scan to open "+provider.title+" on your phone. Back to Sports."}
        if let sheet=model.synopsis {return FocusLabels.about(sheet)}
        if let menu=model.trailers {return menu.selection}
        if let w=model.watch {return w.selection}
        if let m=model.panel {return FocusLabels.menu(m)}
        if let n=model.side,model.entries.indices.contains(n){return model.entries[n].label}
        if let d=model.detail {
            if d.line==3, let e=d.focusedEpisode, d.title.type=="show" {
                return e.badge+" "+d.episodeTools(inList:model.personal.contains(e))[d.episodeAction].0
            }
            if d.line==3 {
                let value=FocusLabels.setting(d,d.setting)
                return value.name+", "+value.value
            }
            if d.line==2{return d.focusedEpisode.map{model.marker($0).announced(FocusLabels.card(model.safe($0)))} ?? "Episodes"}
            if d.line==1 && d.seasons.indices.contains(d.season){return model.marker(d.seasons[d.season]).announced(d.seasons[d.season].name)}
            let names=model.actions(d)
            let choice=names.indices.contains(d.action) ? names[d.action]:names.first ?? ""
            return FocusLabels.card(model.safe(d.title))+", "+choice
        }
        if model.usingLetters {return "Jump to "+(model.screen.selectedLetter ?? "")+", Select to browse, Back to cancel"}
        if model.isSports {return model.sports.selection}
        if let ask=model.ask {
            let options=ask.options(model.preferred)
            return ask.heading+", "+(options.indices.contains(ask.cursor) ? options[ask.cursor]:"")
        }
        if model.isHome,model.toolbar,let picker=model.homePicker {
            return (picker.mood?.rawValue ?? "Home options")+". "+picker.hint
        }
        if model.isSearch && model.toolbar {return model.askFocused ? "Ask Luma":model.screen.query.isEmpty && !model.restricted ? "Search by title":"Search and filter"}
        if model.toolbar,model.tabbed {
            let action=model.isStreaming ? "Search and services":model.isRecommended ? "Pick settings":"Sort and filter"
            guard model.folderTabs.indices.contains(model.folderCursor) else{return action}
            let label=model.folderTabs[model.folderCursor].label
            return model.isStreaming ? label:label+", Up for "+action
        }
        return model.toolbar ? "Options":model.screen.selected.map{model.marker($0).announced(FocusLabels.card(model.safe($0)))} ?? "Home"
    }
    @ViewBuilder var backdrop:some View{
        if !model.soft,let t=model.screen.selected {
            ZStack(alignment:.topTrailing){
                Artwork(api:model.api,key:model.safe(t).art,wide:true,online:t.online).frame(width:1550,height:872).opacity(0.60)
                LinearGradient(stops:[.init(color:.ink,location:0),.init(color:.ink,location:0.21),.init(color:.ink.opacity(0.65),location:0.50),.init(color:.ink.opacity(0.04),location:0.85)],startPoint:.leading,endPoint:.trailing)
                LinearGradient(stops:[.init(color:.ink.opacity(0.52),location:0),.init(color:.clear,location:0.22),.init(color:.ink.opacity(0.27),location:0.4),.init(color:.ink.opacity(0.91),location:0.68),.init(color:Color.ink,location:0.79)],startPoint:.top,endPoint:.bottom)
            }.frame(width:1920,height:1080)
        }
    }
    var page:some View {
        let b=model.screen
        let on=model.side==nil && !model.toolbar
        return VStack(alignment:.leading,spacing:0){
            HStack{
                Text(b.heading).font(.system(size:44,weight:.bold))
                if model.isSearch,!b.query.isEmpty{Text("“"+b.query+"”").lineLimit(1).foregroundStyle(.secondary)}
                Spacer()
                if model.isSearch && !b.streamNotice.isEmpty && !b.rails.isEmpty {Text(b.streamNotice).font(.system(size:23,weight:.semibold)).lineLimit(1).foregroundStyle(Color.amber)}
                if model.isHome && model.posterReady {Text("Hold Select for options").font(.system(size:22,weight:.medium)).foregroundStyle(.white).padding(.horizontal,18).padding(.vertical,10).background(.black.opacity(0.58),in:Capsule()).padding(.trailing,16)}
                if model.isSearch && !model.restricted {
                    pill(b.query.isEmpty ? "Search by title":"Search & filter",icon:"magnifyingglass",hot:model.toolbar && model.side==nil && !model.askFocused).fixedSize()
                    pill("Ask Luma",icon:"sparkles",hot:model.toolbar && model.side==nil && model.askFocused).fixedSize()
                }else if model.collections {pill("Edit collection",icon:"square.stack",hot:model.toolbar && model.side==nil)}else {pill(model.isSearch ? "Search & filter":model.isHome || model.isList ? "Options":(b.filter==0 ? "Jump, sort & filter":["All","Unwatched","Watched","In progress"][min(3,max(0,b.filter))]+"  ·  Filters"),icon:model.isSearch ? "magnifyingglass":"slider.horizontal.3",hot:model.toolbar && model.side==nil)}
            }.frame(height:68).padding(.bottom,20)
            if let raw=b.selected {
                let selected=model.safe(raw)
                if !b.isGrid {
                    VStack(alignment:.leading,spacing:9){
                        Text(selected.display).font(.system(size:61,weight:.bold)).lineLimit(1).minimumScaleFactor(0.65)
                        Text(selected.caption).foregroundStyle(Color.amber).font(.system(size:27,weight:.medium)).lineLimit(1)
                        Text(selected.online && selected.summary.isEmpty ? "Select to check your library and Australian streaming services.":selected.summary).font(.system(size:26)).lineLimit(2).foregroundStyle(.white.opacity(0.78)).lineSpacing(4)
                    }.frame(width:920,height:221,alignment:.topLeading)
                }else{
                    HStack(spacing:20){
                        Text([selected.display,selected.caption].filter{!$0.isEmpty}.joined(separator:"    ·    ")).font(.system(size:27,weight:.medium)).lineLimit(1).foregroundStyle(Color.amber)
                        Spacer()
                        if !model.isSearch && !model.isList && b.row>0 && !model.toolbar {
                            Text("Back for filters").font(.system(size:21,weight:.medium)).foregroundStyle(.secondary)
                        }
                    }.padding(.bottom,24)
                }
                let top=b.isGrid ? max(0,min(b.row-1,b.rails.count-2)):b.row
                ForEach(top..<min(top+2,b.rails.count),id:\.self){r in
                    let rail=b.rails[r]
                    let first=r==b.row ? b.visibleStart:0
                    if !b.isGrid {
                        HStack {
                            Text(rail.name).font(.system(size:31,weight:.semibold))
                            Spacer()
                            if r==b.row {Text("\(b.column+1)  /  \(rail.titles.count)").font(.system(size:23)).foregroundStyle(.secondary)}
                        }.frame(height:49).padding(.bottom,12)
                    }
                    HStack(alignment:.top,spacing:26){
                        ForEach(first..<min(first+6,rail.titles.count),id:\.self){c in
                            card(model.safe(rail.titles[c]),hot:on && b.row==r && b.column==c)
                        }
                    }.frame(height:380,alignment:.top).padding(.bottom,b.isGrid ? 14:19)
                }
            }else{
                Spacer()
                Text(model.collections ? "Build a collection":model.isList ? "Your list is empty":model.isSearch ? (!b.streamNotice.isEmpty ? b.streamNotice:b.query.isEmpty ? (model.restricted ? "Search your server":"What would you like to watch?"):"No matching titles"):"No titles to show").font(.system(size:46,weight:.bold))
                Text(model.collections ? "Hold Select on a poster, then choose Add to collection.":model.isList ? "Choose My List on a movie, show or episode.": model.isSearch && !model.restricted && b.query.isEmpty ? "Search for a title, or choose Ask Luma for a few ideas.":"Select to change your search or filters.").font(.system(size:31)).foregroundStyle(.secondary)
                Spacer()
            }
            Spacer(minLength:0)
        }.frame(width:1390,alignment:.leading).fixedSize(horizontal:false,vertical:true).frame(width:1520,height:1019,alignment:.top)
            .clipped().padding(.top,61)
    }
    func card(_ t:Title,hot:Bool)->some View{
        VStack(alignment:.leading,spacing:12){
            Artwork(api:model.api,key:t.libraryPoster,online:t.online,revision:model.artworkRevision[t.type=="episode" ? t.seriesID:t.id] ?? 0).frame(width:210,height:315).background(Color.ink)
                .overlay(alignment:.bottomLeading){
                    if t.offset>0 && t.duration>0{
                        ZStack(alignment:.leading){
                            Color.black.opacity(0.7)
                            Color.amber.frame(width:210*min(1,t.offset/t.duration))
                        }.frame(height:8)
                    }
                }.watchBadge(model.marker(t),compact:true)
                .clipShape(RoundedRectangle(cornerRadius:13))
                .overlay{RoundedRectangle(cornerRadius:15).stroke(hot ? Color.white:Color.white.opacity(0.12),lineWidth:hot ? 6:1)}
                .scaleEffect(hot && !reduceMotion ? 1.035:1)
            Text(t.display).font(.system(size:model.plain ? 23:26,weight:hot ? .bold:.medium)).lineLimit(1).foregroundStyle(hot ? Color.amber:.white.opacity(0.88))
            if t.type=="episode" {Text(t.badge+"  "+t.name).font(.system(size:20)).lineLimit(1).foregroundStyle(.white.opacity(0.75))}
        }.frame(width:210,alignment:.leading)
    }
    func pill(_ text:String,icon:String="",hot:Bool)->some View {
        HStack(spacing:12){
            if !icon.isEmpty { Image(systemName:icon) }
            Text(text).lineLimit(1).minimumScaleFactor(0.74)
        }.font(.system(size:26,weight:.semibold)).padding(.horizontal,26).frame(height:61)
            .foregroundStyle(hot ? Color.ink:.white)
            .background(hot ? Color.white:Color.white.opacity(0.13),in:Capsule())
    }
}
