import Foundation

struct TrailerClip: Identifiable {
    let id = UUID()
    let url: URL
    let seconds: Int
}

struct TrailerLink {
    let video: String
    let channel: String
    let title: String
    let rank: Int
    var url: URL { URL(string: "https://www.youtube.com/watch?v=" + video)! }
}

enum TrailerAction {
    case preview(TrailerClip)
    case youtube(TrailerLink)
    case phoneSearch(URL)

    var name: String {
        switch self {
        case .preview: return "Play in Luma"
        case .youtube: return "Watch trailer on YouTube"
        case .phoneSearch: return "Search YouTube on your phone"
        }
    }
    var detail: String {
        switch self {
        case .preview(let clip): return DisplayTime.format(Double(clip.seconds)) + "   ·   Plex trailer   ·   Returns here when it ends"
        case .youtube(let link): return link.channel + "   ·   " + link.title
        case .phoneSearch: return "Scan a code with the title and year filled in"
        }
    }
    var icon: String {
        switch self {
        case .preview: return "play.fill"
        case .youtube: return "arrow.up.forward.app"
        case .phoneSearch: return "qrcode"
        }
    }
}

struct TrailerMenu {
    let title: String
    let rows: [TrailerAction]
    var cursor = 0
    var scan: URL?
    var scanTerm:String? {
        guard let scan,scan.path=="/results" else{return nil}
        return URLComponents(url:scan,resolvingAgainstBaseURL:false)?.queryItems?.first{$0.name=="search_query"}?.value
    }
    var selection: String {
        if let term=scanTerm {return "Scan to search YouTube for "+term+". Back to trailers"}
        if scan != nil {return "Scan to open the trailer. Back to trailers"}
        let row = rows[cursor]
        return row.name + ", " + row.detail
    }
    init(_ item: Title, clip: TrailerClip?, link: TrailerLink?) {
        title = item.name
        var items = [TrailerAction]()
        if let clip { items.append(.preview(clip)) }
        if let link { items.append(.youtube(link)) }
        var c = URLComponents(string: "https://www.youtube.com/results")!
        let kind = item.type == "show" ? "series season 1" : "movie"
        let year = item.year.numericKey && item.year.count == 4 ? item.year : ""
        let term = [String(item.name.prefix(110)),year,kind,"official trailer"].filter{!$0.isEmpty}.joined(separator:" ")
        c.queryItems = [URLQueryItem(name:"search_query",value:term)]
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B")
        items.append(.phoneSearch(c.url!))
        rows = items
    }
    mutating func move(_ direction: Direction) {
        guard scan == nil else {return}
        if direction == .up {cursor = max(0, cursor-1)}
        if direction == .down {cursor = min(rows.count-1, cursor+1)}
    }
}

// No title-only lookups, external credentials or media scraping. Only the explicitly
// selected title is looked up. Recoverable failures leave a manual search option.
struct TrailerDirectory {
    let api: PlexAPI

