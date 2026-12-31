import Foundation

// Discover IDs never become local rating keys or player URLs.
extension Title {
    var online:Bool {id.hasPrefix("discover.")}
    var discoverID:String? {
        let prefix="plex://"+type+"/"
        guard ["movie","show"].contains(type),guid.hasPrefix(prefix) else{return nil}
        let value=String(guid.dropFirst(prefix.count))
        return Discover.valid(value) ? value:nil
    }
    static func fromListing(_ d:Object)->Title? {Title(listing:d,key:d.s("ratingKey"))}
    private init?(listing d:Object,key:String) {
        info=ProgrammeInfo(d);release=d.s("originallyAvailableAt")
        type=d.s("type");guid=d.s("guid")
        let raw=d.s("title"),date=d.s("year"),suffix=" ("+date+")"
        name=date.numericKey && date.count==4 && raw.hasSuffix(suffix) && raw.count>suffix.count
            ? String(raw.dropLast(suffix.count)):raw
        guard Discover.valid(key),["movie","show"].contains(type),!name.isEmpty,
              guid=="plex://"+type+"/"+key else{return nil}
        id="discover."+key;library="";parent="";series="";seriesID=""
        still="";poster=d.s("thumb");art=d.s("art");summary=d.s("summary")
        year=d.s("year");badge=type=="show" ? "Series":"Movie"
        genres=d.many("Genre").map{$0.s("tag")}
        providerIDs=d.many("Guid").map{$0.s("id").replacingOccurrences(of:"://",with:":")}
        duration=Double(d.i("duration"))/1000;offset=0;watched=false;mediaCount=0;editions=[];markers=[];chapters=[]
    }
}
enum Service:String,CaseIterable {
    case netflix,stan,prime="amazon-prime-video",binge,max,abc="abc-iview",sbs="sbs-on-demand"
    case nine="9now",ten="tenplay",paramount="paramount-plus"
    var label:String {
        switch self {
        case .netflix:return "Netflix"
        case .stan:return "Stan"
        case .prime:return "Prime Video"
        case .binge:return "BINGE"
        case .max:return "HBO Max"
        case .abc:return "ABC iview"
        case .sbs:return "SBS On Demand"
        case .nine:return "9Now"
        case .ten:return "10"
        case .paramount:return "Paramount+"
        }
    }
    var isCatchUp:Bool { self == .nine || self == .ten }
    var catchUpStore:URL? {
        let id:String
        switch self {
        case .nine:id="542088539"
        case .ten:id="409289742"
        default:return nil
        }
        return URL(string:"itms-apps://itunes.apple.com/au/app/id"+id)
    }
    // Only ask about supported, declared schemes. A handler says nothing
    // about the viewer’s account or which programmes can open directly.
    var appURL:URL? {
        let scheme:String
        switch self {
        case .nine:scheme="ninenow"
        case .ten:scheme="tenplay"
        case .paramount:scheme="paramountplus"
        case .netflix:scheme="nflx"
        case .stan:scheme="stan"
        case .prime:scheme="aiv"
        case .binge:scheme="binge"
        case .abc:scheme="iview"
        case .sbs:scheme="sbsondemand"
        case .max:return nil
        }
        return URL(string:scheme+"://")
    }
    static func detected(canOpen:(URL)->Bool)->Set<Service> {
        Set(allCases.filter { $0.appURL.map(canOpen) == true })
    }
    static func picker(_ detected:Set<Service>)->[Service] {
        allCases.filter{detected.contains($0)} + allCases.filter{!detected.contains($0)}
    }
    func menuLabel(_ detected:Set<Service>)->String {
        detected.contains(self) ? label+"   ·   Detected":label
    }
    // Suggest the new, free broadcasters once. Never replace an explicit
    // Plex-only choice, remove saved tabs or assume a paid subscription.
    static func initialTabs(_ ids:[String]?,detected:Set<Service>)->[String]? {
        guard ids != [],!detected.isEmpty else{return nil}
        let base=ids?.filter{Service(rawValue:$0) != nil} ?? [Service.abc,.sbs].filter{detected.contains($0)}.map(\.rawValue)
        let added=[Service.nine,.ten].filter{detected.contains($0) && !base.contains($0.rawValue)}
        return base + added.map(\.rawValue)
    }
    static func selected(_ ids:[String]?)->[Service] {
        guard let ids else{return []}
        return allCases.filter{ids.contains($0.rawValue)}
    }
}
struct Offer {
    let service:Service
    private(set) var web:URL
    let app:URL?
    let free:Bool
    init?(_ o:Object) {
        let platform=o.s("platform")
        guard o.s("country")=="AU",["subscription","free"].contains(o.s("offerType")),
              let s=Service(rawValue:platform=="netflix-basic-with-ads" ? "netflix":platform) else{return nil}
        service=s;free=o.s("offerType")=="free"
        let tv=((o["platformInfo"] as? Object)?["tvOS"] as? Object)?.s("url") ?? ""
        if s == .prime {
            let prefix="aiv://play?gti=amzn1.dv.gti."
            let tail=String(tv.dropFirst(prefix.count))
            guard tv.hasPrefix(prefix),tail.count==36,let uuid=UUID(uuidString:tail) else{return nil}
            let value=uuid.uuidString.lowercased()
            app=URL(string:prefix+value)
            web=URL(string:"https://www.primevideo.com/detail?gti=amzn1.dv.gti."+value)!
            return
        }
        // Rebuild from strict provider paths. Drop attribution and never follow affiliate links.
        var link=o.s("platformUrl")
        // Plex sometimes wraps the public Paramount+ destination. Extract
        // one URL locally and subject it to the same exact host/path checks.
        if s == .paramount,let wrapper=URLComponents(string:link),wrapper.scheme=="https",
           wrapper.host=="paramountplus.qflm.net",wrapper.port==nil,wrapper.user==nil,wrapper.password==nil {
            let targets=wrapper.queryItems?.filter{$0.name=="u"} ?? []
            guard targets.count==1,let target=targets.first?.value else{return nil}
            link=target
        }
        guard let c=URLComponents(string:link),c.scheme=="https",c.user==nil,c.password==nil,
              c.port==nil,let host=c.host,c.percentEncodedHost==host else{return nil}
        let path=c.percentEncodedPath.replacingOccurrences(of:"%3A",with:":")
        guard path.count<420,!path.contains(".."),!path.contains("//"),
              path.range(of:"^/[a-zA-Z0-9_:/.-]+$",options:.regularExpression) != nil else{return nil}
        var appLink:URL?
        switch s {
        case .netflix:
            let number=String(path.split(separator:"/").last ?? "")
            guard host=="www.netflix.com",number.numericKey,["/au/title/"+number,"/title/"+number].contains(path) else{return nil}
            if tv.split(separator:"?").first=="nflx://www.netflix.com/watch/"+number {
                appLink=URL(string:"nflx://www.netflix.com/title/"+number)
            }
        case .stan:guard host=="www.stan.com.au",path.hasPrefix("/watch/"),path.count>7 else{return nil}
        case .binge:guard host=="binge.com.au",path.hasPrefix("/en-AU/show-detail/") else{return nil}
        case .max:guard host=="play.max.com",path.hasPrefix("/movie/") || path.hasPrefix("/show/") else{return nil}
        case .abc:guard host=="iview.abc.net.au",path.hasPrefix("/show/") || path.hasPrefix("/video/") else{return nil}
        case .sbs:guard host=="www.sbs.com.au",path.hasPrefix("/ondemand/") else{return nil}
        case .nine,.ten,.paramount:
            guard path.range(of:"^/[A-Za-z0-9_-]+(/[A-Za-z0-9_-]+)*/?$",options:.regularExpression) != nil else{return nil}
            let parts=path.split(separator:"/")
            let reserved:Set<String>=["account","accounts","login","logout","signin","signout","sign-in","sign-out","signup","register","settings","profile","activate","newpassword","subscribe","redirect","auth","help","support","privacy","terms","password","billing","manage","oauth","user","users","link","delete","reset"]
            guard !parts.contains(where:{reserved.contains($0.lowercased())}) else{return nil}
            switch s {
            case .nine:
                guard host=="www.9now.com.au",parts.count==1 ||
                    (parts.count==3 && parts[1].hasPrefix("season-") && parts[2].hasPrefix("episode-")) else{return nil}
            case .ten:guard ["10.com.au","10play.com.au"].contains(host),parts.count==1 || parts.count==3 else{return nil}
            case .paramount:
                let content=parts.dropFirst(parts.first=="au" ? 1:0)
                guard host=="www.paramountplus.com",content.count>=2,
                      content.first=="shows" || content.first=="movies" else{return nil}
            default:return nil
            }
        case .prime:return nil
        }
        guard let url=URL(string:"https://"+host+c.percentEncodedPath) else{return nil}
        app=appLink;web=url
    }
    static func choices(_ rows:[Object],preferred:[Service])->[Offer] {
        var map=[Service:Offer]()
        for o in rows.compactMap(Offer.init) where map[o.service]?.app==nil {map[o.service]=o}
        return preferred.compactMap{map[$0]}
    }
}
struct Discover {
    let api:PlexAPI
    static func valid(_ id:String)->Bool {
        id.utf8.count==24 && id.utf8.allSatisfy{(48...57).contains($0) || (97...102).contains($0)}
    }
    static func artwork(_ value:String,wide:Bool)->URL? {
        guard let c=URLComponents(string:value),c.scheme=="https",let h=c.host,
              ["metadata-static.plex.tv","image.tmdb.org","m.media-amazon.com"].contains(h),
              c.percentEncodedHost==h,c.user==nil,c.password==nil,c.port==nil,c.query==nil,c.fragment==nil,
              c.percentEncodedPath.count<400,!c.path.contains(".."),
              c.percentEncodedPath.range(of:"^/[a-zA-Z0-9_/@.-]+[.](jpg|png|jpeg|webp)$",options:.regularExpression) != nil else{return nil}
        var path=c.path
        if h=="image.tmdb.org" {path=path.replacingOccurrences(of:"/t/p/original/",with:wide ? "/t/p/w1280/":"/t/p/w500/")}
        return URL(string:"https://"+h+path)
    }
    private func read(_ path:String,_ params:[String:String]=[:]) async throws->Object {
        try Task.checkCancellation()
        var c=URLComponents()
        c.scheme="https";c.host="discover.provider.plex.tv";c.path=path
        if !params.isEmpty {c.queryItems=params.map{URLQueryItem(name:$0.key,value:$0.value)}}
        guard let url=c.url else{throw PlexProblem.invalid}
        let data=try await PlexAPI.fetch(url,client:api.server.client,token:api.server.token,timeout:6,
            headers:["X-Plex-Features":"external-media,indirect-media,hub-style-list","X-Plex-Language":"en"])
        guard data.count<4_000_000,let json=try JSONSerialization.jsonObject(with:data) as? Object,
              let result=json["MediaContainer"] as? Object else{throw PlexProblem.invalid}
        return result
    }
    func trailerExtras(_ id:String) async throws -> [Object] {
        guard Self.valid(id) else{throw PlexProblem.invalid}
        return try await read("/library/metadata/"+id+"/extras").many("Metadata")
    }
    func trailerIdentity(_ id:String) async throws -> Object {
        guard Self.valid(id),let row=try await read("/library/metadata/"+id,["includeGuids":"1"]).many("Metadata").first else{throw PlexProblem.missing}
        return row
    }
    func shelf(_ service:Service?) async throws->[Title] {
        let path=service.map{"/library/platforms/"+$0.rawValue+"/trend"} ?? "/library/sections/watchlist/all"
        let data=try await read(path,["includeExternalMedia":"1","includeGuids":"1","X-Plex-Container-Size":"50"])
        return data.many("Metadata").prefix(50).compactMap(Title.fromListing)
    }
    func find(_ term:String) async throws->[Title] {
        let data=try await read("/library/search",["query":term,"limit":"20","searchTypes":"movies,tv","includeMetadata":"1","includeGuids":"1","searchProviders":"discover"])
        let items=data.many("SearchResults").filter{$0.s("id")=="external"}.flatMap{$0.many("SearchResult")}
        return items.compactMap{($0["Metadata"] as? Object).flatMap(Title.fromListing)}
    }
    static func merge(_ local:[Title],_ online:[Title])->[Title] {
        var ids=Set(local.filter{$0.discoverID != nil}.map(\.guid))
        return local+online.filter{$0.online && ids.insert($0.guid).inserted}
    }
    func availability(_ title:Title,preferred:[Service]) async throws->[Offer] {
        guard let id=title.discoverID else{throw PlexProblem.invalid}
        let rows=try await read("/library/metadata/"+id+"/availabilities").many("Availability")
        return Offer.choices(rows,preferred:preferred)
    }
    func copies(_ title:Title) async throws->[Title] {
        guard title.discoverID != nil else{throw PlexProblem.invalid}
        return try await api.page("/library/all",params:["guid":title.guid],count:12).0.filter{$0.guid==title.guid && $0.type==title.type}
    }
    func metadata(_ title:Title) async ->Title {
        guard title.online,let id=title.discoverID,
              let row=try? await read("/library/metadata/"+id,["includeGuids":"1"]).many("Metadata").first,
              let item=Title.fromListing(row),item.guid==title.guid else{return title}
        return item
    }
}

