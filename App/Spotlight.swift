import SwiftUI
import UIKit

// Sports and the library tabs share the same edges beneath the sidebar overlay.
enum BrowseLayout {
    static let leading:CGFloat = 176
    static let contentWidth:CGFloat = 1658
}

// Keep transparencies in Plex title art. A server without clear logos
// falls back to the same name as the selected card.
struct Wordmark:View {
    let api:PlexAPI,item:Title
    @State private var logo:(String,UIImage)?
    var body:some View {
        let key=item.clearLogo,ref=(api.server.scope+".logo."+key) as NSString
        GeometryReader { bounds in
            Group {
                if let logo,logo.0==key {
                    Image(uiImage:logo.1).resizable().scaledToFit()
                }else{
                    Text(item.display).font(.system(size:85,weight:.heavy)).tracking(-1.4)
                        .lineLimit(2).minimumScaleFactor(0.42)
                }
            }.frame(width:bounds.size.width,height:bounds.size.height,alignment:.leading)
                .shadow(color:.black.opacity(0.55),radius:5,y:2)
        }.task(id:key) {
            guard key.hasPrefix("/library/metadata/"),!key.contains(".."),!key.contains("?") else{return}
            let pool=ImagePool.shared.cache
            if let image=pool.object(forKey:ref){logo=(key,image);return}
            try? await Task.sleep(for:.milliseconds(140))
            guard !Task.isCancelled,let data=try? await api.data(key,headers:["Accept":"image/*"]),
                  data.count<8_000_000,!Task.isCancelled,
                  let source=CGImageSourceCreateWithData(data as CFData,nil),
                  let cg=CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,
                    kCGImageSourceThumbnailMaxPixelSize:1220,kCGImageSourceShouldCacheImmediately:true] as CFDictionary),
                  !Task.isCancelled else{return}
            let image=UIImage(cgImage:cg)
            pool.setObject(image,forKey:ref,cost:cg.width*cg.height*4)
            logo=(key,image)
        }
    }
}

extension View {
    func watchBadge(_ marker:WatchMarker,compact:Bool=false)->some View {
        let size:CGFloat=compact ? 34:42
        return overlay(alignment:.topTrailing) {
            Group {
                switch marker {
                case .empty: EmptyView()
                case .complete:
                    Image(systemName:"checkmark")
                        .font(.system(size:compact ? 19:24,weight:.heavy))
                        .foregroundStyle(Color.ink).frame(width:size,height:size)
                        .background(Color.amber,in:Circle())
                        .overlay(Circle().strokeBorder(Color.ink.opacity(0.85),lineWidth:2))
                case let .partial(done,total):
                    Text("\(done)/\(total)")
                        .font(.system(size:compact ? 19:23,weight:.bold)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(.white)
                        .padding(.horizontal,compact ? 11:14).frame(height:size)
                        .background(Color.ink.opacity(0.89),in:Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(0.27),lineWidth:1))
                }
            }.shadow(color:.black.opacity(0.5),radius:4,y:2)
             .padding(compact ? 10:13).allowsHitTesting(false)
        }
    }
}

