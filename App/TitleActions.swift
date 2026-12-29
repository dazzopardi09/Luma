import Foundation

enum TitleAction:Equatable {
    case play, restart, playback, allEpisodes, trailers, list, watched, sources, more

    static func choices(_ d:SceneDetail,restricted:Bool=false) -> [TitleAction] {
        let t=d.title
        var actions:[TitleAction]=[.play]
        if t.type=="episode",t.seriesID.numericKey,t.parent.numericKey {actions.append(.allEpisodes)}
        if t.type != "show" || d.focusedEpisode != nil {actions.append(.playback)}
        if t.type != "episode" && !restricted {actions.append(.trailers)}
        return actions + [.list,.more]
    }
    static func secondary(_ d:SceneDetail,restricted:Bool=false) -> [TitleAction] {
        let t=d.title
        var actions=[TitleAction]()
        if let playable=t.type=="show" ? d.focusedEpisode:t,playable.offset>0 {actions.append(.restart)}
        actions.append(.watched)
        if !restricted && t.discoverID != nil {actions.append(.sources)}
        return actions
    }
    func name(_ d:SceneDetail,listed:Bool) -> String {
        let t=d.title
        switch self {
        case .play:
            if t.type=="show" {
                guard let e=d.focusedEpisode else{return "Play episode"}
                return (e.offset>0 ? "Resume ":"Play ")+e.badge
            }
            return t.offset>0 ? "Resume "+DisplayTime.format(t.offset):"Play"
        case .restart:return "Start Over"
        case .playback:return "Playback Options"
        case .allEpisodes:return "All episodes"
        case .trailers:return "Trailers"
        case .list:return listed ? "In My List":"My List"
        case .watched:return t.type=="show" ? "Watch status":(t.watched ? "Mark unwatched":"Mark watched")
        case .sources:return "Where to watch"
        case .more:return "More"
        }
    }
    func icon(_ d:SceneDetail,listed:Bool)->String {
        switch self {
        case .play:return "play.fill"
        case .restart:return "arrow.counterclockwise"
        case .playback:return "slider.horizontal.3"
        case .allEpisodes:return "rectangle.stack"
        case .trailers:return "film"
        case .list:return listed ? "bookmark.fill":"plus"
        case .watched:return d.title.watched ? "checkmark.circle.fill":"checkmark.circle"
        case .sources:return "tv"
        case .more:return "ellipsis"
        }
    }
}
struct Synopsis {
    let title:String
    let pages:[String]
    var index=0
    let poster:String
    let original:String
    let source:String
    init(_ t:Title,source:String=""){
        poster=t.type=="episode" || t.online ? "":t.poster
        original=t.originalTitle
        self.source=source
        title=t.type=="episode" ? t.badge+"  ·  "+t.name:t.name
        var sections=[t.summary]
        if !t.info.director.isEmpty {sections.append("Directed by "+t.info.director)}
        if !t.info.cast.isEmpty {sections.append("Starring "+t.info.cast)}
        if !t.genres.isEmpty {sections.append(t.genres.joined(separator:"  ·  "))}
        var chunks=[String](),page=""
        for section in sections where !section.isEmpty {
            var text=section.split(whereSeparator:{$0.isWhitespace}).joined(separator:" ")
            while !text.isEmpty {
                if !page.isEmpty && text.count+page.count+2<=390 {page+="\n\n"+text;break}
                if !page.isEmpty {chunks.append(page);page=""}
                guard text.count>390 else{page=text;break}
                let part=text.prefix(390)
                let cut=part.lastIndex(of:" ") ?? part.endIndex
                chunks.append(String(text[..<cut]))
                text=String(text[cut...]).trimmingCharacters(in:.whitespacesAndNewlines)
            }
        }
        if !page.isEmpty {chunks.append(page)}
        pages=chunks.isEmpty ? ["Plex has no synopsis for this title."]:chunks
    }
    mutating func move(_ d:Direction){
        index=min(pages.count-1,max(0,index+((d == .left || d == .up) ? -1:1)))
    }
}
