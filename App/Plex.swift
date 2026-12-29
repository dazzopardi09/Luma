import Foundation
import CryptoKit
import Security

typealias Object = [String:Any]
extension Dictionary where Key == String, Value == Any {
    func s(_ k:String) -> String { self[k] as? String ?? (self[k] as? NSNumber)?.stringValue ?? "" }
    func i(_ k:String) -> Int { Int(s(k)) ?? 0 }
    func many(_ k:String) -> [Object] { self[k] as? [Object] ?? [] }
}
extension String {
    var digest:String { SHA256.hash(data:Data(utf8)).map{String(format:"%02x",$0)}.joined() }
    var numericKey:Bool { !isEmpty && count < 20 && utf8.allSatisfy{(48...57).contains($0)} }
    var privateV4:Bool {
        let words=split(separator:".",omittingEmptySubsequences:false)
        let p=words.compactMap{UInt8($0)}
        guard p.count==4, p.map({String($0)}).joined(separator:".")==self else {return false}
        return p[0]==10 || (p[0]==192 && p[1]==168) || (p[0]==172 && (16...31).contains(p[1]))
    }
}
enum PlexProblem:Error,LocalizedError {
    case login, unavailable, invalid, declined, failed(Int), missing
    var errorDescription:String? {
        switch self {
        case .login:return "Plex needs a new sign-in. Link this Apple TV again."
        case .unavailable:return "Your Plex server is unavailable on this network. Check the server and Local Network access."
        case .invalid:return "Plex returned an unexpected response. Please try again."
        case .declined:return "No local Plex server was found for this account."
        case .failed(let status):return "Plex could not complete the request (HTTP \(status))."
        case .missing:return "This version is no longer available on your server. Choose another version."
        }
    }
}
struct PlexServer:Codable,Identifiable {
    let name:String,id:String,token:String,client:String,base:URL
    var tlsName:String?=nil
    var viewer:Viewer?=nil
    var address:String {
        guard let h=base.host else{return ""}
        if h.hasSuffix(".plex.direct"){return String(h.prefix(while:{$0 != "."})).replacingOccurrences(of:"-",with:".")}
        return h
    }
    func localTLS(_ name:String)->PlexServer? {
        // The host is supplied by the signed-in resource list or a trusted private installation.
        guard address.privateV4, let port=base.port, let url=URL(string:"https://"+address+":"+String(port)),
              Self.certName(name,for:address) else{return nil}
        return PlexServer(name:self.name,id:id,token:token,client:client,base:url,tlsName:name)
    }
    static func certName(_ name:String, for address:String)->Bool{
        let p=name.split(separator:".",omittingEmptySubsequences:false)
        guard address.privateV4, p.count==4, p[0]==address.replacingOccurrences(of:".",with:"-"),p[2]=="plex",p[3]=="direct",
              (32...64).contains(p[1].count),p[1].allSatisfy({$0.isHexDigit}) else{return false}
        return true
    }
    func validatedCredential(_ space:URLProtectionSpace)->URLCredential?{
        guard space.authenticationMethod==NSURLAuthenticationMethodServerTrust,let tlsName,base.scheme=="https",base.host==space.host,base.port==space.port,
              Self.certName(tlsName,for:space.host),let trust=space.serverTrust else{return nil}
        let policy=SecPolicyCreateSSL(true,tlsName as CFString)
        guard SecTrustSetPolicies(trust,policy)==errSecSuccess,SecTrustEvaluateWithError(trust,nil) else{return nil}
        return URLCredential(trust:trust)
    }
    var scope:String { (id+"|"+token).digest+(viewer.map{".person."+$0.id} ?? "") }
    static func allowed(_ u:URL)->Bool {
        guard let h=u.host, u.user==nil, u.password==nil, u.query==nil,u.fragment==nil,["","/"].contains(u.path),
            let port=u.port, (1...65535).contains(port) else{return false}
        if u.scheme=="https" && h.hasSuffix(".plex.direct") {
            let parts=h.split(separator:".")
            return parts.count==4 && parts[0].replacingOccurrences(of:"-",with:".").privateV4
        }
        return h.privateV4 && ["http","https"].contains(u.scheme)
    }
    func url(_ path:String, _ params:[String:String]=[:]) throws -> URL {
        guard Self.allowed(base), path.hasPrefix("/"),!path.hasPrefix("//"),!path.contains(".."),!path.contains("\\"),
              !path.contains("?"), !path.contains("#"),var c=URLComponents(url:base,resolvingAgainstBaseURL:false) else{throw PlexProblem.invalid}
        c.path=path
        if !params.isEmpty {c.queryItems=params.map{URLQueryItem(name:$0.key,value:$0.value)}}
        guard let result=c.url,result.host==base.host else{throw PlexProblem.invalid}
        return result
    }
}
struct Section:Hashable,Identifiable {
    let id:String,title:String,type:String
    init?(_ d:Object){
        id=d.s("key");title=d.s("title");type=d.s("type")
        guard id.numericKey,["movie","show"].contains(type) else{return nil}
    }
}
struct Track:Identifiable {
    let id:String,index:Int?,type:Int,label:String,codec:String,key:String
    let profile:String,extended:String,language:String,selected:Bool,primary:Bool,original:Bool
    let forced:Bool,commentary:Bool,hearingImpaired:Bool
    init(_ d:Object){
        let tags=[d.s("title"),d.s("displayTitle"),d.s("extendedDisplayTitle")].joined(separator:" ").lowercased()
        forced=d.i("forced")==1 || tags.contains("forced") || tags.contains("signs & songs") || tags.contains("signs and songs") || tags.contains("signs only")
        hearingImpaired=d.i("hearingImpaired")==1 || tags.contains("sdh") || tags.contains("hearing impaired") || tags.contains("closed captions")
        commentary=[d.s("title"),d.s("displayTitle"),d.s("extendedDisplayTitle")].joined(separator:" ").lowercased().contains("commentary")
        profile=d.s("profile").lowercased()
        extended=d.s("extendedDisplayTitle").lowercased()
        language=[d.s("languageCode"),d.s("languageTag"),d.s("language")].first{!$0.isEmpty}?.lowercased() ?? ""
        selected=d.i("selected")==1
        primary=d.i("default")==1
        original=d.i("original")==1
        id=d.s("id");index=Int(d.s("index"));type=d.i("streamType");codec=d.s("codec").lowercased();key=d.s("key")
        label=[d.s("displayTitle").isEmpty ? d.s("language"):d.s("displayTitle"),d.s("title"),codec.uppercased()].filter{!$0.isEmpty}.joined(separator:" · ")
    }
    var menuLabel:String {
        var values=[String]()
        for raw in label.components(separatedBy:" · ") {
            let value=raw.trimmingCharacters(in:.whitespacesAndNewlines)
            if !value.isEmpty,value.lowercased() != "off",!values.contains(where:{$0.caseInsensitiveCompare(value) == .orderedSame}) {
                values.append(value)
            }
        }
        if forced && !values.contains(where:{$0.localizedCaseInsensitiveContains("forced")}) {values.append("Forced")}
        return values.isEmpty ? "Track":values.joined(separator:" · ")
    }
    func menuLabel(in tracks:[Track])->String {
        let matches=tracks.filter{$0.type==type && $0.usable && $0.menuLabel==menuLabel}
        guard matches.count>1,let n=matches.firstIndex(where:{$0.id==id && $0.index==index}) else{return menuLabel}
        return menuLabel+"  ·  \(n+1) of \(matches.count)"
    }
    var usable:Bool {
        if type==2{return index != nil && ["truehd","dca","dts","opus","aac","flac","ac3","eac3"].contains(codec)}
        return type==3 && (index != nil || key.hasPrefix("/library/streams/")) && ["srt","subrip","ass","ssa","webvtt","mov_text","text","pgs","hdmv_pgs_subtitle","dvd_subtitle","vobsub"].contains(codec)
    }
}
struct Edition:Identifiable {
    let hasPreviews:Bool
    let id:String,part:String,path:String,quality:String,streams:[Track],container:String
    init?(_ d:Object){
        guard d.many("Part").count==1,let p=d.many("Part").first else{return nil}
        id=d.s("id");part=p.s("id");path=p.s("key");container=p.s("container")
        guard part.numericKey, path.hasPrefix("/library/parts/"+part+"/"),!path.contains("..") else{return nil}
        hasPreviews=p.s("indexes").split(separator:",").contains("sd")
        streams=p.many("Stream").map(Track.init)
        let v=p.many("Stream").first{$0.i("streamType")==1} ?? [:]
        let res=d.i("height")>=2000 || d.s("videoResolution")=="4k" ? "4K" : d.s("videoResolution").uppercased()
        let hdr=v.i("DOVIPresent")==1 ? "Dolby Vision" : (v.s("colorTrc").contains("2084") ? "HDR10":"")
        quality=[res,hdr,d.s("videoCodec").uppercased(),d.s("audioCodec").uppercased(),d.i("bitrate")>0 ? "\(d.i("bitrate")/1000) Mbps":""].filter{!$0.isEmpty}.joined(separator:"  ·  ")
    }
}
struct TimeMarker {
    let kind:String,start:Double,end:Double
    init?(_ data:Object,duration:Double) {
        kind=data.s("type")
        guard ["intro","credits","commercial"].contains(kind),
              let a=Int(data.s("startTimeOffset")),let b=Int(data.s("endTimeOffset")),
              a>=0,b>a,duration>0,Double(b)/1000<=duration+1 else{return nil}
        start=Double(a)/1000;end=min(duration,Double(b)/1000)
        guard start<end else{return nil}
    }
    func contains(_ time:Double)->Bool {time>=start && time<end}
}
struct Chapter { let title:String,seconds:Double,thumb:String }
struct ProgrammeInfo {
    var rating="",director="",cast="",certificate=""
    var total=0,completed=0
    init(_ d:Object=[:]) {
        let score=Double(d.s("audienceRating")) ?? Double(d.s("rating")) ?? 0
        if score.isFinite && (0.1...10).contains(score){rating=String(format:"%.1f",score)}
        director=d.many("Director").prefix(3).map{$0.s("tag")}.joined(separator:", ")
        cast=d.many("Role").prefix(6).map{$0.s("tag")}.joined(separator:", ")
        certificate=d.s("contentRating").split(separator:"/").last.map(String.init) ?? ""
        total=max(0,d.i("leafCount"))
        completed=min(total,max(0,d.i("viewedLeafCount")))
    }
}
struct Title:Identifiable {
    var info=ProgrammeInfo()
    var clearLogo=""
    var originalTitle=""
    private var showBackdrop=""
    // Only title artwork belongs on Continue Watching. The ordinary poster
    // field can fall back to an episode still when Plex has no show poster.
    var resumePoster:String {
        if type != "episode" {return poster}
        guard poster != still else{return ""}
        return poster
    }
    // Never substitute a scene for a series poster on a browsing surface.
    var libraryPoster:String {
        if type=="episode",seriesID.numericKey {
            if resumePoster.hasPrefix("/library/metadata/"+seriesID+"/thumb/"){return resumePoster}
            return "/library/metadata/"+seriesID+"/thumb"
        }
        return resumePoster
    }
    var resumeBackdrop:String {
        if type != "episode" {return art}
        if !showBackdrop.isEmpty && showBackdrop != still {return showBackdrop}
        guard seriesID.numericKey,art.hasPrefix("/library/metadata/"+seriesID+"/art"),art != still else{return ""}
        return art
    }
    var plays=0,lastWatched=0,ratedAt=0,personalRating=0.0
    var pickReason=""
    var providerIDs=[String]()
    var number=0,seasonNumber=0,release="",serverAddedAt=""
    var id:String,type:String,name:String,parent:String,series:String,seriesID:String,summary:String,year:String,
        poster:String,art:String,badge:String,library:String,genres:[String],editions:[Edition],chapters:[Chapter],duration:Double
    var guid:String,still:String,markers:[TimeMarker]
    let mediaCount:Int
    var watched:Bool
    var offset:Double
    var display:String { type=="episode" && !series.isEmpty ? series:name }
    var caption:String {type=="episode" ? badge+"   "+name : [year,badge].filter{!$0.isEmpty}.joined(separator:"   ·   ")}
    var playable:Bool {id.numericKey && ["movie","episode"].contains(type)}
    init?(_ d:Object){
        id=d.s("ratingKey");type=d.s("type");name=d.s("title")
        guard id.numericKey,["movie","show","episode","season"].contains(type), !name.isEmpty,
              !d.s("guid").hasPrefix("plex://vod/"), !d.s("key").contains("://") else{return nil}
        info=ProgrammeInfo(d)
        if type=="movie" || type=="show" {
            let original=d.s("originalTitle").trimmingCharacters(in:.whitespacesAndNewlines)
            if original.localizedCaseInsensitiveCompare(name) != .orderedSame {originalTitle=original}
        }
        plays=d.i("viewCount");lastWatched=d.i("lastViewedAt");ratedAt=d.i("lastRatedAt")
        personalRating=Double(d.s("userRating")) ?? 0
        providerIDs=d.many("Guid").map{$0.s("id").replacingOccurrences(of:"://",with:":")}
        clearLogo=d.many("Image").first{$0.s("type")=="clearLogo"}?.s("url") ?? ""
        number=d.i("index");seasonNumber=d.i("parentIndex");release=d.s("originallyAvailableAt")
        parent=d.s("parentRatingKey");series=d.s("grandparentTitle");seriesID=d.s("grandparentRatingKey")
        summary=d.s("summary");year=d.s("year");library=d.s("librarySectionID")
        poster=type=="episode" && !d.s("grandparentThumb").isEmpty ? d.s("grandparentThumb"):d.s("thumb")
        showBackdrop=d.s("grandparentArt")
        if showBackdrop==d.s("thumb") {showBackdrop=""}
        art=d.s("art").isEmpty ? d.s("grandparentArt"):d.s("art")
        duration=Double(d.i("duration"))/1000;offset=Double(d.i("viewOffset"))/1000;watched=(type=="show" || type=="season") && info.total>0 ? info.completed==info.total:d.i("viewCount")>0
        genres=d.many("Genre").map{$0.s("tag")}
        guid=d.s("guid");still=d.s("thumb");serverAddedAt=d.s("addedAt")
        let length=duration
        markers=d.many("Marker").compactMap{TimeMarker($0,duration:length)}.sorted{$0.start<$1.start}
        mediaCount=d.many("Media").count
        editions=d.many("Media").compactMap(Edition.init)
        chapters=d.many("Chapter").enumerated().map{n,c in Chapter(title:c.s("tag").isEmpty ? "Chapter \(n+1)":c.s("tag"),seconds:Double(c.i("startTimeOffset"))/1000,thumb:c.s("thumb"))}
        switch type {
        case "episode":badge="S\(d.i("parentIndex")) E\(d.i("index"))"
        case "show":badge=d.i("childCount")==1 ? "1 season":d.i("childCount")>0 ? "\(d.i("childCount")) seasons":"Series"
        default:badge=duration>0 ? "\(Int(duration/60)) min":d.s("contentRating")
        }
    }
}
final class NoRedirect:NSObject,URLSessionTaskDelegate {
    let endpoint:PlexServer?
    init(_ s:PlexServer?=nil){endpoint=s;super.init()}
    func urlSession(_ session:URLSession,didReceive challenge:URLAuthenticationChallenge,completionHandler:@escaping @Sendable (URLSession.AuthChallengeDisposition,URLCredential?)->Void){
        guard let endpoint,endpoint.tlsName != nil else{completionHandler(.performDefaultHandling,nil);return}
        guard let c=endpoint.validatedCredential(challenge.protectionSpace) else{completionHandler(.cancelAuthenticationChallenge,nil);return}
        completionHandler(.useCredential,c)
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping @Sendable (URLRequest?)->Void){completionHandler(nil)}
}
final class PlexAPI:@unchecked Sendable {
    static let session=makeSession(nil)
    private static func makeSession(_ server:PlexServer?)->URLSession{
        let c=URLSessionConfiguration.ephemeral
        c.urlCache=nil;c.httpCookieStorage=nil;c.urlCredentialStorage=nil
        c.timeoutIntervalForRequest=12;c.timeoutIntervalForResource=25;c.httpMaximumConnectionsPerHost=8
        return URLSession(configuration:c,delegate:NoRedirect(server),delegateQueue:nil)
    }
    let server:PlexServer
    let local:URLSession
    init(_ s:PlexServer){server=s;local=Self.makeSession(s)}
    #if LOCAL_COMPANION_TEST
    init(_ server:PlexServer, mock:URLSession) { self.server=server; local=mock }
    #endif
    deinit{local.invalidateAndCancel()}
    static func fetch(_ url:URL,client:String,token:String="",method:String="GET",timeout:Double=12,headers:[String:String]=[:],connection:URLSession?=nil) async throws ->Data{
        var r=URLRequest(url:url,timeoutInterval:timeout);r.httpMethod=method
        for (k,v) in ["Accept":"application/json","X-Plex-Product":"Luma TV","X-Plex-Client-Identifier":client,"X-Plex-Version":"1.0","X-Plex-Platform":"tvOS","X-Plex-Device":"Apple TV"].merging(headers,uniquingKeysWith:{_,b in b}){r.setValue(v,forHTTPHeaderField:k)}
        if !token.isEmpty {r.setValue(token,forHTTPHeaderField:"X-Plex-Token")}
        let (d,reply)=try await (connection ?? session).data(for:r)
        guard let http=reply as? HTTPURLResponse else{throw PlexProblem.invalid}
        if [401,403].contains(http.statusCode){throw PlexProblem.login}
        guard (200...299).contains(http.statusCode) else{throw PlexProblem.failed(http.statusCode)}
        return d
    }
    static func pin(_ client:String, id:Int?=nil) async throws ->Object {
        let path=id.map{"/\($0)"} ?? ""
        let d=try await fetch(URL(string:"https://plex.tv/api/v2/pins"+path)!,client:client,method:id==nil ? "POST":"GET")
        guard let p=try JSONSerialization.jsonObject(with:d) as? Object else{throw PlexProblem.invalid};return p
    }
    static func linkedName(_ client:String,token:String) async throws->String {
        let d=try await fetch(URL(string:"https://plex.tv/api/v2/user")!,client:client,token:token)
        guard let user=try JSONSerialization.jsonObject(with:d) as? Object else{throw PlexProblem.invalid}
        return try displayName(user)
    }
    static func displayName(_ user:Object) throws->String {
        for key in ["username","title","friendlyName"] {
            let s=user.s(key).trimmingCharacters(in:.whitespacesAndNewlines)
            if !s.isEmpty && !s.contains("@"){return String(s.prefix(60))}
        }
        throw PlexProblem.login
    }
    static func discover(_ client:String,token:String) async throws ->[PlexServer] {
        let d=try await fetch(URL(string:"https://plex.tv/api/v2/resources?includeHttps=1&includeRelay=0")!,client:client,token:token)
        guard let all=try JSONSerialization.jsonObject(with:d) as? [Object] else{throw PlexProblem.invalid}
        var choices=[PlexServer]()
        for m in all where m.s("provides").contains("server") && !m.s("accessToken").isEmpty && !m.s("clientIdentifier").isEmpty {
            for c in m.many("connections") where c.i("local")==1 && c.i("relay")==0 {
                let address=c.s("address"),port=c.i("port")
                var urls=[c.s("uri")]
                if address.privateV4 && port>0 {urls.append("http://\(address):\(port)")}
                for value in urls {
                    guard let u=URL(string:value),PlexServer.allowed(u),!choices.contains(where:{$0.base==u}) else{continue}
                    choices.append(PlexServer(name:m.s("name"),id:m.s("clientIdentifier"),token:m.s("accessToken"),client:client,base:u))
                }
            }
        }
        guard !choices.isEmpty else{throw PlexProblem.declined}
        return choices.sorted{$0.base.scheme=="https" && $1.base.scheme != "https"}
    }
    static func consolidate(_ choices:[PlexServer],preferred:String?)->[PlexServer] {
        var seen=Set<String>()
        return choices.sorted{ a,b in
            func score(_ s:PlexServer)->Int{(s.address==preferred ? 10:0)+(s.base.scheme=="https" ? 2:0)}
            return score(a)>score(b)
        }.filter{seen.insert($0.id).inserted}
    }
    func verify() async throws {
        let d=try await Self.fetch(server.url("/identity"),client:server.client,timeout:5,connection:local)
        guard let j=try JSONSerialization.jsonObject(with:d) as? Object,(j["MediaContainer"] as? Object)?.s("machineIdentifier")==server.id else {throw PlexProblem.unavailable}
    }
    func data(_ path:String,_ params:[String:String]=[:],headers:[String:String]=[:]) async throws ->Data{
        try await Self.fetch(server.url(path,params),client:server.client,token:server.token,headers:headers,connection:local)
    }
    func container(_ path:String,_ params:[String:String]=[:],headers:[String:String]=[:]) async throws ->Object{
        let d=try await data(path,params,headers:headers)
        guard let b=try JSONSerialization.jsonObject(with:d) as? Object,let result=b["MediaContainer"] as? Object else { throw PlexProblem.invalid }
        return result
    }
    func sections() async throws ->[Section] {
        try await container("/library/sections").many("Directory").compactMap(Section.init).filter{server.viewer?.allows($0.id) != false}
    }
    func page(_ path:String,params:[String:String]=[:],start:Int=0,count:Int=240) async throws ->([Title],Int){
        let d=try await container(path,params,headers:["X-Plex-Container-Start":"\(start)","X-Plex-Container-Size":"\(count)"])
        let entries=d.many("Metadata");let titles=decoded(d)
        return (titles,d.i("totalSize")>0 ? d.i("totalSize"):entries.count)
    }
    func catalog(_ section:String) async throws ->[Title] {
        guard section.numericKey else{throw PlexProblem.invalid}
        var out=[Title](),start=0
        repeat {
            try Task.checkCancellation()
            let (a,total)=try await page("/library/sections/\(section)/all",params:["sort":"titleSort:asc","includeGuids":"1"],start:start)
            out+=a;start+=240
            if a.isEmpty || start>=total || a.count>=total {break}
        }while true
        return out
    }
    func recent(_ section:String) async throws ->[Title] {
        try await page("/library/sections/\(section)/all",params:["sort":"addedAt:desc"],count:18).0.prefix(18).map{$0}
    }
    func continuing() async throws ->[Title] {
        if server.viewer != nil {
            let ids=history.pending
            let items=try await favourites(ids)
            return ids.compactMap{id in items.first{$0.id==id && $0.offset>0}}
        }
        let r=try await container("/hubs/continueWatching",["count":"25"])
        return (r.many("Hub").flatMap{$0.many("Metadata")}+r.many("Metadata")).compactMap(Title.init).filter{$0.playable}
    }
    func detail(_ id:String) async throws ->Title {
        guard id.numericKey,let t=decoded(try await container("/library/metadata/"+id,["includeChapters":"1","includeMarkers":"1"])).first,t.id==id else {throw PlexProblem.missing}
        return t
    }
    func children(_ id:String) async throws ->[Title] {
        guard id.numericKey else{throw PlexProblem.invalid}
        let path="/library/metadata/"+id+"/children"
        var (a,total)=try await page(path)
        var start=240
        while start<total {let next=try await page(path,start:start);if next.0.isEmpty{break};a+=next.0;start+=240}
        return a
    }
    func image(_ key:String,width:Int,height:Int) async throws ->Data {
        guard key.hasPrefix("/library/"),!key.contains("?"),!key.contains("..") else{throw PlexProblem.invalid}
        return try await data("/photo/:/transcode",["width":"\(width)","height":"\(height)","minSize":"1","upscale":"1","url":key],headers:["Accept":"image/jpeg"])
    }
    func timeline(_ title:Title,edition:Edition,seconds:Double,state:String,session:String) async throws {
        guard server.viewer==nil,title.playable,seconds.isFinite,seconds>=0,title.duration>0 else{return}
        let p=["ratingKey":title.id,"key":"/library/metadata/"+title.id,"time":"\(Int(min(seconds,title.duration)*1000))","duration":"\(Int(title.duration*1000))","state":state,"mediaId":edition.id,"partId":edition.part,"hasMDE":"1","playbackTime":"\(Int(seconds*1000))"]
        _=try await data("/:/timeline",p,headers:["X-Plex-Session-Identifier":session])
    }
}
