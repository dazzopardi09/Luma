import Foundation

enum SportGroup:String,CaseIterable {
    case now="On now",plex="Plex Live TV",stan="Stan Sport",international="International",stars="Saved"
}

// Plex's HDHomeRun lineup supplies channel names, but no sports category.
// Match the network at the start of the name, never arbitrary programme text.
enum SportNetwork {
    case regular,stan
    static func names(_ name:String)->(region:String,station:String) {
        if name.count>4,name.prefix(2).allSatisfy({$0.isASCII && $0.isLetter}),
           name.dropFirst(2).first==":" {
            return (String(name.prefix(2)),String(name.dropFirst(3)).trimmingCharacters(in:.whitespaces))
        }
        return ("",name)
    }
    private static let networks=[
        "FOX CRICKET","FOX SPORTS","FOX LEAGUE","FOX FOOTY","FOX SOCCER","FOX MOTOSPORT",
        "SKY SPORTS","SKY SPORT","SKY ESPN","SKY BUNDESLIGA","SKY DAZN","SKY EUROSPORT",
        "TNT SPORTS","PREMIER SPORTS","CBS SPORTS","NBC SPORTS","FUBO SPORTS","TVM SPORTS+",
        "ESPN","ESPN2","ESPNEWS","ESPNU","EUROSPORT","DAZN","ZONA DAZN","RAI SPORT",
        "LALIGA TV","MUTV","OPTUS SPORT","STAN SPORT"
    ]
    static func match(_ name:String)->Self? {
        let n=names(name).station
        guard !n.contains("BOX OFFICE"),!n.contains("PPV"),!n.contains("PAY PER VIEW") else{return nil}
        if n.hasPrefix("STAN "),String(n.dropFirst(5)).numericKey {return .stan}
        if n.contains("BEIN") || n.contains("FOXTEL") {return nil}
        guard networks.contains(where:{n==$0 || n.hasPrefix($0+" ")}) else{return nil}
        return .regular
    }
}

enum SportsApp:Int,CaseIterable,Identifiable {
    case stan
    var id:Int {rawValue}
    var title:String {"Stan Sport"}
    var url:URL {URL(string:"https://play.stan.com.au/sport")!}
    var web:URL {URL(string:"https://www.stan.com.au/watch/sport")!}

}

struct SportShow:Equatable {
    let title:String,start:Int,end:Int
    var offAir:Bool {
        let s=title.lowercased()
        return ["channel off air","channel off-air","no game today","sendepause","nessun evento in onda","signing off","off air","off-air","no match today","no event","no programme","no information","no program","channel offline","test pattern"].contains{ s.hasPrefix($0) }
    }
    var live:Bool {title.uppercased().hasPrefix("LIVE:") || title.uppercased().hasPrefix("LIVE - ")}
    func time(_ seconds:Int)->String {
        Date(timeIntervalSince1970:Double(seconds)).formatted(date:.omitted,time:.shortened)
    }
    var interval:String {time(start)+" – "+time(end)}
}

struct SportChannel:Identifiable {
    let number:String,name:String,network:SportNetwork
    var shows=[SportShow]()
    var id:String {number+"|"+name}
    var region:String {SportNetwork.names(name).region}
    var label:String {
        let n=SportNetwork.names(name).station
        let acronyms:Set<String>=["ESPN","ESPN2","ESPNEWS","ESPNU","CBS","NBC","F1","F1®","TNT","DAZN","RAI","MUTV","TVM","HD","4K","UK","US","USA","ARG","MX"]
        return n.split(separator:" ").map { word in
            let part=String(word)
            if part=="LALIGA" {return "LaLiga"}
            return acronyms.contains(part) ? part:part.capitalized
        }.joined(separator:" ")
    }
    var channelInfo:String {region.isEmpty ? "Ch "+number:"Ch "+number+"  ·  "+region}
    func action(_ time:Int)->String {
        if available(time) {return "Select to watch"}
        return next(time) == nil ? "Off air":"Select for start time"
    }
    func offAirNote(_ time:Int,guideMissing:Bool)->String {
        if next(time) != nil {return "Upcoming event"}
        return guideMissing ? "Guide unavailable":"No event listed in the next six hours"
    }
    func current(_ time:Int)->SportShow? {shows.last{$0.start<=time && $0.end>time}}
    func next(_ time:Int)->SportShow? {shows.first{$0.start>time && !$0.offAir}}
    func available(_ time:Int)->Bool {
        if let event=current(time){return !event.offAir}
        return network != .stan
    }
}

