import Foundation

// Each source owns its identifiers. Never use the display name as a play target.
// The enclosing preference key already scopes the list to a server and account.
struct ListReference: Codable, Equatable {
    let source:String, key:String, kind:String, guid:String
    init(_ item:Title) {
        source=item.id.hasPrefix("discover.") ? "discover":"plex";key=item.id;kind=item.type;guid=item.guid
    }
    var isLocalItem:Bool {source=="plex" && key.numericKey && ["episode","movie","show"].contains(kind)}
    var isOnlineItem:Bool {
        let k=String(key.dropFirst(9))
        return source=="discover" && key.hasPrefix("discover.") && k.utf8.count==24 &&
            k.utf8.allSatisfy{(48...57).contains($0) || (97...102).contains($0)} &&
            ["movie","show"].contains(kind) && guid=="plex://"+kind+"/"+k
    }
    func matches(_ item:Title)->Bool {
        (isLocalItem || isOnlineItem) && item.id==key && item.type==kind && (guid.isEmpty || item.guid==guid)
    }
}

struct PersonalList {
    private(set) var refs=[ListReference]()
    init(_ encoded:Data?) {
        guard let encoded,let decoded=try? JSONDecoder().decode([ListReference].self,from:encoded) else{return}
        var seen=Set<String>()
        refs=decoded.filter{($0.isLocalItem || $0.isOnlineItem) && seen.insert($0.key).inserted}
    }
    var data:Data? {try? JSONEncoder().encode(refs)}
    func contains(_ item:Title)->Bool {refs.contains{$0.matches(item)}}
    mutating func repairReference(_ old:Title,_ new:Title) {
        guard old.id==new.id,old.type==new.type,!old.online,!new.online else{return}
        refs=refs.map{$0.matches(old) ? ListReference(new):$0}
    }
    mutating func toggle(_ item:Title) {
        let ref=ListReference(item)
        guard ref.isLocalItem || ref.isOnlineItem else{return}
        let remove=contains(item)
        refs.removeAll{$0.key==item.id}
        if !remove {refs.insert(ref,at:0)}
    }
    func resolve(_ items:[Title])->[Title] {
        let byKey=Dictionary(grouping:items,by:{$0.id})
        return refs.compactMap{ref in byKey[ref.key]?.first(where:ref.matches)}
    }
}

enum Discovery {
    static func rank(_ items:[Title],term:String)->[Title] {
        var seen=Set<String>()
        var exact=[Title](),titles=[Title](),episodes=[Title]()
        func matches(_ name:String)->Bool {
            !name.isEmpty && name.compare(term,options:[.caseInsensitive,.diacriticInsensitive,.widthInsensitive],locale:.current) == .orderedSame
        }
        for t in items where (t.playable || t.type=="show") && seen.insert(t.id).inserted {
            if matches(t.name) || matches(t.originalTitle) {exact.append(t)}
            else if t.type=="episode" {episodes.append(t)}
            else {titles.append(t)}
        }
        return exact+titles+episodes
    }
    static func locate(_ episode:Title,show:Title,seasons:[Title],episodes:[Title])throws->SceneDetail {
        guard episode.type=="episode",show.type=="show",episode.seriesID==show.id,
              episode.library.isEmpty || show.library.isEmpty || episode.library==show.library
              else{throw PlexProblem.missing}
        let library=episode.library.isEmpty ? show.library:episode.library
        func allowed(_ title:Title)->Bool {
            library.isEmpty || title.library.isEmpty || title.library==library
        }
        let seasons=seasons.filter{$0.type=="season" && $0.parent==show.id && allowed($0)}
        let episodes=episodes.filter{$0.type=="episode" && $0.parent==episode.parent && $0.seriesID==show.id && allowed($0)}
        guard let index=seasons.firstIndex(where:{$0.id==episode.parent}),
              let picked=episodes.firstIndex(where:{sameEpisode(episode,$0)})
              else{throw PlexProblem.missing}
        var selected=SceneDetail(title:show)
        selected.seasons=seasons;selected.season=index
        selected.episodes=episodes;selected.episode=picked;selected.line=2
        return selected
    }
    static func sameEpisode(_ expected:Title,_ current:Title)->Bool {
        expected.type=="episode" && current.type=="episode" && expected.id==current.id &&
        expected.parent==current.parent && expected.seriesID==current.seriesID &&
        (expected.guid.isEmpty || expected.guid==current.guid)
    }
}

extension PlexAPI {
    // Use the selected episode, even for a watched item or a special. A series
    // poster uses Continue Watching instead. All reads use this viewer’s API.
    func episodeBrowser(_ item:Title) async throws ->SceneDetail {
        guard item.type=="episode",item.seriesID.numericKey,item.parent.numericKey else{throw PlexProblem.missing}
        try Task.checkCancellation()
        async let show=detail(item.seriesID)
        async let seasons=children(item.seriesID)
        async let episodes=children(item.parent)
        let page=try await Discovery.locate(item,show:show,seasons:seasons,episodes:episodes)
        try Task.checkCancellation()
        return page
    }

    func personalTitles(_ list:PersonalList) async throws->[Title] {
        let titles=try await favourites(list.refs.filter(\.isLocalItem).map(\.key))
        return list.resolve(titles)
    }

    // Ask only the chosen libraries. The general search hub can return other
    // libraries when given a section ID and can omit exact episode matches.
    func matches(_ term:String,in section:Section) async throws->[Title] {
        guard section.id.numericKey,!term.isEmpty else{throw PlexProblem.invalid}
        let year=term.count==4 && (1880...2199).contains(Int(term) ?? 0)
        var filters=[[String:String]]()
        if year {filters.append(["year":term])}
        filters.append(["title":term])
        if section.type=="show" {filters.append(["type":"4","title":term])}
        var output=[Title]()
        for filter in filters {
            var start=0
            while true {
                try Task.checkCancellation()
                let (batch,total)=try await page("/library/sections/\(section.id)/all",params:filter,start:start)
                let kind=filter["type"]=="4" ? "episode":section.type
                output+=batch.filter{$0.type==kind && ($0.library.isEmpty || $0.library==section.id)}
                start+=240
                if start>=total || batch.isEmpty {break}
            }
        }
        return output
    }
}
