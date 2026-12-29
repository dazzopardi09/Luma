import SwiftUI

struct TitlePage:View {
    @ObservedObject var model:Catalog
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let scene:SceneDetail
    private var title:Title {scene.title}
    private var series:Bool {title.type=="show"}
    private var episode:Title? {series ? scene.focusedEpisode:nil}
    private var source:[String] {
        (scene.file?.quality ?? "").components(separatedBy:"  ·  ").filter{!$0.isEmpty}
    }
    private var focusStory:String {
        if scene.highlightingEpisode,let episode {return episode.summary.isEmpty ? title.summary:episode.summary}
        return title.summary
    }
    private var byline:String {
        var parts=[title.year]
        if series {
            switch scene.seasons.count {
            case 0:parts.append(title.badge)
            case 1:parts.append("1 season")
            default:parts.append("\(scene.seasons.count) seasons")
            }
        }
        if title.duration>0 {
            let minutes=Int(title.duration/60)
            parts.append(minutes>=60 ? "\(minutes/60)h \(minutes%60)m":"\(minutes) min")
        }
        parts.append(contentsOf:title.genres.prefix(2))
        return parts.filter{!$0.isEmpty}.joined(separator:"   ·   ")
    }
    var body:some View {
        VStack(alignment:.leading,spacing:0){
            header
            Spacer().frame(height:series ? 38:65)
            Wordmark(api:model.api,item:title)
                .frame(width:1030,height:series ? 84:100,alignment:.leading)
            .shadow(color:.black.opacity(0.4),radius:10,y:2)
            metadata.padding(.top,8)
            Spacer().frame(height:series ? 19:28)
            if let item=title.type=="episode" ? title:(scene.highlightingEpisode ? episode:nil) {
                Text(item.badge+"    "+item.name)
                    .font(.system(size:32,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    .frame(width:990,alignment:.leading)
                descriptionText(series ? 2:3).frame(height:series ? 80:126,alignment:.topLeading).padding(.top,8)
            }else {
                descriptionText(series ? 3:4).frame(height:series ? 126:168,alignment:.topLeading)
            }
            if !series {progress.padding(.bottom,23)}
            actions
            if series {
                seasons.padding(.top,27)
                episodes.padding(.top,21)
                if scene.line==3,let episode {
                    episodeTools(episode).padding(.top,26)
                }else if scene.line==2,let episode {
                    cue(episode.badge+" options").padding(.top,28)
                }
            }else{
                if scene.line==3 {
                    settings.padding(.top,44)
                }else{
                    cue("Audio, subtitles & about").padding(.top,38)
                }
                Spacer(minLength:0)
            }
            Spacer().frame(height:series ? 0:18)
        }.frame(width:1700,height:946,alignment:.topLeading)
    }
    private func cue(_ label:String)->some View {
        HStack(spacing:14) {
            Image(systemName:"chevron.down").font(.system(size:21,weight:.bold)).foregroundStyle(Color.amber)
            Text(label).font(.system(size:25,weight:.medium)).foregroundStyle(.white.opacity(0.84))
        }.shadow(color:.black.opacity(0.7),radius:5,y:2).padding(.leading,5)
    }
    private var header:some View {
        HStack(spacing:24) {
            Brand()
            Rectangle().fill(Color.white.opacity(0.30)).frame(width:1,height:25)
            Text(model.screen.heading).font(.system(size:25,weight:.semibold)).lineLimit(1)
            Spacer()
            Group {
            if title.info.total>0 && series {
                Label("\(title.info.completed) of \(title.info.total) watched",systemImage:title.watched ? "checkmark.circle.fill":"circle.lefthalf.filled")
                    .font(.system(size:23,weight:.semibold))
            }else if title.watched {
                Label("Watched",systemImage:"checkmark.circle.fill").font(.system(size:23,weight:.semibold))
            }
            }.padding(.horizontal,19).frame(height:47).background(Color.ink.opacity(0.63),in:Capsule())
        }.shadow(color:.black.opacity(0.7),radius:8,y:2).frame(height:47)
    }
    private func tag(_ name:String)->some View {
        Text(name).font(.system(size:19,weight:.bold)).lineLimit(1)
            .padding(.horizontal,10).frame(height:31)
            .overlay(RoundedRectangle(cornerRadius:6).stroke(Color.white.opacity(0.53),lineWidth:1.4))
    }
    private var metadata:some View {
        HStack(spacing:16) {
            Text(byline).font(.system(size:26,weight:.semibold)).foregroundStyle(Color.amber)
                .lineLimit(1).minimumScaleFactor(0.78)
            if !title.info.certificate.isEmpty {tag(title.info.certificate)}
            if !title.info.rating.isEmpty {
                Label(title.info.rating,systemImage:"star.fill").font(.system(size:23,weight:.semibold)).foregroundStyle(Color.amber)
            }
            ForEach(Array(source.filter{["4K","HDR10","Dolby Vision","1080","720"].contains($0)}.prefix(2)),id:\.self){tag($0)}
        }.frame(width:1200,height:40,alignment:.leading)
    }
    private func descriptionText(_ lines:Int)->some View {
        Text(focusStory).font(.system(size:series ? 28:30)).lineSpacing(5)
            .foregroundStyle(.white.opacity(0.88)).lineLimit(lines)
            .frame(width:series ? 960:1010,alignment:.leading)
    }
    @ViewBuilder private var progress:some View {
        if title.offset>0 && title.duration>title.offset {
            HStack(spacing:20){
                GeometryReader{g in
                    Capsule().fill(.white.opacity(0.2))
                    Capsule().fill(Color.amber).frame(width:g.size.width*min(1,title.offset/title.duration))
                }.frame(width:388,height:7)
                Text("\(Int(ceil((title.duration-title.offset)/60))) min left").font(.system(size:23,weight:.medium))
            }.frame(height:31)
        }
    }
    private var actions:some View {
        let list=TitleAction.choices(scene,restricted:model.restricted),marked=model.personal.contains(title)
        return HStack(spacing:16){
            ForEach(list.indices,id:\.self){i in
                let hot=scene.line==0 && i==min(list.count-1,scene.action)
                let primary=list[i] == .play
                HStack(spacing:12){
                    Image(systemName:list[i].icon(scene,listed:marked)).font(.system(size:23,weight:.semibold))
                    Text(list[i].name(scene,listed:marked)).lineLimit(1).minimumScaleFactor(0.82)
                }.font(.system(size:26,weight:.semibold)).padding(.horizontal,21).frame(height:67)
                 .foregroundStyle(hot ? Color.ink:.white)
                 .background(hot ? (primary ? Color.amber:Color.white):Color.white.opacity(0.14),in:Capsule())
                 .background(Color.ink.opacity(0.54),in:Capsule())
                 .overlay(Capsule().inset(by:-5).stroke(hot ? Color.white:.clear,lineWidth:3))
                 .scaleEffect(hot && !reduceMotion ? 1.015:1)
            }
        }.frame(width:1700,height:74,alignment:.leading)
    }
    private var settings:some View {
        let icons=["waveform","captions.bubble","info.circle"]
        return HStack(spacing:22){
            ForEach(icons.indices,id:\.self){n in
                let setting=FocusLabels.setting(scene,n)
                let hot=scene.line==3 && scene.setting==n
                HStack(spacing:20){
                    Image(systemName:icons[n]).font(.system(size:31,weight:.medium)).frame(width:38)
                        .foregroundStyle(hot ? Color.ink:Color.amber)
                    VStack(alignment:.leading,spacing:7){
                        Text(setting.name).font(.system(size:27,weight:.semibold))
                        Text(setting.value).font(.system(size:22)).opacity(0.83).lineLimit(2)
                    }
                    Spacer(minLength:6)
                    Image(systemName:"chevron.right").font(.system(size:20,weight:.semibold))
                }.padding(.horizontal,26).frame(width:552,height:130)
                 .background(hot ? Color.white:Color.white.opacity(0.12),in:RoundedRectangle(cornerRadius:19))
                 .background(Color.ink.opacity(0.78),in:RoundedRectangle(cornerRadius:19))
                 .foregroundStyle(hot ? Color.ink:.white)
            }
        }
    }
    private var seasons:some View {
        let a=max(0,min(scene.season-3,scene.seasons.count-7))
        return HStack(spacing:18){
            ForEach(a..<min(a+7,scene.seasons.count),id:\.self){i in
                let active=scene.season==i,hot=active && scene.line==1
                HStack(spacing:7) {
                    if model.marker(scene.seasons[i]) == .complete {
                        Image(systemName:"checkmark.circle.fill").font(.system(size:21,weight:.bold))
                            .foregroundStyle(hot ? Color.ink:Color.amber)
                    }
                    Text(scene.seasons[i].name).font(.system(size:25,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.70)
                }
                    .padding(.horizontal,18).frame(height:51)
                    .background(hot ? Color.white:.clear,in:RoundedRectangle(cornerRadius:12))
                    .foregroundStyle(hot ? Color.ink:active ? Color.amber:.white.opacity(0.8))
                    .overlay(alignment:.bottom){if active && !hot {Capsule().fill(Color.amber).frame(height:3).padding(.horizontal,12)}}
            }
            Spacer()
            if !scene.episodes.isEmpty {
                // Library positions can differ from episode numbers when a
                // season is incomplete. The card shows the real S/E number.
                HStack(spacing:18){
                    if let e=episode,scene.highlightingEpisode,e.offset>0,e.duration>e.offset {
                        Text("\(Int(ceil((e.duration-e.offset)/60))) min left").foregroundStyle(Color.amber)
                    }
                    Text(scene.episodes.count==1 ? "1 episode":"\(scene.episodes.count) episodes")
                        .foregroundStyle(.white.opacity(0.76))
                }.font(.system(size:23,weight:.medium)).monospacedDigit()
            }
        }.frame(height:56)
    }
    @ViewBuilder private var episodes:some View {
        if model.loadingEpisodes {ProgressView("Loading episodes").padding(.top,38)}
        else if scene.episodes.isEmpty {Text("No episodes in this season").font(.system(size:27)).foregroundStyle(.secondary)}
        else {
            let first=max(0,min(scene.episode-1,scene.episodes.count-4))
            HStack(alignment:.top,spacing:26){
                ForEach(first..<min(first+4,scene.episodes.count),id:\.self){i in
                    episodeCard(scene.episodes[i],hot:scene.line==2 && scene.episode==i)
                }
            }
        }
    }
    private func episodeTools(_ item:Title)->some View {
        let tools=scene.episodeTools(inList:model.personal.contains(item))
        return HStack(spacing:18){
            HStack(spacing:11){
                Image(systemName:scene.line==3 ? "arrow.up":"arrow.down")
                Text(item.badge)
            }.font(.system(size:23,weight:.semibold)).foregroundStyle(Color.amber).padding(.trailing,12)
            ForEach(tools.indices,id:\.self){i in
                let hot=scene.line==3 && scene.episodeAction==i
                Label(tools[i].0,systemImage:tools[i].1)
                    .font(.system(size:24,weight:.semibold)).lineLimit(1)
                    .padding(.horizontal,23).frame(height:60)
                    .foregroundStyle(hot ? Color.ink:Color.white)
                    .background(hot ? Color.white:Color.white.opacity(0.1),in:Capsule())
            }
        }
    }
    private func episodeCard(_ item:Title,hot:Bool)->some View {
        let image=item.still.isEmpty ? (item.art.isEmpty ? title.art:item.art):item.still
        return VStack(alignment:.leading,spacing:13){
            ZStack(alignment:.bottomLeading){
                Artwork(api:model.api,key:image,still:true,fallbackArt:title.art).frame(width:405,height:227).background(Color.white.opacity(0.10))
                LinearGradient(colors:[.clear,.black.opacity(0.8)],startPoint:.center,endPoint:.bottom)
                HStack(spacing:10){
                    Text(item.badge)
                    Spacer()
                    if item.duration>0 {Text(DisplayTime.format(item.duration)).monospacedDigit()}
                }.font(.system(size:23,weight:.semibold)).padding(17)
                if item.duration>0 && item.offset>0 {Rectangle().fill(Color.amber).frame(width:405*min(1,item.offset/item.duration),height:6)}
            }.frame(width:405,height:227).watchBadge(model.marker(item)).clipShape(RoundedRectangle(cornerRadius:14))
             .overlay(RoundedRectangle(cornerRadius:14).stroke(hot ? Color.white:.white.opacity(0.15),lineWidth:hot ? 5:1))
             .scaleEffect(hot && !reduceMotion ? 1.022:1)
            Text(item.name).font(.system(size:26,weight:hot ? .bold:.semibold)).lineLimit(1)
                .foregroundStyle(hot || (scene.line==3 && item.id==episode?.id) ? Color.amber:.white).padding(.horizontal,4)
        }.frame(width:405,alignment:.leading)
    }
}

struct SynopsisView:View {
    let content:Synopsis
    let api:PlexAPI
    var body:some View {
        ZStack {
            Color.black.opacity(0.84)
            HStack(alignment:.center,spacing:60) {
                if !content.poster.isEmpty {
                    Artwork(api:api,key:content.poster)
                        .frame(width:370,height:555)
                        .clipShape(RoundedRectangle(cornerRadius:17))
                        .overlay(RoundedRectangle(cornerRadius:17).strokeBorder(.white.opacity(0.12)))
                        .shadow(color:.black.opacity(0.45),radius:18,y:8)
                }
                VStack(alignment:.leading,spacing:22) {
                    Text(content.title).font(.system(size:45,weight:.bold)).lineLimit(2).minimumScaleFactor(0.72)
                    if !content.original.isEmpty {
                        Text(content.original).font(.system(size:28,weight:.medium)).foregroundStyle(Color.amber)
                            .lineLimit(2).minimumScaleFactor(0.78)
                    }
                    Text(content.pages[content.index]).font(.system(size:30)).lineSpacing(6)
                        .foregroundStyle(.white.opacity(0.92)).minimumScaleFactor(0.78)
                        .frame(maxHeight:460,alignment:.topLeading).fixedSize(horizontal:false,vertical:true)
                    if !content.source.isEmpty {
                        Label(content.source,systemImage:"film").font(.system(size:24,weight:.medium))
                            .lineLimit(2).foregroundStyle(.white.opacity(0.74))
                    }
                    Divider().overlay(.white.opacity(0.18))
                    HStack {
                        Label("Back to details",systemImage:"chevron.backward")
                        Spacer()
                        if content.pages.count>1 {
                            if content.index>0 {Image(systemName:"chevron.left")}
                            Text("\(content.index+1) of \(content.pages.count)").monospacedDigit()
                            if content.index+1<content.pages.count {Image(systemName:"chevron.right")}
                        }
                    }.font(.system(size:24,weight:.medium)).foregroundStyle(Color.amber)
                }.frame(width:1060,alignment:.leading)
            }.padding(54)
                .background(Color(red:0.076,green:0.091,blue:0.125),in:RoundedRectangle(cornerRadius:30))
                .overlay(RoundedRectangle(cornerRadius:30).strokeBorder(.white.opacity(0.13)))
        }
    }
}

struct DetailBackdrop:View {
    let api:PlexAPI,title:Title,soft:Bool
    @State private var missing:String?
    var body:some View {
        let series=title.type=="show"
        ZStack(alignment:.topTrailing) {
            Color.ink
            if !soft {
                if !title.art.isEmpty && missing != title.art {
                    Artwork(api:api,key:title.art,wide:true,online:title.online,unavailable:{missing=$0})
                        .frame(width:series ? 1590:1810,height:series ? 894:1018)
                    LinearGradient(stops:[
                        .init(color:.ink,location:0.18),
                        .init(color:.ink.opacity(0.82),location:0.45),
                        .init(color:.ink.opacity(0.06),location:0.79)
                    ],startPoint:.leading,endPoint:.trailing)
                    LinearGradient(stops:[
                        .init(color:.ink.opacity(0.46),location:0),
                        .init(color:.clear,location:0.24),
                        .init(color:.ink.opacity(0.25),location:series ? 0.38:0.55),
                        .init(color:.ink,location:series ? 0.77:0.94)
                    ],startPoint:.top,endPoint:.bottom)
                }else if !title.poster.isEmpty && title.type != "episode" {
                    Artwork(api:api,key:title.poster,online:title.online)
                        .frame(width:432,height:648).clipShape(RoundedRectangle(cornerRadius:20))
                        .opacity(series ? 0.66:1).padding(.top,150).padding(.trailing,134)
                        .mask(LinearGradient(stops:[.init(color:.black,location:0.52),.init(color:series ? .clear:.black,location:series ? 0.80:1)],startPoint:.top,endPoint:.bottom))
                }
            }
        }.frame(width:1920,height:1080)
          .onChange(of:title.art){_,_ in missing=nil}
    }
}
