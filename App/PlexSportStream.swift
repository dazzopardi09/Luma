import Foundation
import Network
import OSLog

/// A Plex Live TV subscription expires even while HLS fragments are still being
/// downloaded. Report the live session, never the programme's library bookmark.
struct PlexLiveTimeline {
    enum State:String { case buffering,playing,paused,stopped }
    struct Target {
        let key:String
        let ratingKey:String?
    }
    let api:PlexAPI
    let consumer:String
    let target:Target
    private static let log=Logger(subsystem:"app.lumaplayer",category:"LiveTV")

    func send(_ state:State,seconds:Double) async {
        // A live window has no fixed duration. A guide entry can end without
        // the stream ending, so don't submit its duration as a seek limit.
        let ms=seconds.isFinite && seconds>0 && seconds<1e10 ? Int64(seconds*1000):0
        var params=["key":target.key,"state":state.rawValue,"time":String(ms),
                    "playbackTime":String(ms),"hasMDE":"1","live":"1"]
        if let id=target.ratingKey {params["ratingKey"]=id}
        do {
            try Task.checkCancellation()
            let url=try api.server.url("/:/timeline",params)
            _=try await PlexAPI.fetch(url,client:consumer,token:api.server.token,method:"POST",
                                      timeout:4,headers:["X-Plex-Session-Identifier":consumer],connection:api.local)
        } catch {
            guard !Task.isCancelled else{return}
            // Never log a URL, token, title or identifier. A lost update must
            // not interrupt the picture. The next sample retries the report.
            if case PlexProblem.failed(let status)=error {
                Self.log.error("Plex Live TV timeline HTTP status \(status, privacy:.public)")
            } else {
                Self.log.error("Plex Live TV timeline unavailable")
            }
        }
    }
}

/// Plex handles the upstream IPTV address for Redirect-mode tuners. AVPlayer
/// only receives a temporary, loopback-only URL. Keep Plex tokens in headers.
final class PlexSportStream: @unchecked Sendable {
    private let api:PlexAPI
    let timeline:PlexLiveTimeline
    private let session:String
    private let listener:NWListener
    private let queue=DispatchQueue(label:"app.luma.sport")
    private let secret=UUID().uuidString
    private var requests=[ObjectIdentifier:Task<Void,Never>]()
    private var clients=[ObjectIdentifier:NWConnection]()
    private var closed=false
    private var prefix:String {"/video/:/transcode/universal/session/"+session+"/"}
    private let root="/video/:/transcode/universal/"
    private var headers:[String:String] {
        ["X-Plex-Session-Identifier":session,"X-Plex-Client-Identifier":session]
    }
    private var master=Data()