extension Offer {
    // Construct title links only from the already validated provider path.
    // 9Now needs its web host in the scheme, while 10 uses show as the host.
    var catchUpTitle:URL? {
        let path=web.path.trimmingCharacters(in:CharacterSet(charactersIn:"/"))
        switch service {
        case .nine:
            return URL(string:"ninenow://www.9now.com.au/"+path)
        case .ten:
            guard path.range(of:"^show/[A-Za-z0-9_-]+/sh[A-Za-z0-9_-]+$",options:.regularExpression) != nil else{return nil}
            return URL(string:"tenplay://"+path)
        default:return nil
        }
    }
    // A generic app launch loses the title. Only offer that as a separate choice.
    @MainActor func openCatchUp(using open:(URL,Bool) async ->Bool) async throws ->Bool {
        guard service.isCatchUp else{return false}
        try Task.checkCancellation()
        if let title=catchUpTitle,await open(title,false){return true}
        var links=[web]
        if service == .ten {
            let path=web.path.trimmingCharacters(in:CharacterSet(charactersIn:"/"))
            links=["10.com.au","10play.com.au"].compactMap{URL(string:"https://"+$0+"/"+path)}
        }
        for link in links {
            try Task.checkCancellation()
            if await open(link,true){return true}
        }
        try Task.checkCancellation()
        return false
    }
}