extension Cinema {
    var navigationOverlay:some View {
        let entries=model.entries,open=model.side != nil
        return ZStack(alignment:.topLeading){
            Color.black.opacity(open ? 0.50:0)
            Color.ink.frame(width:open ? 392:0,height:1080)
                .shadow(color:.black.opacity(0.42),radius:22,x:10)
            if open {
                Brand().offset(x:60,y:53)
                Label("Hold Select to edit",systemImage:"circle.circle")
                    .font(.system(size:22,weight:.medium)).foregroundStyle(.white.opacity(0.76))
                    .offset(x:60,y:936)
                HStack(spacing:14){
                    Circle().fill(Color(red:0.51,green:0.86,blue:0.67)).frame(width:10,height:10)
                    Text(model.api.server.viewer?.name ?? model.api.server.name)
                        .font(.system(size:22,weight:.medium)).lineLimit(1)
                }.frame(width:296,alignment:.leading).foregroundStyle(.white.opacity(0.7)).offset(x:61,y:995)
            }
            VStack(alignment:.leading,spacing:16){
                ForEach(entries.indices,id:\.self){i in
                    let active=model.here==i,hot=model.side==i
                    HStack(spacing:10){
                        Image(systemName:entries[i].icon)
                            .font(.system(size:28,weight:.medium)).frame(width:66,height:66)
                        if open {
                            Text(entries[i].label).font(.system(size:27,weight:hot || active ? .bold:.medium))
                                .lineLimit(1).minimumScaleFactor(0.8)
                        }
                    }.frame(width:open ? 312:66,height:66,alignment:.leading)
                        .foregroundStyle(hot ? Color.ink:active ? Color.amber:.white.opacity(0.84))
                        .background(hot ? Color.white:active ? Color.amber.opacity(0.13):.clear,in:RoundedRectangle(cornerRadius:open ? 16:33))
                        .padding(.top,entries[i].id=="settings" ? 34:0)
                }
            }.offset(x:47,y:154)
        }.frame(width:1920,height:1080,alignment:.topLeading)
            .animation(reduceMotion ? nil:.easeOut(duration:0.16),value:open)
    }
    func minutes(_ t:Title)->String {
        guard t.duration>0 else{return t.year}
        if t.offset>0 && t.offset<t.duration {return "\(Int(ceil((t.duration-t.offset)/60))) min left"}
        return "\(Int(ceil(t.duration/60))) min"
    }
    @ViewBuilder func hero(_ t:Title,backdrop:String)->some View {
        let ep=t.type=="episode"
        let parts=ep ? [t.name,minutes(t)]:[t.genres.first ?? "",t.type=="show" ? t.badge:minutes(t)]
        // Even for other shelves, the backup must never be an episode still.
        let fallback=t.libraryPoster
        if !model.soft && (!backdrop.isEmpty || !fallback.isEmpty) {
            let revision=model.artworkRevision[ep ? t.seriesID:t.id] ?? 0
            let cover = !t.online && (ep || t.type=="show") && !fallback.isEmpty
            Artwork(api:model.api,key:cover ? fallback:backdrop,wide:true,online:t.online,revision:revision,fullCover:cover,fallbackArt:cover ? backdrop:fallback)
                .frame(width:1216,height:684)
                .overlay(LinearGradient(stops:[.init(color:.ink,location:0),.init(color:.ink.opacity(0.75),location:0.14),.init(color:.clear,location:0.46)],startPoint:.leading,endPoint:.trailing))
                .overlay(LinearGradient(stops:[.init(color:.ink.opacity(0.46),location:0.14),.init(color:.clear,location:0.36),.init(color:.clear,location:0.68),.init(color:.ink,location:0.99)],startPoint:.top,endPoint:.bottom))
                .offset(x:704,y:-104)
        }
        Wordmark(api:model.api,item:t).frame(width:715,height:132).offset(x:176,y:146)
        HStack(spacing:14) {
            let lead=ep ? t.badge:t.year
            if !lead.isEmpty {Text(lead).foregroundStyle(Color.amber)}
            ForEach(Array(parts.enumerated()),id:\.offset){i,p in
                if !p.isEmpty {
                    if !lead.isEmpty || i>0 {Text("·").foregroundStyle(.secondary)}
                    Text(p).lineLimit(1).minimumScaleFactor(0.76)
                }
            }
        }.font(.system(size:27,weight:.semibold)).frame(width:820,alignment:.leading).offset(x:176,y:295)
        HStack(spacing:34){
            Label(t.offset>0 ? "Resume":"Play",systemImage:"playpause")
            Label(ep || t.type=="show" ? "Episodes":"Details",systemImage:"circle.circle")
            Label("Hold for options",systemImage:"ellipsis")
        }.font(.system(size:24,weight:.medium)).foregroundStyle(.white.opacity(0.85)).offset(x:176,y:355)
    }
    private func quickChoices(_ picker:HomePicker)->some View {
        VStack(alignment:.leading,spacing:22){
            Label("Ask Luma",systemImage:"sparkles")
                .font(.system(size:44,weight:.bold)).foregroundStyle(Color.amber).frame(height:66)
            if picker.hasWords {
                HStack(spacing:22){
                    let valid=(try? picker.request(model.preferred)) != nil
                    Label(valid ? "OK to confirm":"Up to edit",systemImage:valid ? "checkmark.circle":"pencil")
                        .foregroundStyle(valid ? Color.white:Color.amber)
                    Text(picker.preview(model.preferred)).foregroundStyle(Color.white.opacity(0.86))
                        .lineLimit(1).minimumScaleFactor(0.76)
                }.font(.system(size:28,weight:.semibold)).frame(height:66)
            }else{
                HStack(spacing:14) {
                    pill("Home options",icon:"slider.horizontal.3",hot:picker.cursor==0)
                        .frame(width:270)
                    Image(systemName:"chevron.left").opacity(picker.visible.lowerBound>1 ? 1:0)
                    ForEach(picker.visible,id:\.self){i in
                        let hot=i==picker.cursor
                        Text(HomePicker.moods[i-1].rawValue).font(.system(size:27,weight:.semibold))
                            .lineLimit(1).minimumScaleFactor(0.80).padding(.horizontal,12)
                            .frame(width:240,height:66).foregroundStyle(hot ? Color.ink:.white)
                            .background(hot ? Color.white:Color.white.opacity(0.13),in:Capsule())
                    }
                    Image(systemName:"chevron.right").opacity(picker.visible.upperBound<=HomePicker.moods.count ? 1:0)
                }.font(.system(size:22,weight:.bold))
            }
            Text(picker.hint).font(.system(size:26,weight:.medium)).foregroundStyle(.white.opacity(0.86))
                .lineLimit(2).fixedSize(horizontal:false,vertical:true)
        }.frame(width:1660,alignment:.leading).offset(x:176,y:125)
    }
    var spotlight:some View {
        let b=model.screen
        return ZStack(alignment:.topLeading){
            Color.ink
            if model.toolbar,model.side==nil,let picker=model.homePicker,!model.restricted {
                RadialGradient(colors:[Color(red:0.11,green:0.22,blue:0.25),.ink],
                               center:.topTrailing,startRadius:20,endRadius:1380)
                quickChoices(picker)
            }else if let t=b.selected {
                let item=model.safe(t)
                hero(item,backdrop:item.resumeBackdrop)
            }
            Brand().offset(x:60,y:53)
            TimelineView(.everyMinute){tick in
                Text(tick.date,style:.time).font(.system(size:27,weight:.semibold)).shadow(color:.black,radius:5,y:2)
            }.frame(width:230,alignment:.trailing).offset(x:1607,y:59)
            if !model.restricted,b.row==0,model.posterReady {
                Label("Ask Luma",systemImage:"arrow.up.circle")
                    .font(.system(size:24,weight:.semibold)).padding(.horizontal,20).frame(height:50)
                    .background(.black.opacity(0.56),in:Capsule()).offset(x:303,y:51)
            }else if model.toolbar && model.side==nil && model.homePicker==nil {
                Label("Home options",systemImage:"slider.horizontal.3").font(.system(size:24,weight:.semibold))
                    .padding(.horizontal,22).padding(.vertical,12).foregroundStyle(Color.ink).background(.white,in:Capsule()).offset(x:312,y:51)
            }
            if b.rails.isEmpty && model.pending==nil {
                Text("No titles on Home. Select Home options to manage your shelves.").font(.title3).offset(x:176,y:430)
            }
            if let shelf=b.homeShelf {
                VStack(alignment:.leading,spacing:20){
                    Text(shelf.name).font(.system(size:36,weight:.bold)).lineLimit(1).frame(height:45)
                    HStack(alignment:.top,spacing:HomeShelf.gap){
                        ForEach(shelf.columns,id:\.self){c in
                            let item=model.safe(b.rails[b.row].titles[c])
                            libraryPoster(item,hot:model.side==nil && !model.toolbar && c==b.column,preview:false)
                        }
                    }
                }.id(b.row).offset(x:176,y:415)
                if let next=shelf.next {
                    Label(next,systemImage:"chevron.down")
                        .font(.system(size:27,weight:.semibold)).foregroundStyle(.white.opacity(0.74))
                        .lineLimit(1).frame(width:1660,height:44,alignment:.leading).offset(x:176,y:970)
                }
            }
        }.frame(width:1920,height:1080)
    }
    private func libraryPoster(_ t:Title,hot:Bool,preview:Bool)->some View {
        let home=model.isHome
        let width:CGFloat=home ? HomeShelf.width:(model.isStreaming ? 220:230)
        let selected=hot || preview
        return VStack(alignment:.leading,spacing:model.isStreaming ? 5:10){
            Artwork(api:model.api,key:t.libraryPoster,online:t.online,
                    revision:model.artworkRevision[t.type=="episode" ? t.seriesID:t.id] ?? 0,
                    fullCover:true,fallbackArt:t.resumeBackdrop)
                .frame(width:width,height:width*1.5)
                .overlay {
                    if hot,phase == .active,model.previewTarget?.id==t.id {
                        PosterSynopsis(width:width){await model.resolvePosterSummary(t)}
                            .id([model.screen.key,model.isStreaming ? model.streams.active:"",model.screen.query,t.id,t.summary])
                    }
                }
                .overlay(alignment:.bottomLeading){
                    if t.duration>0 && t.offset>0 {
                        ZStack(alignment:.leading){
                            Color.black.opacity(0.65)
                            Color.amber.frame(width:width*min(1,t.offset/t.duration))
                        }.frame(height:7)
                    }
                }
                .watchBadge(model.marker(t),compact:true)
                .clipShape(RoundedRectangle(cornerRadius:14))
                .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(.white.opacity(0.10)))
                .overlay(RoundedRectangle(cornerRadius:19).inset(by:-5)
                    .stroke(hot ? Color.white:preview ? Color.amber:.clear,lineWidth:hot ? 5:3))
            Text(t.display).font(.system(size:model.plain ? 24:26,weight:selected ? .bold:.medium))
                .foregroundStyle(selected ? Color.amber:Color.white.opacity(0.88))
                .lineLimit(1).minimumScaleFactor(0.84)
            if home {
                let kind=t.type=="episode" ? t.badge:t.type=="movie" ? "Movie":"Series"
                let detail=t.type=="show" ? t.badge:minutes(t)
                Text([kind,detail].filter{!$0.isEmpty}.joined(separator:" · "))
                    .font(.system(size:22,weight:.medium)).foregroundStyle(.white.opacity(0.73))
                    .lineLimit(1).minimumScaleFactor(0.82)
            }else if model.isStreaming {
                Text(model.streamingCaption(t)).font(.system(size:20,weight:.medium))
                    .foregroundStyle(Color.white.opacity(0.72))
                    .lineLimit(1).minimumScaleFactor(0.82)
            }
        }.frame(width:width,alignment:.leading)
    }
    private func alphabet(_ b:Browse)->some View {
        let labels=b.alphabet.map(\.label)
        let selected=b.selectedLetter
        let center=labels.firstIndex(where:{$0==selected}) ?? 0
        let start=max(0,min(center-13,labels.count-27))
        let letters=Array(labels.dropFirst(start).prefix(27))
        return VStack(spacing:0){
            ForEach(letters,id:\.self){letter in
                let here=letter==selected && model.side==nil && !model.toolbar
                let hot=here && model.usingLetters
                Text(letter).font(.system(size:hot ? 24:21,weight:here ? .bold:.medium))
                    .foregroundStyle(hot ? Color.ink:here ? Color.amber:Color.white.opacity(0.64))
                    .frame(width:46,height:29)
                    .background(hot ? Color.amber:Color.clear,in:Capsule())
            }
        }.frame(width:56,height:794)
            .background(Color.white.opacity(model.usingLetters ? 0.09:0.038),in:RoundedRectangle(cornerRadius:26))
            .offset(x:1788,y:231)
    }
    private func libraryHeading(_ b:Browse,_ total:Int)->some View {
            HStack(alignment:.firstTextBaseline,spacing:26){
                Text(b.heading).font(.system(size:52,weight:.bold)).fixedSize()
                if !b.query.isEmpty {
                    Text("“"+b.query+"”").font(.system(size:34,weight:.medium)).foregroundStyle(.secondary).lineLimit(1)
                }
                if total>0 && !b.streamNotice.isEmpty {
                    Text(b.streamNotice).font(.system(size:23,weight:.medium)).foregroundStyle(Color.amber).lineLimit(1)
                }
            }.frame(width:model.isStreaming ? 1360:950,alignment:.leading).offset(x:176,y:54)
    }
    private func libraryTools(_ b:Browse)->some View {
        let hot=model.libraryControlsFocused
        let hint=model.toolbar && model.side==nil && !hot
        let suffix=[""," · Unwatched"," · Watched"," · In progress"][max(0,min(3,b.filter))]
        return pill(model.isRecommended ? "Pick settings":"Sort & filter"+suffix,
                    icon:hint ? "arrow.up.circle":"slider.horizontal.3",hot:hot)
            .fixedSize()
            .frame(width:700,height:61,alignment:.trailing).offset(x:1131,y:63)
    }
    private var libraryTabs:some View {
        let tabs=model.folderTabs,cursor=model.folderCursor
        let visibleTabs=model.isStreaming ? 6:7
        let anchor=model.libraryControlsFocused ? model.selectedTab:cursor
        let firstTab=max(0,min(anchor-3,tabs.count-visibleTabs))
        return HStack(spacing:16){
                if firstTab>0 {Image(systemName:"chevron.left").font(.system(size:23,weight:.semibold))}
                ForEach(firstTab..<min(tabs.count,firstTab+visibleTabs),id:\.self){i in
                    let selected=i==model.selectedTab
                    let hot=model.side==nil && model.toolbar && i==cursor
                    Text(tabs[i].label).font(.system(size:26,weight:.semibold)).minimumScaleFactor(0.76).lineLimit(1)
                        .frame(minWidth:58,maxWidth:tabs[i].key.hasPrefix("picks.") ? 222:(model.isStreaming ? 167:140)).padding(.horizontal,model.isStreaming ? 12:18).frame(height:61)
                        .foregroundStyle(hot ? Color.ink:selected ? Color.amber:Color.white)
                        .background(hot ? Color.white:Color.clear,in:Capsule())
                        .overlay(alignment:.bottom){if selected && !hot {Capsule().fill(Color.amber).frame(width:34,height:4)}}
                }
                if firstTab+visibleTabs<tabs.count {Image(systemName:"chevron.right").font(.system(size:23,weight:.semibold))}
                Spacer(minLength:10)
                if model.isStreaming {
                    let hot=model.toolbar && model.side==nil && cursor==tabs.count
                    pill("Search & services",icon:"magnifyingglass",hot:hot).fixedSize()
                }
            }.frame(width:BrowseLayout.contentWidth).offset(x:BrowseLayout.leading,y:143)
    }
    private func posterRows(_ b:Browse,_ first:Int)->some View {
        let end=min(first+2,b.rails.count)
        return ForEach(first..<end,id:\.self){(r:Int) in
            posterRow(b,r,r-first)
        }
    }
    private func posterRow(_ b:Browse,_ row:Int,_ offset:Int)->some View {
        let origin:CGFloat=model.isStreaming ? 230:238
        let step:CGFloat=407
        let spacing:CGFloat=model.isStreaming ? 64:36
        let top=origin+CGFloat(offset)*step
        let columns=0..<b.rails[row].titles.count
        return HStack(alignment:.top,spacing:spacing){
            ForEach(columns,id:\.self){(c:Int) in
                libraryCell(b,row,c)
            }
        }.offset(x:176,y:top)
    }
    @ViewBuilder private func libraryCell(_ b:Browse,_ r:Int,_ c:Int)->some View {
        let focus=model.side==nil && !model.toolbar && r==b.row && c==b.column
        let item=model.safe(b.rails[r].titles[c])
        libraryPoster(item,hot:focus && !model.usingLetters,preview:focus && model.usingLetters)
    }
    var libraryPage:some View {
        let b=model.screen,first=max(0,model.screen.row-1)
        let total=b.rails.reduce(0){$0+$1.titles.count}
        return ZStack(alignment:.topLeading){
            Color.ink
            libraryHeading(b,total)
            if !model.isStreaming {libraryTools(b)}
            libraryTabs
            if total==0 {
                let searchEmpty=b.streamNotice.isEmpty ? "No matching titles. Select to search again.":b.streamNotice+". Select to search again."
                let libraryEmpty=b.streamNotice.isEmpty ? "No titles here. Select to change the filter.":b.streamNotice+(model.sectionsLoading ? "":" · Select to retry")
                let message=model.isRecommended ? b.streamNotice:(model.isStreaming ? (b.query.isEmpty ? model.streams.emptyMessage:searchEmpty):libraryEmpty)
                Text(message).font(.system(size:31,weight:.medium)).foregroundStyle(.secondary)
                    .frame(width:1570,alignment:.leading).offset(x:176,y:310)
            }
            posterRows(b,first)
            if !model.isStreaming && b.alphabet.count>1 {alphabet(b)}
            if !model.isStreaming,total<=6,let selection=b.selected {
                let title=model.safe(selection)
                VStack(alignment:.leading,spacing:16) {
                    Text(title.display).font(.system(size:43,weight:.bold)).lineLimit(2).minimumScaleFactor(0.78)
                    Text(title.summary).font(.system(size:28)).lineSpacing(4).lineLimit(4).foregroundStyle(.white.opacity(0.78))
                }.frame(width:1250,alignment:.leading).offset(x:176,y:656)
            }
        }.frame(width:1920,height:1080)
    }
}


