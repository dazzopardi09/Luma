import Foundation

// Only the signed-in server can receive the Plex token. For players with a
// configured, previously verified identity, try Plex's LAN control endpoint
// if the server returned a complete list with no matching advertisement.
struct CompanionRoute {
    let target: CompanionTarget
    let direct: Bool
    typealias Request = (URLRequest) async throws -> Data

    static func exchange(_ request: URLRequest) async throws -> Data {
        let (data, reply) = try await PlexAPI.session.data(for:request)
        guard (reply as? HTTPURLResponse)?.statusCode == 200,
              data.count <= 131072 else { throw TransferIssue.unavailable }
        return data
    }

    static func resolve(_ clients:Object, room:HandoffRoom, serverID:String, client:String,
                        request: Request = exchange) async throws -> Self {
        let rows=clients.many("Server")
        guard room.valid, let count=Int(clients.s("size")), count == rows.count,
              clients["Server"] == nil || clients["Server"] is [Object],
              rows.allSatisfy({ !$0.s("machineIdentifier").isEmpty && !$0.s("address").isEmpty }),
              Set(rows.map { $0.s("machineIdentifier") }).count==rows.count,
              room.serverID == nil || room.serverID == serverID else { throw TransferIssue.invalid }
        if let target=CompanionTarget(clients,room:room) {
            guard target.id != client, room.playerID == nil || room.playerID == target.id else {throw TransferIssue.invalid}
            if room.selectBeforePlay == true {
                guard room.serverID==serverID, target.id==room.playerID,
                      rows.first(where:{$0.s("machineIdentifier")==target.id})?.i("port")==32500 else {throw TransferIssue.invalid}
                // An advertisement can outlive the app or its active playback session.
                _ = try await probe(room:room,id:target.id,client:client,request:request)
            }
            return Self(target:target,direct:false)
        }
        guard let id=room.playerID, !id.isEmpty, id != client, !serverID.isEmpty, room.serverID == serverID,
              !rows.contains(where: { $0.s("address")==room.address || $0.s("machineIdentifier")==id })
        else { throw TransferIssue.unavailable }
        return try await probe(room:room,id:id,client:client,request:request)
    }
    // Read only. Android TV may omit its advertisement from Plex /clients.
    // Pin the actual player identifier, then let the normal route check the
    // full advertisement and timeline before any choice can be saved.
    static func identify(room:HandoffRoom,client:String,request:Request=exchange) async throws -> String {
        let data=try await request(make(room:room,client:client,path:"/resources"))
        let rows=try CompanionDocument.rows(data,child:"Player")
        guard rows.count==1,let player=rows.first,player.s("platform")=="Android",
              player.s("product").contains("Plex"),
              player.s("deviceClass")=="stb" || player.s("product").contains("(TV)"),
              !player.s("machineIdentifier").isEmpty,player.s("machineIdentifier") != client
        else{throw TransferIssue.invalid}
        return player.s("machineIdentifier")
    }
    private static func probe(room:HandoffRoom,id:String,client:String,request:Request) async throws -> Self {
        try Task.checkCancellation()
        let resources=try await request(make(room:room,client:client,path:"/resources"))
        let players=try CompanionDocument.rows(resources,child:"Player")
        guard players.count==1, var p=players.first,
              p.s("machineIdentifier")==id,
              p.s("protocolCapabilities").split(separator:",").contains("timeline"),
              p.s("address").isEmpty || p.s("address")==room.address,
              p.s("port").isEmpty || p.i("port")==32500
        else { throw TransferIssue.invalid }
        // The Android TV beta omits "protocol" in /resources, but advertises
        // Plex Companion v1. Restrict the exception to this exact device class.
        if p["protocol"] == nil, p.s("product")=="Plex for Android (TV)",
           p.s("platform")=="Android",p.s("deviceClass")=="stb",p.i("protocolVersion")==1 {
            p["protocol"]="plex"
        }
        p["address"]=room.address
        p["port"]=32500
        guard let target=CompanionTarget(["Server":[p]],room:room) else { throw TransferIssue.invalid }
        try Task.checkCancellation()
        let timeline=try await request(make(room:room,client:client,path:"/player/timeline/poll",
                                           target:id,params:["wait":"0","commandID":commandID()]))
        let rowsNow=try CompanionDocument.rows(timeline,child:"Timeline")
        guard rowsNow.filter({$0.s("type")=="video"}).count==1,
              rowsNow.allSatisfy({$0.s("state")=="stopped"}) else { throw TransferIssue.busy }
        return Self(target:target,direct:true)
    }

