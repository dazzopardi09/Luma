import Foundation

// Authentication stays on the signed-in media server connection. The receiver
// has a separate session without Plex credentials, cookies or redirects.
struct HandoffNetwork: HandoffIO {
    private actor WakeMute {
        var required=false
        func arm() {required=true}
    }
    private let wakeMute=WakeMute()
    let api: PlexAPI
    let room: HandoffRoom
    var directRequest:CompanionRoute.Request=CompanionRoute.exchange
    func rest(_ milliseconds: Int) async throws {
        try await Task.sleep(nanoseconds: UInt64(milliseconds)*1_000_000)
    }
    private func plex(_ path: String, _ params: [String:String] = [:], method: String = "GET",
                      headers: [String:String] = [:]) async throws -> Data {
        let s = api.server
        return try await PlexAPI.fetch(s.url(path,params),client:s.client,token:s.token,method:method,
                                       timeout:5,headers:headers,connection:api.local)
    }
    private func container(_ data: Data) throws -> Object {
        guard let object = try JSONSerialization.jsonObject(with:data) as? Object,
              let result = object["MediaContainer"] as? Object else { throw TransferIssue.invalid }
        return result
    }
    private func route() async throws -> CompanionRoute {
        let clients=try container(await plex("/clients"))
        return try await CompanionRoute.resolve(clients,room:room,serverID:api.server.id,
                                                client:api.server.client,request:directRequest)
    }
    func openPlex() async throws -> Bool {
        #if LUMA_REVIEW
        throw TransferIssue.unavailable
        #else
        guard room.valid, let id=room.remoteLink, room.serverID==api.server.id else {throw TransferIssue.invalid}
        let credential=try ShieldCredential.stored(id)
        let channel=try ShieldRemote(host:room.address,credential:credential)
        let before=try await receiverMute()
        guard before.source==room.home else{throw TransferIssue.sourceChanged}
        do {
            let state=try await channel.connect(launch:true)
            guard state.awake==true,state.app==ShieldWire.plex else {throw TransferIssue.unavailable}
            if state.didWake {
                if before.muted {await wakeMute.arm()}
                try await rest(3500)
                if before.muted {_=try await preserveMute()}
            }
            return state.didWake
        } catch {
            // CEC can change input and unmute even on a failed Plex launch.
            if before.muted, !Task.isCancelled, await channel.issuedWake() {
                // Allow a late HDMI source change to settle after a failed launch.
                try? await rest(1500)
                if !Task.isCancelled {_=try? await preserveMute()}
            }
            throw error
        }
        #endif
    }
    private func preserveMute()async throws -> String {
        var status=try await receiverMute()
        guard [room.home,room.player].contains(status.source) else {throw TransferIssue.sourceChanged}
        if !status.muted {
            try Task.checkCancellation()
            _=try await receiver("formiPhoneAppDirect.xml?MUON")
            try await rest(500)
            status=try await receiverMute()
            guard status.muted else{throw TransferIssue.unavailable}
        }
        return status.source
    }
    private func dispatchSource()async throws -> String {
        if await wakeMute.required {return try await preserveMute()}
        return try await source()
    }
    private func receiverMute() async throws -> (source:String,muted:Bool) {
        let data=try await receiverState()
        let source=try Self.parse(data)
        let mute=String(decoding:data,as:UTF8.self).filter{!$0.isWhitespace}.components(separatedBy:"<cmd>")[3]
        guard mute.hasPrefix("<zone1>on</zone1>") || mute.hasPrefix("<zone1>off</zone1>") else {throw TransferIssue.invalid}
        return (source,mute.hasPrefix("<zone1>on</zone1>"))
    }
    func discover() async throws -> CompanionTarget {
        try await route().target
    }
    func sessions() async throws -> [Object] {
        let result = try container(await plex("/status/sessions"))
        guard let count = Int(result.s("size")), count == result.many("Metadata").count,
              count > 0 || result["Metadata"] == nil || result["Metadata"] is [Object]
        else { throw TransferIssue.invalid }
        return result.many("Metadata")
    }
    func queue(_ plan: HandoffPlan) async throws -> String {
        let key = "/library/metadata/" + plan.key
        let uri = "server://" + api.server.id + "/com.plexapp.plugins.library" + key
        let params = ["uri":uri,"type":"video","shuffle":"0","repeat":"0","includeChapters":"1","continuous":"0"]
        let result = try container(await plex("/playQueues",params,method:"POST"))
        let id = result.s("playQueueID")
        guard id.numericKey, result.many("Metadata").count == 1,
              result.many("Metadata").first?.s("ratingKey") == plan.key else { throw TransferIssue.invalid }
        return id
    }
    func send(_ plan: HandoffPlan, queue: String, target: String) async throws {
        let s = api.server
        #if LUMA_REVIEW
        if Review.enabled {throw TransferIssue.invalid}
        #endif
        let link:CompanionRoute
        let selected:String
        do {
            link=try await route()
            guard link.target.id==target else {throw TransferIssue.invalid}
            // Discovering a player can take several seconds. Check the input last.
            selected = room.selectBeforePlay == true ? try await dispatchSource() : room.home
            try Task.checkCancellation()
        } catch {throw TransferIssue.preflight}
        if room.selectBeforePlay == true && selected != room.player {throw TransferIssue.sourceChanged}
        let params: [String:String] = ["providerIdentifier":"com.plexapp.plugins.library","machineIdentifier":s.id,
                      "protocol":s.base.scheme ?? "","address":s.tlsName ?? s.base.host ?? "",
                      "port":String(s.base.port ?? 32400),"offset":String(plan.offset),"type":"video",
                      "key":"/library/metadata/"+plan.key,"containerKey":"/playQueues/"+queue+"?window=100&own=1",
                      "mediaIndex":"0","partIndex":"0","audioStreamID":plan.sound,
                      "subtitleStreamID":plan.captions ?? "0","commandID":CompanionRoute.commandID()]
        if link.direct {
            let req=try CompanionRoute.make(room:room,client:s.client,path:"/player/playback/playMedia",
                                             target:target,params:params)
            _=try await directRequest(req)
        } else {
            _=try await plex("/player/playback/playMedia",params,headers:["X-Plex-Target-Client-Identifier":target])
        }
    }
    private func receiver(_ suffix:String, body:String? = nil) async throws -> Data {
        guard room.valid, let url = URL(string:"http://"+room.host+":8080/goform/"+suffix),
              url.host == room.host else { throw TransferIssue.invalid }
        var request = URLRequest(url:url,timeoutInterval:4)
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/xml",forHTTPHeaderField:"Content-Type")
            request.httpBody = Data(body.utf8)
        }
        let (bytes,response) = try await PlexAPI.session.data(for:request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, bytes.count < 65536
        else { throw TransferIssue.unavailable }
        return bytes
    }
    #if LOCAL_COMPANION_TEST
    var testSource:(() async throws -> String)?=nil
    #endif
    func source() async throws -> String {
        #if LOCAL_COMPANION_TEST
        if let testSource {return try await testSource()}
        #endif
        return try Self.parse(await receiverState())
    }
    private func receiverState()async throws -> Data {
        let commands = ["GetAllZonePowerStatus","GetAllZoneSource","GetAllZoneMuteStatus","GetAllZoneVolume"]
        let body = "<?xml version='1.0' encoding='utf-8'?>\n<tx>" +
            commands.map { "<cmd id=\"1\">\($0)</cmd>" }.joined() + "</tx>"
        return try await receiver("AppCommand.xml",body:body)
    }
    static func parse(_ data:Data) throws -> String {
        guard let raw = String(data:data,encoding:.utf8) else { throw TransferIssue.invalid }
        let block = raw.filter { !$0.isWhitespace }.components(separatedBy:"<cmd>")
        guard block.count == 5, block[1].hasPrefix("<zone1>ON</zone1><zone2>OFF</zone2></cmd>"),
              block[2].hasPrefix("<zone1><source>"),
              let end = block[2].range(of:"</source></zone1>") else { throw TransferIssue.unavailable }
        return String(block[2][..<end.lowerBound].dropFirst("<zone1><source>".count))
    }
    func change(_ input: String) async throws {
        guard room.valid, input == room.player || input == room.home else { throw TransferIssue.invalid }
        #if LUMA_REVIEW
        if Review.enabled { throw TransferIssue.invalid }
        #endif
        _ = try await receiver("formiPhoneAppDirect.xml?SI"+input)
    }
}