// Only resolve a public Stan listing after the viewer chooses Stan. Never use a
// destination supplied in HTML. Construct the app link from matching numeric IDs.
extension Offer {
    static func stanProgramme(_ html:String,listing:URL)->URL? {
        guard listing.host=="www.stan.com.au",listing.scheme=="https",listing.path.hasPrefix("/watch/"),
              html.contains("<link rel=\"canonical\" href=\""+listing.absoluteString+"\""),
              let tag=html.range(of:"<article data-guid=\"[0-9]+\" data-path=\"/programs/[0-9]+\">",options:.regularExpression) else{return nil}
        let fields=html[tag].split(separator:"\"")
        guard fields.count==5,fields[3]=="/programs/"+fields[1],String(fields[1]).numericKey else{return nil}
        return URL(string:"https://play.stan.com.au/programs/"+fields[1])
    }
    // Discover can supply an arbitrary episode as the link for an entire series.
    // For a series, only ask the broadcaster to open the programme page.
    func resolved(forSeries:Bool=false) async ->Offer {
        // 10's /show/<slug>/<id> is already a show page. Preserve the ID.
        if service == .ten,web.pathComponents.count==4,
           ["show","shows","movie","movies"].contains(web.pathComponents[1].lowercased()) {return self}
        if service.isCatchUp,forSeries,web.pathComponents.count==4,let host=web.host,
           let page=URL(string:"https://"+host+"/"+web.pathComponents[1]) {
            var result=self
            result.web=page
            return result
        }
        guard service == .stan,web.host=="www.stan.com.au" else{return self}
        let request=URLRequest(url:web,timeoutInterval:5)
        guard let (data,reply)=try? await PlexAPI.session.data(for:request),
              (reply as? HTTPURLResponse)?.statusCode==200,reply.mimeType=="text/html",
              data.count<=2_000_000,let html=String(data:data,encoding:.utf8),
              let target=Self.stanProgramme(html,listing:web) else{return self}
        var result=self
        result.web=target
        return result
    }
}