// Keep the guide and focus independent of delivery. A refresh may reorder stations.
struct SportsBoard {
    var all=[SportChannel]()
    var stars=Set<String>()
    var now=Int(Date().timeIntervalSince1970)
    var tab=SportGroup.now
    enum Area {case filters,stations,links}
    var area=Area.filters
    var index=0,link=0
    var loading=true,failed=false,guideMissing=false
    var rows:[SportChannel] {
        switch tab {
        case .now:
            let airing=all.filter{$0.current(now) != nil && $0.available(now)}
            return airing.filter{$0.current(now)?.live==true} + airing.filter{$0.current(now)?.live != true}
        case .plex:return all
        case .stars:return all.filter{stars.contains($0.id)}
        case .stan:return all.filter{$0.network == .stan && ($0.available(now) || $0.next(now) != nil)}
        case .international:return all.filter{!$0.region.isEmpty && $0.region != "AU"}
        }
    }
    var station:SportChannel? {let list=rows;return list.indices.contains(index) ? list[index]:nil}
    var tabIndex:Int {SportGroup.allCases.firstIndex(of:tab)!}
    var linkTitle:String {SportsApp(rawValue:link)?.title ?? "Refresh guide"}
    var selection:String {
        switch area {
        case .links:return linkTitle
        case .filters:return tab.rawValue
        case .stations:
            guard let c=station else{return tab.rawValue}
            let spoken=c.label+", channel "+c.number
            if c.available(now) {
                if let event=c.current(now) {return spoken+", "+event.title+", "+event.interval+", Select to watch"}
                return spoken+", Guide unavailable, Select to watch channel"
            }
            if let upcoming=c.next(now) {
                return spoken+", Upcoming event, "+upcoming.title+", Starts "+upcoming.time(upcoming.start)
            }
            if guideMissing {return spoken+", Guide unavailable, Try Refresh guide"}
            return spoken+", Off air, "+c.offAirNote(now,guideMissing:false)
        }
    }
    mutating func refresh(_ items:[SportChannel],time:Int,guideMissing:Bool=false){
        self.guideMissing=guideMissing
        let id=station?.id
        all=items;now=time;loading=false;failed=false
        index=rows.firstIndex{$0.id==id} ?? min(index,max(0,rows.count-1))
        if rows.isEmpty && area == .stations {area = .filters}
    }
    mutating func toggle()->Bool? {
        guard area == .stations,let c=station else{return nil}
        let added=stars.insert(c.id).inserted
        if !added {stars.remove(c.id)}
        index=min(index,max(0,rows.count-1))
        if rows.isEmpty {area = .filters}
        return added
    }
    mutating func enter(){
        if !rows.isEmpty {area = .stations}
        else {area = .links;link=0}
    }
    // Return true only at the left boundary so Right never jumps into the sidebar.
    mutating func move(_ d:Direction)->Bool {
        switch area {
        case .filters:
            let tabs=SportGroup.allCases
            if d == .left && tabIndex==0 {return true}
            if d == .right && tabIndex==tabs.count-1 {area = .links;return false}
            if d == .right || d == .left {tab=tabs[tabIndex+(d == .left ? -1:1)];index=0}
            if d == .down {enter()}
        case .stations:
            if d == .left {return true}
            if d == .up {if index==0 {area = .filters}else{index-=1}}
            if d == .down {index=min(index+1,max(0,rows.count-1))}
            if d == .right {area = .links}
        case .links:
            if d == .left {area=rows.isEmpty ? .filters:.stations}
            if d == .right {return false}
            if d == .down {link=min(SportsApp.allCases.count,link+1)}
            if d == .up {if link==0 {area = .filters}else{link-=1}}
        }
        return false
    }
}