    private init(_ api:PlexAPI,session:String,target:PlexLiveTimeline.Target)throws {
        timeline=PlexLiveTimeline(api:api,consumer:session,target:target)
        self.api=api
        self.session=session
        let tcp=NWParameters.tcp
        tcp.requiredLocalEndpoint = .hostPort(host:.ipv4(.loopback),port:.any)
        tcp.requiredInterfaceType = .loopback
        listener=try NWListener(using:tcp)
    }
    static func sessionPath(_ payload:Data)throws->String {try liveTarget(payload).key}
    static func liveTarget(_ payload:Data)throws->PlexLiveTimeline.Target {
        guard payload.count<4_000_000,let body=try JSONSerialization.jsonObject(with:payload) as? Object,
              let box=body["MediaContainer"] as? Object else{throw PlexProblem.invalid}
        // Depending on PMS version, tune returns a video directly or inside a
        // media grab operation. Never use the subscription or recording ID.
        func child(_ parent:Object,_ name:String)->Object? {
            (parent[name] as? Object) ?? parent.many(name).first
        }
        let operation=child(box,"MediaSubscription").flatMap{child($0,"MediaGrabOperation")}
        let route="/livetv/sessions/"
        for container in [operation,Optional(box)].compactMap({$0}) {
            for kind in ["Video","Metadata","MetadataItem"] {
                guard let item=child(container,kind) else{continue}
                let path=item.s("key")
                let rating=item.s("ratingKey")
                let id=rating.numericKey ? rating:nil
                if path.hasPrefix(route) {
                    guard UUID(uuidString:String(path.dropFirst(route.count))) != nil else{throw PlexProblem.invalid}
                    return .init(key:path,ratingKey:id)
                }
                if let uuid=child(item,"Media")?.s("uuid"),UUID(uuidString:uuid) != nil {
                    return .init(key:route+uuid,ratingKey:id)
                }
            }
        }
        throw PlexProblem.invalid
    }
    static func open(api:PlexAPI,dvr:String,channel:String)async throws ->SportSession {
        guard api.server.viewer==nil,dvr.numericKey,channel.numericKey else{throw PlexProblem.invalid}
        let path="/livetv/dvrs/"+dvr+"/channels/"+channel+"/tune"
        // Plex associates the live consumer with the identifier at tune time.
        // Reuse it for this viewing only, including the HLS decision and stop.
        let consumer=UUID().uuidString.lowercased()
        let input=try await PlexAPI.fetch(api.server.url(path),client:consumer,token:api.server.token,
                                          method:"POST",timeout:18,headers:["X-Plex-Session-Identifier":consumer],connection:api.local)
        let target=try liveTarget(input)
        try Task.checkCancellation()
        let stream=try PlexSportStream(api,session:consumer,target:target)
        do {
            let url=try await stream.prepare(target.key)
            return SportSession(playlist:url,relay:stream)
        }catch{
            await Task.detached {await stream.stop()}.value
            throw error
        }
    }
    private func prepare(_ key:String)async throws->URL {
        let params=["path":key,"live":"1","mediaIndex":"0","partIndex":"0","protocol":"hls",
                    "fastSeek":"1","offset":"0","directPlay":"0","directStream":"1","directStreamAudio":"1",
                    "videoResolution":"1920x1080","maxVideoBitrate":"20000","videoQuality":"95",
                    "subtitles":"none","location":"lan","session":session,"hasMDE":"1"]
        _=try await api.data(root+"decision",params,headers:headers)
        try Task.checkCancellation()
        let start=try await api.data(root+"start.m3u8",params,headers:headers)
        master=try Self.playlist(start,prefix:prefix,directory:"")
        listener.newConnectionHandler={ [weak self] c in
            guard let self,!self.closed,self.clients.count<16 else{c.cancel();return}
            let id=ObjectIdentifier(c)
            self.clients[id]=c
            c.stateUpdateHandler={ [weak self] state in
                switch state {
                case .failed,.cancelled:
                    self?.requests.removeValue(forKey:id)?.cancel()
                    self?.clients.removeValue(forKey:id)?.cancel()
                default:break
                }
            }
            c.start(queue:self.queue)
            self.receive(c,Data())
            self.queue.asyncAfter(deadline:.now()+28){[weak c] in c?.cancel()}
        }
        listener.start(queue:queue)
        for _ in 0..<100 {
            try Task.checkCancellation()
            if let port=listener.port,port.rawValue>0,
               let url=URL(string:"http://127.0.0.1:\(port.rawValue)/\(secret)/play.m3u8"){return url}
            try await Task.sleep(nanoseconds:20_000_000)
        }
        throw PlexProblem.unavailable
    }