    // Build every request from a fixed local origin. Never follow URLs or
    // accept an address, port or redirect supplied by a player.
    static func make(room:HandoffRoom,client:String,path:String,target:String?=nil,
                     params:[String:String]=[:]) throws -> URLRequest {
        guard room.valid, ["/resources","/player/timeline/poll","/player/playback/playMedia"].contains(path),
              path=="/resources" || (target != nil && target==room.playerID),
              params.keys.allSatisfy({ allowed.contains($0) }) else { throw TransferIssue.invalid }
        var u=URLComponents()
        u.scheme="http"; u.host=room.address; u.port=32500; u.path=path
        if !params.isEmpty { u.queryItems=params.map{URLQueryItem(name:$0.key,value:$0.value)} }
        guard let url=u.url, url.host==room.address else {throw TransferIssue.invalid}
        var r=URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:3)
        r.httpShouldHandleCookies=false
        r.setValue("application/xml",forHTTPHeaderField:"Accept")
        r.setValue("Luma TV",forHTTPHeaderField:"X-Plex-Product")
        r.setValue(client,forHTTPHeaderField:"X-Plex-Client-Identifier")
        if let target {r.setValue(target,forHTTPHeaderField:"X-Plex-Target-Client-Identifier")}
        return r
    }
    static let allowed:Set<String>=["wait","commandID","providerIdentifier","machineIdentifier","protocol","address",
        "port","offset","type","key","containerKey","mediaIndex","partIndex","audioStreamID","subtitleStreamID"]
    private static let lock=NSLock()
    private static var last=0
    static func commandID() -> String {
        lock.lock(); defer {lock.unlock()}
        last=max(last+1,Int(Date().timeIntervalSince1970))
        return String(last)
    }
}

// Companion implementations can send XML even when JSON was requested.
private final class CompanionDocument:NSObject,XMLParserDelegate {
    var depth=0, valid=true
    var count:Int?
    var items=[Object]()
    let child:String
    init(_ child:String){self.child=child}
    static func rows(_ data:Data, child:String) throws -> [Object] {
        guard data.count<=131072, let text=String(data:data,encoding:.utf8),
              !text.contains("<!"), !text.contains("\0") else { throw TransferIssue.invalid }
        if let json=(try? JSONSerialization.jsonObject(with:data)) as? Object,
           let container=json["MediaContainer"] as? Object,let list=container[child] as? [Object],
           container["size"]==nil || Int(container.s("size"))==list.count {return list}
        let d=CompanionDocument(child)
        let parser=XMLParser(data:data)
        parser.shouldResolveExternalEntities=false
        parser.delegate=d
        guard parser.parse(), d.valid, d.depth==0, d.count==nil || d.count==d.items.count
        else {throw TransferIssue.invalid}
        return d.items
    }
    func parser(_ parser:XMLParser,didStartElement name:String,namespaceURI:String?,qualifiedName:String?,
                attributes attr:[String:String]) {
        depth+=1
        if depth==1 && name=="MediaContainer" {
            if let size=attr["size"] {count=Int(size);valid=count != nil}
        } else if depth==2 && name==child {
            items.append(attr)
        } else {
            valid=false
            parser.abortParsing()
        }
    }
    func parser(_ parser:XMLParser,didEndElement name:String,namespaceURI:String?,qualifiedName:String?) { depth-=1 }
}