struct SportsDVR {
    let origin:String,device:String,guide:String,dvrID:String
    let enabled:[String:String]
    init?(_ d:Object,server:PlexServer) {
        guard server.viewer==nil,server.address.privateV4,d.s("key").numericKey,
              d.s("epgIdentifier")=="tv.plex.providers.epg.xmltv:"+d.s("key") else{return nil}
        let root="http://"+server.address+":9191"
        guard let dev=d.many("Device").first(where:{
            $0.s("state")=="enabled" && $0.s("status")=="alive" && $0.s("model")=="Dispatcharr HDHomeRun" &&
            $0.s("uri")==root+"/hdhr" && $0.s("key").numericKey
        }) else{return nil}
        dvrID=d.s("key");origin=root;device=dev.s("key");guide=d.s("epgIdentifier")
        var mapping=[String:String]()
        for m in dev.many("ChannelMapping") where m.i("enabled")==1 && m.s("channelKey").numericKey && m.s("deviceIdentifier").numericKey {
            mapping[m.s("channelKey")]=m.s("deviceIdentifier")
        }
        enabled=mapping
    }
    static func normal(_ s:String)->String {s.trimmingCharacters(in:.whitespacesAndNewlines).uppercased()}
    func stations(_ list:[Object],_ events:[Object])->[SportChannel] {
        var keyed=[String:SportChannel]()
        for item in list {
            let name=Self.normal(item.s("name")),number=item.s("identifier")
            guard item.s("drm")=="0",number.numericKey,Int(number) != nil,enabled[item.s("key")]==number,
                  let network=SportNetwork.match(name) else{continue}
            keyed[number]=SportChannel(number:number,name:name,network:network)
        }
        for event in events {
            let title=String(event.s("title").trimmingCharacters(in:.whitespacesAndNewlines).prefix(180))
            guard !title.isEmpty else{continue}
            for media in event.many("Media") {
                let n=media.s("channelIdentifier")
                guard let c=keyed[n],Self.normal(media.s("channelCallSign"))==c.name else{continue}
                let start=media.i("beginsAt"),end=media.i("endsAt")
                guard start>0,end>start,end-start<=172800 else{continue}
                keyed[n]?.shows.append(SportShow(title:title,start:start,end:end))
            }
        }
        return keyed.values.map{c in
            var v=c;v.shows.sort{$0.start<$1.start};return v
        }.sorted{Int($0.number)! < Int($1.number)!}
    }
    func request(_ station:SportChannel,lineup:[Object])throws->URL {
        let prefix=origin+"/proxy/ts/stream/"
        guard let row=lineup.first(where:{$0.s("GuideNumber")==station.number && Self.normal($0.s("GuideName"))==station.name})
        else{throw PlexProblem.missing}
        let raw=row.s("URL"),key=String(raw.dropFirst(prefix.count).prefix(36))
        guard UUID(uuidString:key) != nil,raw==prefix+key+"?output_format=mpegts",
              let url=URL(string:prefix+key+"?output_format=hls") else{throw PlexProblem.invalid}
        return url
    }
}