    // The only legal upstream targets are this session's own media playlists
    // and transport segments. Never forward arbitrary URLs or query strings.
    static func allowed(_ name:String)->Bool {
        guard name.count<=160,!name.isEmpty,name.allSatisfy({$0.isASCII && ($0.isLetter || $0.isNumber || "-_./".contains($0))}),
              !name.contains(".."),!name.contains("//"),!name.hasPrefix("/"),!name.hasPrefix("."),
              !name.contains("/.") else{return false}
        return name.hasSuffix(".m3u8") || name.hasSuffix(".ts")
    }
    static func playlist(_ data:Data,prefix:String,directory:String)throws ->Data {
        guard data.count<=2_000_000,let text=String(data:data,encoding:.utf8),text.hasPrefix("#EXTM3U") else{throw PlexProblem.invalid}
        var lines=[String]()
        for raw in text.components(separatedBy:.newlines) {
            let row=raw.trimmingCharacters(in:.whitespaces)
            if row.isEmpty{continue}
            if row.hasPrefix("#"){
                guard !row.uppercased().contains("URI=") else{throw PlexProblem.invalid}
                lines.append(row);continue
            }
            let path=String(row.prefix{$0 != "?"})
            let root="/video/:/transcode/universal/"
            guard prefix.hasPrefix(root+"session/") else{throw PlexProblem.invalid}
            let relativePrefix=String(prefix.dropFirst(root.count))
            let scoped=path.hasPrefix(prefix) || path.hasPrefix("session/")
            let rel:String
            if path.hasPrefix(prefix) {rel=String(path.dropFirst(prefix.count))}
            else if path.hasPrefix("session/") {
                guard path.hasPrefix(relativePrefix) else{throw PlexProblem.invalid}
                rel=String(path.dropFirst(relativePrefix.count))
            }else{rel=path}
            guard allowed(rel),!rel.hasPrefix("session/") else{throw PlexProblem.invalid}
            if scoped && !directory.isEmpty {
                guard rel.hasPrefix(directory) else{throw PlexProblem.invalid}
                lines.append(String(rel.dropFirst(directory.count)))
            }else{lines.append(rel)}
        }
        return Data((lines.joined(separator:"\n")+"\n").utf8)
    }
    private func receive(_ c:NWConnection,_ partial:Data){
        c.receive(minimumIncompleteLength:1,maximumLength:8192){[weak self] packet,_,done,error in
            guard let self,!self.closed,let packet,error==nil,partial.count+packet.count<=16384 else{c.cancel();return}
            let buffer=partial+packet
            guard buffer.range(of:Data("\r\n\r\n".utf8)) != nil else{
                if done {c.cancel()}else{self.receive(c,buffer)}
                return
            }
            let parts=String(decoding:buffer,as:UTF8.self).prefix{$0 != "\r" && $0 != "\n"}.split(separator:" ")
            let gate="/"+self.secret+"/"
            guard parts.count>=3,parts[0]=="GET" || parts[0]=="HEAD",parts[1].hasPrefix(gate) else{c.cancel();return}
            let name=String(parts[1].dropFirst(gate.count))
            guard Self.allowed(name) else{c.cancel();return}
            let head=parts[0]=="HEAD"
            self.requests[ObjectIdentifier(c)]=Task{[weak self] in
                guard let self else{c.cancel();return}
                do {
                    let data=try await self.load(name)
                    try Task.checkCancellation()
                    let type=name.hasSuffix(".ts") ? "video/mp2t":"application/vnd.apple.mpegurl"
                    var result=Data("HTTP/1.1 200 OK\r\nContent-Type: \(type)\r\nCache-Control: no-store\r\nContent-Length: \(data.count)\r\nConnection: close\r\n\r\n".utf8)
                    if !head {result.append(data)}
                    c.send(content:result,completion:.contentProcessed{_ in c.cancel()})
                }catch{c.cancel()}
            }
        }
    }
    private func load(_ name:String)async throws ->Data {
        if name=="play.m3u8" {return master}
        let data=try await api.data(prefix+name,headers:headers)
        if name.hasSuffix(".ts"){
            guard !data.isEmpty,data.count<=48_000_000 else{throw PlexProblem.invalid}
            return data
        }
        let directory=name.lastIndex(of:"/").map{String(name[...$0])} ?? ""
        return try Self.playlist(data,prefix:prefix,directory:directory)
    }
    func stop() async {
        let shouldStop=queue.sync {()->Bool in
            guard !closed else{return false}
            closed=true
            listener.cancel()
            requests.values.forEach{$0.cancel()};requests.removeAll()
            clients.values.forEach{$0.cancel()};clients.removeAll()
            return true
        }
        if shouldStop {
            _=try? await api.data(root+"stop",["session":session],headers:headers)
        }
    }
}
