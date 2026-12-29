import Foundation

// The mock URL protocol intercepts all media-server requests. Direct requests
// are separately injected and recorded. No routable connection is needed.
private final class MockServer:URLProtocol {
    static var players:Object=["size":0]
    static var proxyStarts=0
    override class func canInit(with request:URLRequest)->Bool { true }
    override class func canonicalRequest(for request:URLRequest)->URLRequest { request }
    override func startLoading() {
        let u=request.url!
        precondition(u.host=="10.0.0.7" && request.value(forHTTPHeaderField:"X-Plex-Token")=="private-fixture")
        let response=HTTPURLResponse(url:u,statusCode:200,httpVersion:nil,headerFields:nil)!
        var data=Data()
        switch u.path {
        case "/clients":data=try! JSONSerialization.data(withJSONObject:["MediaContainer":Self.players])
        case "/player/playback/playMedia":Self.proxyStarts+=1
        default:preconditionFailure("unexpected request")
        }
        client!.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
        client!.urlProtocol(self,didLoad:data)
        client!.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading(){}
}

private final class DirectStub {
    var requests=[URLRequest]()
    var resources=Data("""
    <MediaContainer size="1"><Player machineIdentifier="test-remote" protocol="plex" protocolCapabilities="timeline,playback"/></MediaContainer>
    """.utf8)
    var timeline=Data("""
    <MediaContainer size="2"><Timeline type="music" state="stopped"/><Timeline type="video" state="stopped"/></MediaContainer>
    """.utf8)
    var fail=false
    func respond(_ r:URLRequest) async throws -> Data {
        let u=r.url!
        precondition(u.host=="10.0.0.6" && u.port==32500 && !r.httpShouldHandleCookies)
        precondition(r.value(forHTTPHeaderField:"X-Plex-Token")==nil && r.value(forHTTPHeaderField:"Authorization")==nil)
        precondition(!u.absoluteString.contains("private-fixture") && r.httpBody==nil)
        requests.append(r)
        if u.path=="/resources" { return resources }
        precondition(r.value(forHTTPHeaderField:"X-Plex-Target-Client-Identifier")=="test-remote")
        if u.path=="/player/timeline/poll" {return timeline}
        precondition(u.path=="/player/playback/playMedia")
        if fail {throw URLError(.timedOut)}
        return Data("OK".utf8)
    }
}

func directChecks() async {
    let room=HandoffRoom(host:"10.0.0.5",home:"MPLAY",player:"BD",address:"10.0.0.6",account:"1",
                         playerID:"test-remote",serverID:"source")
    let server=PlexServer(name:"mock",id:"source",token:"private-fixture",client:"controller",
                          base:URL(string:"http://10.0.0.7:32400")!)
    let conf=URLSessionConfiguration.ephemeral
    conf.protocolClasses=[MockServer.self]
    let api=PlexAPI(server,mock:URLSession(configuration:conf))
    func net(_ stub:DirectStub,_ config:HandoffRoom?=nil)->HandoffNetwork {
        HandoffNetwork(api:api,room:config ?? room,directRequest:stub.respond)
    }
    let movie=plan([first])!
    let stub=DirectStub()
    let io=net(stub)
    let id=try! await io.discover().id
    precondition(id=="test-remote")
    try! await io.send(movie,queue:"12",target:id)
    precondition(stub.requests.map{$0.url!.path}==["/resources","/player/timeline/poll","/resources","/player/timeline/poll","/player/playback/playMedia"])
    let args=URLComponents(url:stub.requests.last!.url!,resolvingAgainstBaseURL:false)!.queryItems!
    let fields=Dictionary(uniqueKeysWithValues:args.map{($0.name,$0.value!)})
    precondition(fields["offset"]=="4000" && fields["audioStreamID"]=="5" && fields["subtitleStreamID"]=="0")
    precondition(fields["key"]=="/library/metadata/2" && fields["containerKey"]=="/playQueues/12?window=100&own=1")
    precondition(MockServer.proxyStarts==0)
    print("PASS missing ad, XML identity, timeline, command destination, no token to player, resume and streams")
    let js=DirectStub()
    js.resources=try! JSONSerialization.data(withJSONObject:["MediaContainer":["size":1,"Player":[ad]]])
    js.timeline=try! JSONSerialization.data(withJSONObject:["MediaContainer":["Timeline":[["type":"video","state":"stopped"]]]])
    let found=try! await net(js).discover()
    precondition(found.id==id)
    print("PASS JSON player and timeline")
    func reject(_ stub:DirectStub,_ config:HandoffRoom,_ name:String,limit:Int) async {
        do {try await net(stub,config).send(movie,queue:"12",target:id);preconditionFailure(name)}
        catch {precondition(stub.requests.count==limit && MockServer.proxyStarts==0)}
        print("PASS",name)
    }
    var wrong=room
    wrong.playerID=nil
    await reject(DirectStub(),wrong,"no configured identity",limit:0)
    wrong=room;wrong.serverID="other"
    await reject(DirectStub(),wrong,"different server",limit:0)
    wrong=room;wrong.playerID="other"
    await reject(DirectStub(),wrong,"different player",limit:1)
    for (name,payload) in [("malformed XML","<MediaContainer>"),("hostile doctype","<!DOCTYPE any><MediaContainer/>"),
          ("extra entries","<MediaContainer size=\"2\"><Player/></MediaContainer>"),
          ("no playback capability","<MediaContainer><Player machineIdentifier=\"test-remote\" protocol=\"plex\" protocolCapabilities=\"timeline\"/></MediaContainer>")] {
        let x=DirectStub();x.resources=Data(payload.utf8)
        await reject(x,room,name,limit:1)
    }
    for state in ["playing","paused","buffering","unknown"] {
        let x=DirectStub()
        x.timeline=Data("<MediaContainer><Timeline type=\"video\" state=\"\(state)\"/></MediaContainer>".utf8)
        await reject(x,room,"reject "+state+" timeline",limit:2)
    }
    let blank=DirectStub();blank.timeline=Data("<MediaContainer/>".utf8)
    await reject(blank,room,"no video timeline",limit:2)
    let bad=DirectStub();bad.fail=true
    await reject(bad,room,"timeout after a single play, no proxy retry",limit:3)
    MockServer.players=["size":1]
    await reject(DirectStub(),room,"incomplete server list",limit:0)
    var conflicting=ad;conflicting["machineIdentifier"]="other"
    MockServer.players=["size":1,"Server":[conflicting]]
    await reject(DirectStub(),room,"address claimed by another player",limit:0)
    var unrelated=conflicting;unrelated["address"]="10.0.0.11"
    MockServer.players=["size":2,"Server":[unrelated,unrelated]]
    await reject(DirectStub(),room,"duplicate unrelated player IDs block fallback",limit:0)
    MockServer.players=["size":1,"Server":[ad]]
    let proxy=DirectStub()
    try! await net(proxy).send(movie,queue:"12",target:id)
    precondition(proxy.requests.isEmpty && MockServer.proxyStarts==1)
    print("PASS advertised player still uses server proxy only")
    var early=room;early.selectBeforePlay=true
    let android=DirectStub()
    android.resources=Data("""
    <MediaContainer><Player machineIdentifier="test-remote" product="Plex for Android (TV)" platform="Android" deviceClass="stb" protocolVersion="1" protocolCapabilities="timeline,playback,provider-playback,mirror,playqueues"/></MediaContainer>
    """.utf8)
    let setup=DirectStub()
    setup.resources=android.resources
    let discovered=try? await CompanionRoute.identify(room:room,client:server.client,request:setup.respond)
    precondition(discovered==id && setup.requests.map{$0.url!.path}==["/resources"])
    let unsupported=try? await CompanionRoute.identify(room:room,client:server.client,request:DirectStub().respond)
    precondition(unsupported==nil)
    let suite="Room."+UUID().uuidString
    let prefs=UserDefaults(suiteName:suite)!
    defer {prefs.removePersistentDomain(forName:suite)}
    try! early.save(for:server,prefs:prefs)
    precondition(HandoffRoom.saved(for:server,prefs:prefs)?.playerID==id)
    var child=server;child.viewer=Viewer(name:"child",libraries:[])
    precondition(HandoffRoom.saved(for:child,prefs:prefs)==nil)
    let other=PlexServer(name:"mock",id:"source",token:"different",client:"controller",base:server.base)
    precondition(HandoffRoom.saved(for:other,prefs:prefs)==nil)
    precondition(HandoffRoom.profiles(["Account":[["id":1,"name":"Owner"],["id":"bad","name":"Other"]]]).map(\.id)==["1"])
    print("PASS read-only Shield identification, profile validation, server and viewer isolation")
    var configured=net(android,early)
    configured.testSource={"BD"}
    try! await configured.send(movie,queue:"12",target:id)
    precondition(android.requests.map{$0.url!.path}==["/resources","/player/timeline/poll"] && MockServer.proxyStarts==2)
    print("PASS Android TV v1 response and idle validation before proxy")
    configured.testSource={"GAME"}
    do {
        try await configured.send(movie,queue:"12",target:id)
        preconditionFailure("play after manual change")
    } catch TransferIssue.sourceChanged {precondition(MockServer.proxyStarts==2)}
      catch {preconditionFailure("incorrect dispatch state")}
    print("PASS source changed during probe prevents dispatch")
    let busy=DirectStub()
    busy.timeline=Data("<MediaContainer><Timeline type='video' state='paused'/></MediaContainer>".utf8)
    let rejected=try? await net(busy,early).discover()
    precondition(rejected==nil && MockServer.proxyStarts==2)
    print("PASS advertised but busy player rejected")
    let different=DirectStub()
    different.resources=Data("<MediaContainer><Player machineIdentifier='test-remote' protocolVersion='1' protocolCapabilities='timeline,playback'/></MediaContainer>".utf8)
    let badDevice=try? await net(different,early).discover()
    precondition(badDevice==nil)
    print("PASS unknown player without protocol rejected")
}