struct SportSession {
    let playlist:URL
    private let stop:URL?
    private let relay:PlexSportStream?
    init(playlist:URL,relay:PlexSportStream) {
        self.playlist=playlist;self.relay=relay;stop=nil
    }
    init(origin:String,reply:HTTPURLResponse)throws {
        guard [302,307].contains(reply.statusCode),let token=reply.value(forHTTPHeaderField:"X-Dispatcharr-Session-Token"),
              (24...80).contains(token.utf8.count),token.utf8.allSatisfy({(65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0==45 || $0==95}),
              let location=reply.value(forHTTPHeaderField:"Location") else{throw PlexProblem.invalid}
        let path="/proxy/hls/"+token+"/index.m3u8"
        guard location==path || location==origin+path,let url=URL(string:origin+path),
              let end=URL(string:origin+"/api/proxy/hls/sessions/"+token+"/") else{throw PlexProblem.invalid}
        playlist=url;stop=end;relay=nil
    }
    func close(using connection:URLSession=PlexAPI.session) async {
        if let relay {await relay.stop();return}
        guard let stop else{return}
        var r=URLRequest(url:stop,timeoutInterval:5)
        r.httpMethod="DELETE"
        _ = try? await connection.data(for:r)
    }
}

struct SportsFeed {
    let api:PlexAPI
    var tuner=PlexAPI.session
    func load(time:Int,guide:Bool=true)async throws->(SportsDVR,[SportChannel],Bool){
        guard api.server.viewer==nil else{throw PlexProblem.declined}
        let response=try await api.container("/livetv/dvrs")
        guard let dvr=response.many("Dvr").compactMap({SportsDVR($0,server:api.server)}).first else{throw PlexProblem.missing}
        let list=try await api.container("/media/grabbers/devices/"+dvr.device+"/channels")
        var events=[Object]()
        if guide {
            if let r=try? await api.container("/"+dvr.guide+"/grid",["beginsAt<":String(time+21600),"endsAt>":String(time)]) {
                events=r.many("Metadata")
            }
        }
        try Task.checkCancellation()
        let channels=dvr.stations(list.many("DeviceChannel"),events)
        let missing=guide && !channels.contains(where:{!$0.shows.isEmpty})
        return (dvr,channels,missing)
    }
    // Never forward Plex headers, tokens, cookies or arbitrary provider links to the tuner.
    func tune(_ station:SportChannel)async throws->SportSession {
        let (dvr,channels,_)=try await load(time:Int(Date().timeIntervalSince1970),guide:false)
        guard channels.contains(where:{$0.id==station.id}),let url=URL(string:dvr.origin+"/hdhr/lineup.json") else{throw PlexProblem.missing}
        let (data,r)=try await tuner.data(from:url)
        guard (r as? HTTPURLResponse)?.statusCode==200,data.count<4_000_000,let lineup=try JSONSerialization.jsonObject(with:data) as? [Object] else{throw PlexProblem.invalid}
        let request=try dvr.request(station,lineup:lineup)
        try Task.checkCancellation()
        // A Redirect profile returns the provider's URL even if asked for HLS.
        // HEAD identifies that profile without opening an upstream connection.
        // Have Plex tune it, keeping the provider URL out of the app entirely.
        var probe=URLRequest(url:request,timeoutInterval:5)
        probe.httpMethod="HEAD"
        let (_,response)=try await tuner.data(for:probe)
        try Task.checkCancellation()
        guard let http=response as? HTTPURLResponse,http.statusCode==200 else{throw PlexProblem.invalid}
        if http.mimeType=="application/octet-stream" {
            guard let key=dvr.enabled.first(where:{$0.value==station.number})?.key else{throw PlexProblem.missing}
            return try await PlexSportStream.open(api:api,dvr:dvr.dvrID,channel:key)
        }
        guard ["application/vnd.apple.mpegurl","application/x-mpegurl"].contains(http.mimeType ?? "") else{throw PlexProblem.invalid}
        // Once tuning starts, always collect the lease, even if the viewer presses Back.
        let connection=tuner
        return try await Task.detached {
            let (_,reply)=try await connection.data(for:URLRequest(url:request,timeoutInterval:18))
            guard let h=reply as? HTTPURLResponse else{throw PlexProblem.invalid}
            return try SportSession(origin:dvr.origin,reply:h)
        }.value
    }
}