    static func imdb(_ item:Title, metadata:Object) -> String? {
        guard metadata.s("type") == item.type,
              item.online ? metadata.s("ratingKey") == item.discoverID : metadata.s("ratingKey") == item.id,
              !item.guid.isEmpty,metadata.s("guid") == item.guid else{return nil}
        let ids = Set(metadata.many("Guid").map{$0.s("id")}.filter{$0.hasPrefix("imdb://")})
        guard ids.count == 1,let raw = ids.first else{return nil}
        let id = String(raw.dropFirst(7))
        guard id.hasPrefix("tt"),(9...12).contains(id.utf8.count),String(id.dropFirst(2)).numericKey else{return nil}
        return id
    }
    static func words(_ text:String) -> String {
        text.folding(options:[.diacriticInsensitive,.caseInsensitive],locale:Locale(identifier:"en_US_POSIX"))
            .lowercased().split{!$0.isLetter && !$0.isNumber}.joined(separator:" ")
    }
    static func native(_ item:Title, extras:[Object]) -> TrailerClip? {
        guard let id=item.discoverID else{return nil}
        let label=words(item.name)
        guard !label.isEmpty else{return nil}
        // Deliberately ignore clips, featurettes, ads, later seasons, red-band and
        // mismatched extras. Prefer the standard full trailer to regional variants.
        let endings=["","official trailer","trailer","trailer 1","australia trailer 1","international trailer 1","trailer 2","australia trailer 2"]
        var best:(Int,TrailerClip)?
        for entry in extras.prefix(80) {
            let clipID=entry.s("ratingKey"), length=entry.i("duration")/1000
            guard entry.s("type")=="clip",entry.s("subtype")=="trailer",entry.i("extraType")==1,
                  entry.s("primaryGuid")==item.guid,Discover.valid(clipID),
                  entry.s("guid")=="plex://clip/"+clipID,
                  entry.s("key")=="/library/metadata/"+id+"/extras/"+clipID,
                  (60...300).contains(length),entry.i("redBand")==0 else{continue}
            let name=words(entry.s("title"))
            guard let rank=endings.firstIndex(where:{ name == ($0.isEmpty ? label:label+" "+$0) }),
                  rank < (best?.0 ?? Int.max) else{continue}
            for media in entry.many("Media") {
                guard media.s("videoCodec")=="h264",media.s("audioCodec")=="aac",
                      let url=licensedURL(media.s("url")) else{continue}
                best=(rank,TrailerClip(url:url,seconds:length));break
            }
        }
        return best?.1
    }
    static func licensedURL(_ raw:String) -> URL? {
        guard raw.utf8.count<2048,let c=URLComponents(string:raw),c.scheme=="https",
              c.host=="video.internetvideoarchive.net",c.percentEncodedHost==c.host,
              c.port==nil,c.user==nil,c.password==nil,c.fragment==nil,c.percentEncodedPath=="/video.mp4",
              let fields=c.queryItems,Set(fields.map(\.name))==["cmd","customerid","publishedid","fmt","e","h"],
              fields.count==6,fields.allSatisfy({ field in
                  guard let text=field.value else{return false}
                  if field.name=="h" {return text.count==32 && text.allSatisfy{$0.isHexDigit}}
                  return text.numericKey
              }) else{return nil}
        return c.url
    }

