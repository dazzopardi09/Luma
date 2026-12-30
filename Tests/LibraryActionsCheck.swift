import Foundation

// Synthetic server, reachable only via URLProtocol in the offline test target.
final class LibraryFixture:URLProtocol {
    static let lock=NSLock()
    static var deleted=false,removed=false,changed=false,log=[String]()
    static func start(){
        lock.lock();defer{lock.unlock()}
        deleted=false;removed=false;changed=false;log=[]
    }
    static func writes()->[String] {
        lock.lock();defer{lock.unlock()};return log
    }
    static func version(_ id:Int,_ path:String?=nil)->Object {
        let part=100+id
        return ["id":id,"videoResolution":id==80 ? "4k":"1080","Part":[["id":part,"key":"/library/parts/\(part)/file","file":path ?? "/fictional/Title-\(id).mkv","size":6000000000]]]
    }
    static func row(_ n:Int)->Object{
        var r=EpisodeServer.row(n)
        r["key"]="/library/metadata/\(n)";r["Media"]=[version(n)]
        if n==24 {r["grandparentTitle"]="Fixture series"}
        return r
    }
    override class func canInit(with request:URLRequest)->Bool {request.value(forHTTPHeaderField:"X-Plex-Token")?.hasPrefix("manage.")==true}
    override class func canonicalRequest(for request:URLRequest)->URLRequest {request}
    override func stopLoading(){}
    override func startLoading(){
        Self.lock.lock();defer{Self.lock.unlock()}
        let u=request.url!,path=u.path,verb=request.httpMethod!,mode=request.value(forHTTPHeaderField:"X-Plex-Token")!
        precondition(u.host=="10.0.0.8" && u.port==32400 && !u.absoluteString.contains("manage.") && !u.absoluteString.contains("fictional"))
        var status=200,reply=Object()
        if verb != "GET" {Self.log.append(verb+" "+path+(u.query.map{"?"+$0} ?? ""))}
        switch (verb,path) {
        case ("GET","/"):
            reply=["machineIdentifier":mode=="manage.wrong" ? "unexpected":request.value(forHTTPHeaderField:"X-Plex-Client-Identifier")!,"allowMediaDeletion":mode != "manage.disabled"]
        case ("GET","/hubs/continueWatching"):
            let ids=Self.removed || Self.deleted ? [80]:[24,80]
            reply=["Hub":[["Metadata":ids.map(Self.row)]]]
            if mode=="manage.malformed",Self.removed {reply=[:]}
        case ("PUT","/actions/removeFromContinueWatching"):
            precondition(u.query=="ratingKey=24")
            if mode=="manage.denied" {status=403}else{Self.removed=true}
        case ("GET","/library/metadata/13/children"):
            var other=Self.row(23)
            if mode=="manage.shared" {other["Media"]=[Self.version(23,"/fictional/Title-24.mkv")]}
            reply=["Metadata":[Self.row(24),other],"totalSize":mode=="manage.partial" ? 3:2]
        case ("GET","/library/metadata/23"):
            reply=["Metadata":[Self.row(23)]]
        case ("GET","/library/metadata/24"),("GET","/library/metadata/80"):
            let id=path.hasSuffix("24") ? 24:80
            var r=Self.row(id)
            if mode=="manage.changed" && Self.changed {r["Media"]=[Self.version(id,"/fictional/replaced.mkv")]}
            if mode=="manage.multi" {r["Media"]=Self.deleted ? [Self.version(80)]:[Self.version(80),Self.version(81)]}
            else if Self.deleted {status=404}
            reply=["Metadata":[r]]
        case ("DELETE","/library/metadata/24/media/24"),("DELETE","/library/metadata/80/media/81"),("DELETE","/library/metadata/80/media/80"):
            precondition(u.query==nil)
            if mode=="manage.denied" {status=403}
            else if mode=="manage.lost" {client!.urlProtocol(self,didFailWithError:URLError(.timedOut));return}
            else if mode != "manage.ackonly" {Self.deleted=true}
        default:preconditionFailure("Unexpected test endpoint "+path)
        }
        let data=try! JSONSerialization.data(withJSONObject:["MediaContainer":reply])
        client!.urlProtocol(self,didReceive:HTTPURLResponse(url:u,statusCode:status,httpVersion:nil,headerFields:nil)!,cacheStoragePolicy:.notAllowed)
        client!.urlProtocol(self,didLoad:data);client!.urlProtocolDidFinishLoading(self)
    }
}
@MainActor enum LibraryActionsCheck {
    static func run() async throws {
        var checks=0
        func check(_ pass:Bool,_ name:String){precondition(pass,name);checks+=1}
        let episode=Title(LibraryFixture.row(24))!,movie=Title(LibraryFixture.row(80))!
        var models=[Catalog]()
        defer {
            for m in models {
                m.pauseWarmup()
                for k in UserDefaults.standard.dictionaryRepresentation().keys where k.hasPrefix(m.scope) {
                    UserDefaults.standard.removeObject(forKey:k)
                }
            }
        }
        func make(_ mode:String="ok",_ movieFirst:Bool=false)->Catalog {
            let key=UUID().uuidString
            var s=PlexServer(name:"Test",id:key,token:"manage."+mode,client:key,base:URL(string:"http://10.0.0.8:32400")!)
            if mode=="child" {s.viewer=Viewer(name:"Child",libraries:["5"])}
            let m=Catalog(s,{fatalError()},{fatalError()})
            m.screen=Browse(key:"home",heading:"Home")
            let items=movieFirst ? [movie,episode]:[episode,movie]
            m.screen.set([Rail("Continue Watching",items),Rail("Recently Added",items)])
            m.updateContinue(items);models.append(m);return m
        }
        func choose(_ m:Catalog,_ label:String) {
            guard let panel=m.panel,let i=panel.items.firstIndex(where:{$0.name==label}) else{fatalError("Missing "+label)}
            for _ in 0..<abs(panel.cursor-i){m.move(panel.cursor>i ? .up:.down)}
            check(m.panel?.cursor==i,"remote focus "+label);m.select()
        }
        func settle(_ m:Catalog)async throws{
            for _ in 0..<600 where m.pending != nil {try await Task.sleep(for:.milliseconds(5))}
            check(m.pending==nil && !m.savingWatch,"operation returned control")
        }
        let clear="Remove from Continue Watching",remove="Remove for my Plex account"
        let del="Delete episode from disk…",film="Delete movie from disk…"
        let confirm="Delete this file permanently"
        LibraryFixture.start()
        let m=make()
        m.quickMenu();choose(m,clear);choose(m,remove);try await settle(m)
        check(m.error==nil && m.screen.selected?.id==movie.id,"next Continue Watching card")
        check(m.screen.rails.last?.titles.first?.offset==45 && m.screen.rails.last?.titles.first?.watched==false,"did not alter progress or history")
        check(LibraryFixture.writes()==["PUT /actions/removeFromContinueWatching?ratingKey=24"],"only row dismissal")
        for mode in ["malformed","denied"] {
            LibraryFixture.start()
            let fail=make(mode)
            fail.quickMenu();choose(fail,clear);choose(fail,remove);try await settle(fail)
            check(fail.error != nil && fail.screen.selected?.id==episode.id && LibraryFixture.writes().count==1,"no false success or repeat "+mode)
        }
        LibraryFixture.start()
        let kid=make("child")
        kid.quickMenu();check(kid.panel?.items.contains(where:{$0.name==del})==false,"restricted deletion hidden")
        choose(kid,clear)
        check(kid.screen.selected?.id==movie.id && LibraryFixture.writes().isEmpty,"profile-local hide")
        do{_=try await kid.api.diskSelection(movie);fatalError("child bypass")}catch LibraryActionError.notAllowed{}
        check(!DiskSelection.eligible(Title(EpisodeServer.row(10))!) && !DiskSelection.eligible(Title(EpisodeServer.row(12))!),"no series or season deletes")
        var fake=episode;fake.id="discover.24";check(!DiskSelection.eligible(fake),"no Discover deletes")
        let d=make()
        var show=SceneDetail(title:Title(EpisodeServer.row(10))!)
        show.title.info.total=2;show.title.info.completed=1
        var season=Title(EpisodeServer.row(13))!
        season.info.total=2;season.info.completed=1
        show.seasons=[season]
        show.episodes=[episode,Title(LibraryFixture.row(23))!];show.line=2
        d.detail=show;d.episodeOptions();choose(d,del);try await settle(d)
        check(d.panel?.cursor==0 && d.panel?.items.first?.name=="Cancel","cancel default")
        let message=d.panel?.note ?? ""
        check(message.contains("S2 E4") && message.contains("Fixture series") && message.contains("Title-24.mkv") && !message.contains("/fictional"),"exact file safe basename")
        d.move(.down);d.select(quick:true)
        check(d.panel?.cursor==1 && LibraryFixture.writes().isEmpty,"Play cannot delete")
        d.back();check(d.panel==nil && LibraryFixture.writes().isEmpty,"Back is safe")
        d.episodeOptions();choose(d,del);try await settle(d);d.select()
        check(d.panel==nil && LibraryFixture.writes().isEmpty,"repeated Select defaults to cancel")
        d.episodeOptions();choose(d,del);try await settle(d);choose(d,confirm);d.select();try await settle(d)
        check(d.error==nil && d.detail?.focusedEpisode?.id=="23","neighbouring episode has focus")
        check(d.detail?.title.info.total==1 && d.detail?.title.watched==true && d.detail?.seasons.first?.info.total==1,"series and season totals after final file")
        check(d.screen.rails.allSatisfy{!$0.titles.contains(where:{$0.id==episode.id})},"deleted episode removed from all shelves")
        check(LibraryFixture.writes()==["DELETE /library/metadata/24/media/24"],"one version only")
        d.pauseWarmup()
        for mode in ["shared","changed","wrong","disabled","partial","denied","lost","ackonly"] {
            LibraryFixture.start()
            let fail=make(mode)
            fail.quickMenu();choose(fail,del);try await settle(fail)
            if mode != "wrong" && mode != "disabled" {
                LibraryFixture.changed=true
                choose(fail,confirm);try await settle(fail)
            }
            check(fail.error != nil && fail.screen.selected?.id==episode.id,"kept item on "+mode)
            check(LibraryFixture.writes().count==(["denied","lost","ackonly"].contains(mode) ? 1:0),"blocked or exactly one request on "+mode)
        }
        LibraryFixture.start()
        let multi=make("multi",true)
        var copy=LibraryFixture.row(80);copy["Media"]=[LibraryFixture.version(80),LibraryFixture.version(81)]
        multi.detail=SceneDetail(title:Title(copy)!)
        multi.more(multi.detail!);choose(multi,film);try await settle(multi)
        check(multi.panel?.title=="Which version?" && multi.panel?.cursor==0,"safe version picker")
        multi.move(.down);multi.move(.down);multi.select()
        check(multi.panel?.cursor==0 && multi.panel?.note?.contains("Title-81.mkv")==true && multi.panel?.note?.contains("Version 2 of 2")==true,"selected file only")
        choose(multi,confirm);try await settle(multi)
        check(multi.error==nil && multi.screen.rails.last?.titles.first?.editions.first?.id=="80","movie and remaining version retained")
        check(LibraryFixture.writes()==["DELETE /library/metadata/80/media/81"],"never delete the whole item")
        multi.pauseWarmup()
        LibraryFixture.start()
        let single=make("ok",true)
        single.quickMenu();choose(single,film);try await settle(single);choose(single,confirm);try await settle(single)
        check(single.error==nil && !single.screen.rails.last!.titles.contains(where:{$0.id=="80"}),"single-version film disappears after confirmation")
        check(LibraryFixture.writes()==["DELETE /library/metadata/80/media/80"],"single movie media only")
        var compound=LibraryFixture.row(80)
        var media=LibraryFixture.version(80);media["Part"]=media.many("Part")+media.many("Part");compound["Media"]=[media]
        do {_=try DiskSelection(Title(compound)!,row:compound,scope:"fake");fatalError("compound delete")}catch LibraryActionError.ambiguous{}
        let windows=try DiskVersion(LibraryFixture.version(87,#"D:\Private\Library\Folder\Movie.mkv"#))
        check(windows.name=="Movie.mkv" && !windows.label.contains("Private"),"Windows basename only")
        let long=String(repeating:"A",count:56)
        for pair in [["/first/film.mkv","/second/FILM.mkv"],["/first/"+long+"1"+long,"/second/"+long+"2"+long]] {
            var copies=LibraryFixture.row(80)
            copies["Media"]=[LibraryFixture.version(82,pair[0]),LibraryFixture.version(83,pair[1])]
            do {_=try DiskSelection(Title(copies)!,row:copies,scope:"test");fatalError("ambiguous choice accepted")}
            catch LibraryActionError.ambiguous {check(true,"ambiguous display after case folding or truncation blocked")}
        }
        print("PASS",checks,"remote dismissal, exact movie and episode deletion, opt-outs, failures and retention checks")
    }
}