extension HandoffNetwork {
    func liveSignal() async throws -> String {
        guard try await source()==room.home else {throw TransferIssue.unavailable}
        let params=["signal","sound","fs"].map { "<param name=\"\($0)\"></param>" }.joined()
        let body="<?xml version='1.0' encoding='utf-8'?>\n<tx><cmd id=\"3\"><name>GetAudioInfo</name><list>\(params)</list></cmd></tx>"
        let data=try await receiver("AppCommand0300.xml",body:body)
        guard try await source()==room.home else {throw TransferIssue.unavailable}
        return try Self.inputSignal(data)
    }
    static func inputSignal(_ data:Data)throws->String {
        guard data.count<65536,let xml=String(data:data,encoding:.utf8),
              !xml.contains("<!"),xml.components(separatedBy:"<cmd>").count==2,
              let start=xml.range(of:"<name>GetAudioInfo</name>"),
              let end=xml[start.upperBound...].range(of:"</cmd>") else{throw TransferIssue.invalid}
        let block=String(xml[start.upperBound..<end.lowerBound])
        func value(_ key:String)->String? {
            let pattern = #"<param\s+[^>]*\bname\s*=\s*["']"# + key + #"["'][^>]*>([^<]{1,60})</param>"#
            guard let regex=try? NSRegularExpression(pattern:pattern) else{return nil}
            let matches=regex.matches(in:block,range:NSRange(block.startIndex...,in:block))
            guard matches.count==1,let r=Range(matches[0].range(at:1),in:block) else{return nil}
            let text=String(block[r]).trimmingCharacters(in:.whitespacesAndNewlines)
            return ["","-","--","---","N/A","NONE","UNKNOWN"].contains(text.uppercased()) ? nil:text
        }
        guard let signal=value("signal") else {throw TransferIssue.unavailable}
        return [signal,value("fs")].compactMap{$0}.joined(separator:"  ·  ")
    }
}