    // The shared session refuses redirects. Only follow the known Cinemeta
    // migration once, for this exact IMDb ID and media type. No Plex headers.
    static func catalogRedirect(from url:URL,location:String,status:Int)->URL? {
        guard [301,302,307,308].contains(status),url.host=="v3-cinemeta.strem.io",
              url.absoluteString=="https://v3-cinemeta.strem.io"+url.path,
              url.path.range(of:"^/meta/(movie|series)/tt[0-9]{7,10}[.]json$",options:.regularExpression) != nil,
              location=="https://cinemeta-live.strem.io"+url.path else{return nil}
        return URL(string:location)
    }
    static func validVideoID(_ s:String)->Bool {
        s.utf8.count==11 && s.utf8.allSatisfy{(48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0==45 || $0==95}
    }
    static func watchID(_ url:URL)->String? {
        let prefix="https://www.youtube.com/watch?v="
        let raw=url.absoluteString
        guard raw.hasPrefix(prefix) else{return nil}
        let id=String(raw.dropFirst(prefix.count))
        return validVideoID(id) ? id:nil
    }
    static func videoIDs(_ data:Object, imdb:String, kind:String) -> [String] {
        guard let m=data["meta"] as? Object,m.s("id")==imdb,m.s("imdb_id")==imdb,m.s("type")==kind else{return []}
        var result=[String]()
        for row in m.many("trailers") where row.s("type")=="Trailer" {
            let s=row.s("source")
            guard validVideoID(s),!result.contains(s) else{continue}
            result.append(s)
            if result.count==6 {break}
        }
        return result
    }
    // Match the actual YouTube handle from oEmbed, never a display name or an
    // uploader's use of "official". Other uploads remain available via search.
    static let publishers:Set<String> = [
        "sonypictures","netflix","warnerbros","universalpictures","paramountpictures",
        "disney","pixar","marvel","20thcenturystudios","searchlightpictures","a24",
        "lionsgatemovies","focusfeatures","primevideo","appletv","hbo","max","hulu",
        "starz","paramountplus","peacock","stanaustralia","netflixanz","disneyplus",
        "fxnetworks","marvelentertainment","dreamworks","illumination","sonypicturesaus",
        "madmanfilms","miff","roadshowfilms","studiocanalaustralia","transmissionfilms"
    ]
    static func upload(_ data:Object, video:String, item:Title) -> TrailerLink? {
        let channel=data.s("author_name"),name=data.s("title")
        let prefix="https://www.youtube.com/@"
        let account=data.s("author_url")
        guard validVideoID(video),data.s("type")=="video",account.hasPrefix(prefix),
              publishers.contains(String(account.dropFirst(prefix.count)).lowercased()),
              (1...72).contains(channel.count),(1...180).contains(name.count) else{return nil}
        let label=words(item.name),text=words(name)
        guard !label.isEmpty,text.hasPrefix(label+" ") else{return nil}
        var rest=String(text.dropFirst(label.count+1))
        // A related film or a later season can be supplied under the same ID.
        // Accept a complete trailer descriptor, never just the title prefix.
        let author=words(channel)
        if !author.isEmpty && rest.hasSuffix(" "+author) {rest=String(rest.dropLast(author.count+1))}
        if item.year.count==4 && item.year.numericKey && rest.hasPrefix(item.year+" ") {
            rest=String(rest.dropFirst(5))
        }
        if item.type=="show" {
            for prefix in ["season 1 ","season one ","series 1 "] where rest.hasPrefix(prefix) {
                rest=String(rest.dropFirst(prefix.count));break
            }
        }
        guard rest.range(of:"^(official )?(final |main |international |theatrical |australian )?trailer( [123])?( hd| 4k)?$",options:.regularExpression) != nil else{return nil}
        let tokens=rest.split(separator:" ").map(String.init)
        var score=tokens.contains("official") ? 0:4
        if tokens.contains("2") || tokens.contains("3"){score += 2}
        if tokens.contains("final") || tokens.contains("international"){score += 1}
        return TrailerLink(video:video,channel:channel,title:name,rank:score)
    }
    private static func publicJSON(_ url:URL,limit:Int) async throws -> Object {
        try Task.checkCancellation()
        var req=URLRequest(url:url,timeoutInterval:4)
        req.setValue("application/json",forHTTPHeaderField:"Accept")
        var (data,res)=try await PlexAPI.session.data(for:req)
        if let response=res as? HTTPURLResponse,
           let location=response.value(forHTTPHeaderField:"Location"),
           let dest=catalogRedirect(from:url,location:location,status:response.statusCode) {
            try Task.checkCancellation()
            req.url=dest
            (data,res)=try await PlexAPI.session.data(for:req)
        }
        guard (res as? HTTPURLResponse)?.statusCode==200,data.count<=limit,
              let json=try JSONSerialization.jsonObject(with:data) as? Object else{throw PlexProblem.invalid}
        return json
    }
    private func clip(_ item:Title) async -> TrailerClip? {
        guard let id=item.discoverID,
              let extras=try? await Discover(api:api).trailerExtras(id) else{return nil}
        return Self.native(item,extras:extras)
    }
    private func studio(_ item:Title) async -> TrailerLink? {
        let metadata:Object?
        if item.online,let id=item.discoverID {
            metadata=try? await Discover(api:api).trailerIdentity(id)
        }else if item.id.numericKey {
            metadata=try? await api.container("/library/metadata/"+item.id).many("Metadata").first
        }else{return nil}
        guard let metadata,let imdb=Self.imdb(item,metadata:metadata) else{return nil}
        let kind=item.type=="movie" ? "movie":"series"
        guard let url=URL(string:"https://v3-cinemeta.strem.io/meta/"+kind+"/"+imdb+".json"),
              let json=try? await Self.publicJSON(url,limit:4_000_000) else{return nil}
        let ids=Self.videoIDs(json,imdb:imdb,kind:kind)
        return await withTaskGroup(of:TrailerLink?.self){ group in
            for video in ids {
                group.addTask {
                    var c=URLComponents(string:"https://www.youtube.com/oembed")!
                    c.queryItems=[URLQueryItem(name:"url",value:"https://www.youtube.com/watch?v="+video),URLQueryItem(name:"format",value:"json")]
                    guard let url=c.url,let data=try? await Self.publicJSON(url,limit:64_000) else{return nil}
                    return Self.upload(data,video:video,item:item)
                }
            }
            var results=[TrailerLink]()
            for await value in group {if let value {results.append(value)}}
            return results.min{($0.rank,$0.video)<($1.rank,$1.video)}
        }
    }
    func menu(_ item:Title) async throws -> TrailerMenu {
        guard ["movie","show"].contains(item.type) else{throw PlexProblem.invalid}
        async let inside=clip(item)
        async let external=studio(item)
        let result=await TrailerMenu(item,clip:inside,link:external)
        try Task.checkCancellation()
        return result
    }
}
