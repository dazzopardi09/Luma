import Foundation

let testOrigin="http://192.168.44.11:9191"
let uid="11111111-2222-4333-8444-555555555555"
let testToken=String(repeating:"xZ9_",count:8)
let testPath="/proxy/hls/"+testToken+"/index.m3u8"
let mockDVR:Object=["key":"2","epgIdentifier":"tv.plex.providers.epg.xmltv:2","Device":[[
    "key":"5","model":"Dispatcharr HDHomeRun","status":"alive","state":"enabled","uri":testOrigin+"/hdhr",
    "ChannelMapping":(1...8).map{["channelKey":String($0),"deviceIdentifier":String($0),"enabled":$0==5 ? "0":"1"]}
] as Object]]
let mockNames:[String]=["AU: FOX CRICKET","STAN 01","AU: BEIN SPORTS 1","US: ESPN","AU: FOX SPORTS 503","AU: FOX SPORTS NEWS","UK: SKY SPORTS BOX OFFICE","AU: FOX SPORTS 502"]
let mockRows:[Object]=mockNames.indices.map { i -> Object in
    let key=String(i+1)
    return ["identifier":key,"key":key,"name":mockNames[i],"drm":i==5]
}
let mockLineup:Object=["GuideNumber":"1","GuideName":"AU: FOX CRICKET","URL":testOrigin+"/proxy/ts/stream/"+uid+"?output_format=mpegts"]
let server=PlexServer(name:"Test",id:"0",token:"fixture",client:"unit",base:URL(string:"http://192.168.44.11:32400")!)
func show(_ n:Int,_ name:String,_ start:Int,_ end:Int)->Object {
    ["title":name,"Media":[["channelIdentifier":String(n),"channelCallSign":mockRows[n-1].s("name"),"beginsAt":start,"endsAt":end] as Object]]
}
private final class MockSport:URLProtocol {
    static let lock=NSLock()
    static var trace=[String]()
    static var redirect=false
    static var consumer:String?
    static var timelines=[String]()
    static func events()->[String] {lock.withLock{trace}}
    override class func canInit(with request:URLRequest)->Bool {true}
    override class func canonicalRequest(for request:URLRequest)->URLRequest {request}
    override func startLoading(){
        let url=request.url!,path=url.path
        Self.lock.withLock {Self.trace.append((request.httpMethod ?? "")+" "+path)}
        var status=200,headers=[String:String]()
        let object:Any
        var raw:Data?
        if url.port==32400 {
            precondition(request.value(forHTTPHeaderField:"X-Plex-Token")=="fixture")
            let body:Object
            switch path {
            case "/livetv/dvrs/2/channels/1/tune":
                precondition(request.httpMethod=="POST")
                let consumer=request.value(forHTTPHeaderField:"X-Plex-Client-Identifier")
                precondition(consumer != nil && consumer==request.value(forHTTPHeaderField:"X-Plex-Session-Identifier"))
                Self.lock.withLock {Self.consumer=consumer}
                let video:Object=["ratingKey":23,"key":"/library/metadata/23","Media":[["uuid":uid]]]
                let op:Object=["Video":video]
                let subscription:Object=["MediaGrabOperation":[op]]
                body=["MediaSubscription":[subscription]]
            case "/:/timeline":
                let query=URLComponents(url:url,resolvingAgainstBaseURL:false)!.queryItems!
                func field(_ name:String)->String? {query.first{$0.name==name}?.value}
                precondition(request.httpMethod=="POST" && field("key")=="/livetv/sessions/"+uid)
                precondition(field("live")=="1" && field("ratingKey")=="23")
                precondition(field("time")==field("playbackTime") && field("duration")==nil)
                precondition(field("X-Plex-Token")==nil && field("session")==nil)
                Self.lock.withLock {
                    precondition(Self.consumer != nil)
                    precondition(Self.consumer==request.value(forHTTPHeaderField:"X-Plex-Session-Identifier"))
                    precondition(Self.consumer==request.value(forHTTPHeaderField:"X-Plex-Client-Identifier"))
                    Self.timelines.append(field("state")!+" "+field("time")!)
                    if Self.timelines.count==2 {status=503}
                }
                body=[:]
            case let target where target.hasPrefix("/video/:/transcode/universal/"):
                body=[:]
                let session=request.value(forHTTPHeaderField:"X-Plex-Session-Identifier")!
                precondition(UUID(uuidString:session) != nil)
                precondition(Self.lock.withLock{Self.consumer==session})
                precondition(request.value(forHTTPHeaderField:"X-Plex-Client-Identifier")==session)
                if let query=URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems {
                    precondition(query.contains(URLQueryItem(name:"session",value:session)))
                }
                let prefix="/video/:/transcode/universal/session/"+session+"/base/"
                if target.hasSuffix("/decision") || target.hasSuffix("/start.m3u8") {
                    let q=URLComponents(url:url,resolvingAgainstBaseURL:false)!.queryItems!
                    precondition(q.contains(URLQueryItem(name:"path",value:"/livetv/sessions/"+uid)))
                    if target.hasSuffix("/start.m3u8"){
                        raw=Data(("#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=4000000\n"+"session/"+session+"/base/index.m3u8?token=private\n").utf8)
                    }
                }else if target==prefix+"index.m3u8" {
                    raw=Data("#EXTM3U\n#EXTINF:1.1,\n00001.ts\n".utf8)
                }else if target==prefix+"00001.ts" {
                    raw=Data([71,0,0])
                }else{
                    precondition(target.hasSuffix("/stop") && url.query=="session="+session)
                }
            case "/livetv/dvrs":body=["Dvr":[mockDVR]]
            case "/media/grabbers/devices/5/channels":body=["DeviceChannel":mockRows]
            case "/tv.plex.providers.epg.xmltv:2/grid":
                let keys=URLComponents(url:url,resolvingAgainstBaseURL:false)!.queryItems!.map{$0.name}
                precondition(Set(keys)==["beginsAt<","endsAt>"])
                if url.query?.contains("40404")==true {status=503}
                body=["Metadata":[show(2,"Evening",150,200),show(1,"LIVE: Match",80,150),show(2,"Signing Off",80,150),show(1,"Review",150,200),show(8,"Replay",80,200)]]
            default:preconditionFailure("unexpected endpoint")
            }
            object=["MediaContainer":body]
        }else{
            precondition(url.port==9191 && request.allHTTPHeaderFields?.keys.contains(where:{$0.lowercased().hasPrefix("x-plex")}) != true)
            switch path {
            case "/hdhr/lineup.json":object=[mockLineup]
            case "/proxy/ts/stream/"+uid:
                precondition(url.query=="output_format=hls")
                if request.httpMethod=="HEAD" {
                    headers=["Content-Type":Self.lock.withLock{Self.redirect} ? "application/octet-stream":"application/vnd.apple.mpegurl"];object=[:];break
                }
                Thread.sleep(forTimeInterval:0.14)
                status=302;headers=["Location":testPath,"X-Dispatcharr-Session-Token":testToken];object=[:]
            case "/api/proxy/hls/sessions/"+testToken:
                precondition(request.httpMethod=="DELETE" && url.absoluteString.hasSuffix("/"))
                object=[:]
            default:preconditionFailure("unexpected tuner endpoint")
            }
        }
        let reply=HTTPURLResponse(url:url,statusCode:status,httpVersion:nil,headerFields:headers)!
        client!.urlProtocol(self,didReceive:reply,cacheStoragePolicy:.notAllowed)
        client!.urlProtocol(self,didLoad:raw ?? (try! JSONSerialization.data(withJSONObject:object)))
        client!.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading(){}
}

@main enum VerifySports {
    @MainActor static func main()async throws {
        if CommandLine.arguments.contains("--actual") {
            let input=try JSONSerialization.jsonObject(with:FileHandle.standardInput.readDataToEndOfFile()) as! Object
            let d=SportsDVR(input["dvr"] as! Object,server:server)!
            let c=d.stations(input.many("rows"),input.many("events"))
            let lineup=input.many("lineup")
            for s in c {_ = try d.request(s,lineup:lineup)}
            var board=SportsBoard();board.refresh(c,time:input.i("time"))
            print("Read-only guide fixture. Matched",c.count,"On now",board.rows.count,"off air hidden",c.filter{$0.current(board.now)?.offAir==true}.count)
            print("Explicit live broadcasts",board.rows.filter{$0.current(board.now)?.live==true}.count)
            for g in [SportGroup.plex,.stan,.international] {board.tab=g;print(g.rawValue,board.rows.count)}
            precondition(!c.isEmpty && board.all.count==Set(c.map{ $0.number }).count)
            return
        }
        var count=0
        func check(_ b:Bool,_ name:String){precondition(b,name);count+=1}
        let cfg=URLSessionConfiguration.ephemeral;cfg.protocolClasses=[MockSport.self]
        let mock=URLSession(configuration:cfg)
        defer {mock.invalidateAndCancel()}
        let feed=SportsFeed(api:PlexAPI(server,mock:mock),tuner:mock)
        let (dvr,list,missing)=try await feed.load(time:100)
        check(!missing,"guide populated")
        check(list.map{$0.number}==["1","2","4","8"],"enabled sport only")
        check(MockSport.events().count==3,"listing does not tune")
        var board=SportsBoard()
        board.refresh(list,time:100)
        check(board.rows.map{$0.number}==["1","8"],"no placeholder or missing listings")
        check(board.station?.current(100)?.live==true,"live marker")
        check(board.station?.next(100)?.title=="Review","next")
        var grid=board
        _=grid.move(.right)
        check(grid.tab == .plex && grid.rows.map{$0.number}==["1","2","4","8"],"Plex Live TV in guide order, including missing schedule")
        grid.enter()
        check(grid.station?.label=="Fox Cricket" && grid.station?.channelInfo=="Ch 1  ·  AU" && grid.selection.contains("channel 1"),"Plex channel identity")
        grid.refresh(list,time:110,guideMissing:true)
        grid.tab = .international
        check(grid.rows.map{$0.number}==["4"] && grid.station?.label=="ESPN","international filter")
        grid.stars=["3|AU: BEIN SPORTS 1"];grid.tab = .stars
        check(grid.rows.isEmpty && grid.all.allSatisfy{$0.number != "3"},"excluded subscriptions stay hidden even if saved")
        for name in ["UK: TNT SPORTS 1","ES: DAZN F1®","SKY BUNDESLIGA 01","NZ: SKY ESPN","UK: LALIGA TV","IT: RAI SPORT 4K","MT: TVM SPORTS+","US: FOX SOCCER PLUS"] {
            check(SportNetwork.match(name) != nil,"network "+name)
        }
        for name in ["SG: BEIN SPORTS 2","AU: FOXTEL","AU: FOX SPORTS FOXTEL","UK: SKY NEWS","UK: SKY SPORTS BOX OFFICE","AU: FOX SPORTS PPV","STAN CINEMA","ESPNATURE","NEWS SPORTS","SBS",""] {
            check(SportNetwork.match(name)==nil,"ignore "+name)
        }
        for title in ["Channel Off Air","No Game Today","Sendepause","Nessun evento in onda"] {
            check(SportShow(title:title,start:10,end:15).offAir,"placeholder "+title)
        }
        for apps: [SportsApp] in [[], [.stan], [.stan, .kayo, .foxtel]] {
            var config=SportsSettings();config.providers=Set(apps)
            var offline=SportsBoard()
            offline.configure(config,hasRecordings:true)
            check(offline.recordingsSelected && !offline.recordEnabled && offline.area == .links,"read recordings without a tuner")
            _=offline.move(.up)
            check(offline.recordingsSelected && offline.move(.left),"first link is stable and can return to sidebar")
            _=offline.move(.down)
            check(offline.link==0 && !offline.recordSelected && !offline.recordingsSelected,"apps or manage below recordings")
            _=offline.move(.up)
            check(offline.recordingsSelected,"can return to recording shelf")
            offline.configure(config)
            _=offline.move(.up)
            check(offline.link==0 && !offline.recordingsEnabled,"no recording links without library or DVR")
        }
        check(board.move(.left),"sidebar")
        board.enter()
        check(board.selection.contains("LIVE: Match") && board.selection.contains("Select to watch"),"current VoiceOver")
        check(board.toggle()==true,"save")
        _=board.move(.down)
        check(board.station?.number=="8","down")
        board.refresh(Array(list.reversed()),time:110)
        check(board.station?.number=="8" && board.rows.first?.number=="1","live first, stable refresh")
        _=board.move(.right)
        check(board.recordSelected && board.linkTitle=="Record & schedule","Right opens recording controls")
        _=board.move(.left)
        check(board.area == .stations && board.station?.number=="8","recorder returns to same station")
        _=board.move(.right);_=board.move(.down)
        check(board.recordingsSelected && board.selection=="Recordings" && board.selectedApp==nil,"finished recordings beside scheduler")
        _=board.move(.up);check(board.recordSelected,"up returns to scheduler")
        _=board.move(.down);_=board.move(.left)
        check(board.area == .stations && board.station?.number=="8","recordings returns to same station")
        _=board.move(.right);_=board.move(.down);_=board.move(.down)
        check(board.area == .links && board.linkTitle=="Stan Sport","handoff")
        _=board.move(.down);check(board.linkTitle=="Refresh guide","no other app")
        _=board.move(.left);_=board.move(.up);_=board.move(.up);_=board.move(.right);_=board.move(.right)
        check(board.tab == .stan && board.rows.count==1 && !board.station!.available(110),"upcoming only")
        board.enter()
        check(board.selection.contains("Evening") && board.selection.contains("Starts") && !board.selection.contains("Signing Off"),"upcoming VoiceOver")
        board.refresh(list,time:150)
        check(board.station?.available(150)==true && board.station?.current(150)?.title=="Evening","boundary")
        let slot=board.station!
        board.tab = .stars;board.stars=[slot.id];board.refresh(list,time:210);board.enter()
        check(board.station?.action(210)=="Off air" && slot.offAirNote(210,guideMissing:false).hasPrefix("No event"),"expired saved slot")
        check(board.selection.contains("Off air") && board.selection.contains("No event listed"),"expired VoiceOver")
        check(slot.action(110)=="Select for start time" && slot.offAirNote(110,guideMissing:false)=="Upcoming event","upcoming saved slot")
        board.refresh(list,time:210,guideMissing:true)
        check(board.selection.contains("Guide unavailable") && !board.selection.contains("Off air"),"missing guide VoiceOver")
        check(board.guideMissing && slot.offAirNote(210,guideMissing:true)=="Guide unavailable","guide unavailable")
        board.refresh(list,time:150)
        board.tab = .stars;board.enter()
        check(board.rows.count==1 && board.toggle()==false && board.area == .filters,"unsave last")
        board.refresh([],time:150);board.enter();check(board.area == .links,"empty guide fallback")
        var child=server;child.viewer=Viewer(name:"child",libraries:[])
        check(SportsDVR(mockDVR,server:child)==nil,"restricted profile")
        do {_ = try await SportsFeed(api:PlexAPI(child,mock:URLSession(configuration:cfg)),tuner:mock).load(time:123);preconditionFailure()}catch{}
        check(MockSport.events().count==3,"child makes no request")
        let (_,fallback,offline)=try await feed.load(time:40404)
        check(offline && !fallback.isEmpty && fallback.allSatisfy{$0.shows.isEmpty},"grid failure distinguished from empty tab")
        var missingBoard=SportsBoard()
        missingBoard.refresh(fallback,time:40404,guideMissing:true);_=missingBoard.move(.right)
        check(missingBoard.tab == .plex && missingBoard.rows.count==4 && missingBoard.station?.available(40404)==true,"Plex list survives a missing guide")
        var invalid=mockDVR
        invalid["epgIdentifier"]="../malformed";check(SportsDVR(invalid,server:server)==nil,"path")
        invalid=mockDVR
        var dev=mockDVR.many("Device")[0];dev["uri"]="http://192.168.44.12:9191/hdhr";invalid["Device"]=[dev]
        check(SportsDVR(invalid,server:server)==nil,"different host")
        let tuners=SportsTuner.choices([invalid,mockDVR],server:server)
        check(tuners.count==2 && tuners.first?.origin=="http://192.168.44.12:9191","separate Plex tuner allowed by selection")
        check(SportsDVR(mockDVR,server:server,selection:tuners[0])==nil,"changed endpoint rejected")
        check(SportsDVR(invalid,server:server,selection:tuners[0])?.device=="5","selected endpoint verified")
        check(SportsTuner.choices([mockDVR],server:child).isEmpty,"no child discovery")
        for uri in ["http://example.invalid:1234","https://10.0.0.8:8080","http://127.0.0.1:9191","http://10.0.0.1:0","http://10.0.0.1:8080/a","http://10.0.0.1:8080?test","http://10.0.0.1:65536"] {
            check(!SportsTuner(origin:uri,device:"5",dvrID:"2").valid,"reject unexpected tuner")
        }
        let suite="Sports."+UUID().uuidString
        let prefs=UserDefaults(suiteName:suite)!
        defer {prefs.removePersistentDomain(forName:suite)}
        check(SportsSettings.read(server,prefs:prefs)==SportsSettings(),"opt in only")
        for mask in 0..<16 {
            let enabled=SportsApp.allCases.enumerated().compactMap{mask & (1 << $0.offset) != 0 ? $0.element:nil}
            let settings=SportsSettings(providers:Set(enabled),tuner:mask>=8 ? tuners.last:nil)
            settings.save(server,prefs:prefs)
            check(SportsSettings.read(server,prefs:prefs)==settings,"persist choices")
            check(SportsSettings.read(child,prefs:prefs)==SportsSettings(),"no child room settings")
            var state=SportsBoard();state.configure(settings)
            if mask>=8 {
                state.enter()
                check(state.recordSelected,"empty guide opens scheduler")
                _=state.move(.down)
                check(state.recordingsSelected,"recordings reachable without an active channel")
                _=state.move(.down)
            }else{check(state.tabs.isEmpty,"app-only guide hidden")}
            check(state.recordEnabled==(mask>=8),"record only with tuner")
            for app in enabled {
                check(state.selectedApp==app && state.linkTitle==app.title,"dynamic link order")
                _=state.move(.down)
            }
            if mask>=8 {check(state.refreshSelected,"refresh present");_=state.move(.down)}
            check(state.linkTitle=="Manage sports","can always edit sports")
            _=state.move(.down)
            check(state.link==state.manageIndex,"bottom clamps")
            if mask<8 {check(state.move(.left),"left returns to sidebar")}
        }
        check(SportsApp.foxtel.url.absoluteString=="https://watch.foxtel.com.au/sport" && SportsApp.foxtel.store != nil,"Foxtel link")
        check(SportsApp.kayo.url.absoluteString=="https://kayosports.com.au/schedule" && SportsApp.kayo.store != nil,"Kayo link")
        var unknown=mockRows[0];unknown["drm"]=nil
        check(dvr.stations([unknown],[]).isEmpty,"missing drm")
        var wrong=mockLineup;wrong["GuideName"]="Other"
        check((try? dvr.request(list[0],lineup:[wrong]))==nil,"lineup mismatch")
        for suffix in ["?auth=abc","/other","#x","&profile=other"] {
            wrong=mockLineup;wrong["URL"]=mockLineup.s("URL")+suffix
            check((try? dvr.request(list[0],lineup:[wrong]))==nil,"ambiguous URL")
        }
        for location in ["https://example.invalid"+testPath,"//x.invalid/","/proxy/hls/other/index.m3u8",testPath+"?token=private"] {
            let r=HTTPURLResponse(url:server.base,statusCode:302,httpVersion:nil,headerFields:["Location":location,"X-Dispatcharr-Session-Token":testToken])!
            check((try? SportSession(origin:testOrigin,reply:r))==nil,"reject redirect")
        }
        let base="/video/:/transcode/universal/session/"+uid+"/"
        let sessionKey="/livetv/sessions/"+uid
        let reply=try JSONSerialization.data(withJSONObject:["MediaContainer":["Metadata":[["key":sessionKey]]]])
        let sessionName=try PlexSportStream.sessionPath(reply)
        check(sessionName==sessionKey,"Plex DVR session validated")
        let episode:Object=["Media":[["uuid":uid]]]
        let operation:Object=["Metadata":[episode]]
        let sub:Object=["MediaGrabOperation":[operation]]
        let response:Object=["MediaSubscription":[sub]]
        let nested=try JSONSerialization.data(withJSONObject:["MediaContainer":response])
        check((try? PlexSportStream.sessionPath(nested))==sessionKey,"nested DVR response")
        let unsafe=try JSONSerialization.data(withJSONObject:["MediaContainer":["Metadata":[["key":sessionKey+"/other"]]]])
        check((try? PlexSportStream.sessionPath(unsafe))==nil,"invalid Plex session")
        func rewrite(_ path:String,_ directory:String="")->String?{
            guard let out=try? PlexSportStream.playlist(Data(("#EXTM3U\n"+path+"\n").utf8),prefix:base,directory:directory) else{return nil}
            return String(decoding:out,as:UTF8.self)
        }
        check(rewrite(base+"base/index.m3u8?foo=example")=="#EXTM3U\nbase/index.m3u8\n","remove parameters")
        check(rewrite(base+"base/00001.ts","base/")=="#EXTM3U\n00001.ts\n","session segment")
        check(rewrite("session/"+uid+"/base/index.m3u8")=="#EXTM3U\nbase/index.m3u8\n","PMS relative master path")
        check(rewrite("session/"+uid+"/base/0.ts","base/")=="#EXTM3U\n0.ts\n","PMS relative segment path")
        for path in ["session/unknown/base/index.m3u8","../x.ts","//example.com/a.ts","https://example.com/a.ts","/another/index.m3u8","%2e.ts","#EXT-X-KEY:URI=wrong"] {
            check(rewrite(path)==nil,"reject playlist redirect")
        }
        let lease=try await feed.tune(list[0])
        check(lease.playlist.absoluteString==testOrigin+testPath,"HLS session")
        check(lease.timeline==nil,"a direct tuner playlist never sends Plex timelines")
        let badRating=try JSONSerialization.data(withJSONObject:["MediaContainer":["Video":["key":sessionKey,"ratingKey":"../outside"]]])
        let anonymous=try PlexSportStream.liveTarget(badRating)
        check(anonymous.ratingKey==nil && anonymous.key==sessionKey,"ignore invalid rating keys")
        await lease.close(using:mock)
        check(MockSport.events().last!.hasPrefix("DELETE "),"release")
        let p=SportPlayback()
        p.start(list[0],feed:feed){_ in preconditionFailure("callback after dismissal")}
        for _ in 0..<100 {
            if MockSport.events().filter({$0.hasPrefix("GET /proxy/ts/stream/")}).count==2 {break}
            try await Task.sleep(nanoseconds:5_000_000)
        }
        p.stop();p.stop()
        try await Task.sleep(nanoseconds:450_000_000)
        check(MockSport.events().filter{$0.hasPrefix("DELETE ")}.count==2,"lease closed exactly once on early Back")
        check(p.player.currentItem==nil,"no item after Back")
        MockSport.lock.withLock{MockSport.redirect=true}
        let countBefore=MockSport.events().count
        let route=try await feed.tune(list[0])
        let baseURL=route.playlist.deletingLastPathComponent()
        guard let timeline=route.timeline else{preconditionFailure("Plex relay lacks timeline")}
        await timeline.send(.buffering,seconds:.nan)
        await timeline.send(.playing,seconds:1.25) // Simulate a failed update, keep the stream.
        await timeline.send(.paused,seconds:3)
        await timeline.send(.playing,seconds:3601.5) // Outlive the guide slot.
        check(MockSport.lock.withLock{MockSport.timelines}==["buffering 0","playing 1250","paused 3000","playing 3601500"],"Plex state and position, including a rejected update")
        check(MockSport.lock.withLock{MockSport.consumer != nil && MockSport.consumer != server.client},"distinct viewing id linked from tune to stop")
        check(route.playlist.host=="127.0.0.1" && route.playlist.query==nil,"local only playlist")
        let session=URLSession(configuration:.ephemeral)
        defer{session.invalidateAndCancel()}
        let (master,_)=try await session.data(from:route.playlist)
        let manifest=String(decoding:master,as:UTF8.self)
        check(manifest.contains("base/index.m3u8") && !manifest.contains("token"),"master URL stays local")
        let (chunkList,_)=try await session.data(from:baseURL.appendingPathComponent("base/index.m3u8"))
        check(String(decoding:chunkList,as:UTF8.self).contains("00001.ts"),"media playlist")
        let (segment,_)=try await session.data(from:baseURL.appendingPathComponent("base/00001.ts"))
        check(segment==Data([71,0,0]),"media segment")
        await timeline.send(.stopped,seconds:3603)
        check(MockSport.lock.withLock{MockSport.timelines.last}=="stopped 3603000","final timeline state")
        await route.close(using:mock)
        await route.close(using:mock)
        let requests=MockSport.events().dropFirst(countBefore)
        check(requests.contains("POST /livetv/dvrs/2/channels/1/tune") && !requests.contains(where:{$0.hasPrefix("GET /proxy/ts/")}),"Plex only for redirect profiles")
        check(requests.filter{$0.hasSuffix("/stop")}.count==1,"release only own transcode")
        print("Sports PASS",count,"checks including cancel during tune")
    }
}