// Created only for the focused artwork. Moving focus removes the overlay
// and cancels its pending task, even if the next page reuses the same cell.
private struct PosterSynopsis:View {
    let width:CGFloat
    let resolve:@MainActor () async ->String?
    @State private var visible=false
    @State private var excerpt=""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var body:some View {
        ZStack(alignment:.bottomLeading) {
            Color.clear
            Text(verbatim:excerpt)
                .font(.system(size:22,weight:.medium))
                .minimumScaleFactor(0.91).allowsTightening(true)
                .lineSpacing(2).lineLimit(8).truncationMode(.tail)
                .multilineTextAlignment(.leading)
                .foregroundStyle(Color.white)
                .frame(maxWidth:.infinity,alignment:.leading)
                .padding(.horizontal,15).padding(.top,10).padding(.bottom,20)
                .background {
                    if reduceTransparency {Color.ink}
                    else {
                        LinearGradient(colors:[Color.ink.opacity(0.79),Color.ink.opacity(0.94)],
                                       startPoint:.top,endPoint:.bottom)
                            .overlay(alignment:.top) {
                                LinearGradient(colors:[Color.ink.opacity(0),Color.ink.opacity(0.79)],
                                               startPoint:.top,endPoint:.bottom)
                                    .frame(height:60).offset(y:-60)
                            }
                    }
                }
        }
        .opacity(visible ? 1:0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task {
            do {try await Task.sleep(for:.milliseconds(800))}catch{return}
            guard !Task.isCancelled,let text=await resolve(),!Task.isCancelled else{return}
            // Allow for horizontal padding and a small line wrapping margin.
            let font=UIFont.systemFont(ofSize:21,weight:.medium)
            excerpt=PosterExcerpt.make(text){ candidate in
                let bounds=(candidate as NSString).boundingRect(
                    with:CGSize(width:width-32,height:CGFloat.greatestFiniteMagnitude),
                    options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:[.font:font],context:nil)
                return bounds.height<=ceil(font.lineHeight)*8
            }
            withAnimation(reduceMotion ? nil:.easeOut(duration:0.18)){visible=true}
        }
    }
}
