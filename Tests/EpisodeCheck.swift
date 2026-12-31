import Foundation

// The tvOS player is replaced only at the instant Catalog requests playback.
final class Screening {
    let state:SceneDetail, start:Double
    var queue=[Title]()
    var restore:((Title)throws->SceneDetail)?
    var commit:((SceneDetail,Double,Bool)->Void)?
    var onSeason:((Title,[Title])->Void)?
    var onClose:((Double,Bool,String?)->Void)?
    init(api:PlexAPI,detail:SceneDetail,at:Double){state=detail;start=at}
}
enum RepairPreview {static func decode(_ data:Data)->Data?{fatalError()}}
struct ImagePool {let cache=NSCache<NSString,NSData>();static let shared=ImagePool();func warm(_ t:Title,api:PlexAPI) async{}}
struct NavigationSound {func stop(){};func moved(from:LibraryFocus,to:LibraryFocus,enabled:Bool){}}
extension Catalog {
    var playerChoice:(mode:String,target:String?){("Off",nil)}
    var transferMode:String{"Off"}
    func configurePlayer(){fatalError()}
    func transfer(_ d:SceneDetail,at:Double?,plan:HandoffPlan,room:HandoffRoom,target:String){fatalError()}
    func whereToWatch(_ t:Title){fatalError()}
    func chooseSource(_ w:WatchChoices){fatalError()}
    func showTrailers(_ t:Title){fatalError()}
    func chooseTrailer(_ t:TrailerMenu){fatalError()}
    func selectSport(quick:Bool){fatalError()}
}

final class EpisodeServer:URLProtocol {
    static func session()->URLSession {
        let config=URLSessionConfiguration.ephemeral
        config.protocolClasses=[LibraryFixture.self,EpisodeServer.self]
        return URLSession(configuration:config)
    }
    override class func canInit(with request:URLRequest)->Bool{true}
    override class func canonicalRequest(for request:URLRequest)->URLRequest{request}
    override func stopLoading(){}
    static func row(_ id:Int)->Object {
        let kind=id==10 ? "show":id<20 ? "season":id==80 ? "movie":"episode"
        let season=id==21 ? 0:id==22 ? 1:2
        let part=String(id+100)
        var item:Object=["ratingKey":id,"guid":"plex://\(kind)/\(id)","librarySectionID":"5","type":kind,
                         "title":"Item \(id)","index":kind=="season" ? id-11:id-20,"duration":1200000,
                         "parentRatingKey":kind=="season" ? 10:11+season,"grandparentRatingKey":10,"parentIndex":season,
                         "thumb":"/library/metadata/\(id)/thumb","summary":"Story \(id)",
                         "Media":[["id":id,"Part":[["id":part,"key":"/library/parts/\(part)/file"]]]]]
        if id==24 || id==22 {item["viewOffset"]=45000}
        if id==23 {item["viewCount"]=1}
        if id==25 {item.removeValue(forKey:"parentRatingKey")}
        return item
    }
    static let lock=NSLock()
    static var log=[String]()
    private static var finishedElsewhere=0
    static func finish(_ id:Int){lock.lock();finishedElsewhere=id;lock.unlock()}
    static func take()->[String]{lock.lock();defer{log=[];lock.unlock()};return log}
    override func startLoading(){
        let url=request.url!
        precondition(request.httpMethod=="GET" && url.host=="10.0.0.8")
        let path=url.path.replacingOccurrences(of:"/library/metadata/",with:"")
        let mode=request.value(forHTTPHeaderField:"X-Plex-Token")!
        Self.lock.lock();Self.log.append(path);let attempt=Self.log.count;Self.lock.unlock()
        if path=="12/children" {
            if mode=="dropFirst" && attempt==1 {return}
            if mode=="deny" {
                client!.urlProtocol(self,didReceive:HTTPURLResponse(url:url,statusCode:403,httpVersion:nil,headerFields:nil)!,cacheStoragePolicy:.notAllowed)
                client!.urlProtocolDidFinishLoading(self);return
            }
            if mode=="alwaysLost" || (mode=="disconnect" && attempt==1) {
                client!.urlProtocol(self,didFailWithError:URLError(.networkConnectionLost));return
            }
        }
        if mode=="tuner" {
            let body:Object
            switch path {
            case "/livetv/dvrs":
                let mapping:Object=["channelKey":7,"deviceIdentifier":55,"enabled":1]
                let device:Object=["key":3,"model":"Dispatcharr HDHomeRun","status":"alive","state":"enabled",
                                   "uri":"http://10.0.0.4:9292/hdhr","ChannelMapping":[mapping]]
                body=["Dvr":[["key":2,"epgIdentifier":"tv.plex.providers.epg.xmltv:2","Device":[device]] as Object]]
            case "/media/grabbers/devices/3/channels":
                body=["DeviceChannel":[["key":7,"identifier":55,"name":"ESPN","drm":0] as Object]]
            case "/tv.plex.providers.epg.xmltv:2/grid":body=["Metadata":[]]
            default:fatalError("setup must only read Plex channel data")
            }
            let data=try! JSONSerialization.data(withJSONObject:["MediaContainer":body])
            client!.urlProtocol(self,didReceive:HTTPURLResponse(url:url,statusCode:200,httpVersion:nil,headerFields:nil)!,cacheStoragePolicy:.notAllowed)
            client!.urlProtocol(self,didLoad:data);client!.urlProtocolDidFinishLoading(self);return
        }
        var values=[Object](),status=200
        switch path {
        case "/library/all":
            let ids=URLComponents(url:url,resolvingAgainstBaseURL:false)!.queryItems!.first{$0.name=="guid"}!.value!.components(separatedBy:",")
            precondition(ids.count<=12)
            var watched=Self.row(80)
            watched["guid"]=ids.first!;watched["viewCount"]=1
            values=[watched]
            if mode=="noMatch"{status=503}
        case "/library/sections/5/all":values=(80..<88).map{id in var r=Self.row(80);r["ratingKey"]=id;return r}
        case "/library/sections/7/all":values=[Self.row(10)]
        case "/library/sections/8/all","/library/sections/9/all":
            if mode=="holdSection" {return}
            if mode=="missingSection" {status=503}
            values=[Self.row(path.contains("/9/") ? 10:80)]
        case "999/children" where mode=="stack":values=[]
        case "999" where mode=="stack":values=[Self.pick(999,shows:true)]
        case "10/children":values=[11,12,13].map(Self.row)
        case "11/children":values=[Self.row(21)]
        case "12/children":values=[Self.row(22)]
        case "13/children":
            values=[23,24,26].map(Self.row)
            if mode=="broken" {status=503}
            if mode=="slow" {return} // wait for an explicit Back / cancellation
            if mode=="stale" {values[1]["guid"]="changed"}
            if mode=="wrong" {values[1]["grandparentRatingKey"]=66}
            if mode=="restricted" {values[2]["librarySectionID"]="8"}
        case "/hubs/continueWatching":values=[Self.row(22)]
        default:
            guard let id=Int(path),mode=="picks" || [10,21,22,23,24,25,26,80].contains(id) else{fatalError(path)}
            if id==26 && mode=="stallEpisode" {return}
            values=[Self.row(id)]
            if id==26 && mode=="replacedEpisode" {values[0]["guid"]="different"}
        }
        if mode=="askComedy" && path=="/library/sections/5/all" {
            values=(81...85).map{id in
                var row=Self.pick(id)
                row["Genre"]=[["tag":"Comedy"]];row["duration"]=id==84 ? 5400000:4890000
                if id==85 {row["viewCount"]=1}
                return row
            }
        }
        if mode=="stack" {
            if path=="10" {values[0]["Genre"]=[["tag":"Drama"]]}
            if path=="/library/sections/7/all" {values=[Self.pick(999,shows:true)]}
        }
        if mode=="picks" {
            if path.hasPrefix("/library/sections/") {
                let shows=path.contains("/7/")
                let start=shows ? 10:80
                Self.lock.lock();let externalID=Self.finishedElsewhere;Self.lock.unlock()
                values=(start..<(start+15)).map{id in
                    var value=Self.pick(id,shows:shows)
                    if id==externalID {value["viewCount"]=1}
                    return value
                }
            }else if let n=Int(path) {values=[Self.pick(n,shows:n<80)]}
        }
        let data=try! JSONSerialization.data(withJSONObject:["MediaContainer":["Metadata":values]])
        client!.urlProtocol(self,didReceive:HTTPURLResponse(url:url,statusCode:status,httpVersion:nil,headerFields:nil)!,cacheStoragePolicy:.notAllowed)
        client!.urlProtocol(self,didLoad:data)
        client!.urlProtocolDidFinishLoading(self)
    }
}

@main enum EpisodeCheck {
    @MainActor static func main() async throws {
        try await LibraryActionsCheck.run()
        try listChecks()
        var count=0
        func check(_ pass:Bool,_ name:String){precondition(pass,name);count+=1}
        let fixture=UUID().uuidString
        var scopes=[String]()
        defer {
            for key in UserDefaults.standard.dictionaryRepresentation().keys where scopes.contains(where:{key.hasPrefix($0)}) {
                UserDefaults.standard.removeObject(forKey:key)
            }
        }
        func item(_ id:Int)->Title{Title(EpisodeServer.row(id))!}
        @MainActor func make(_ source:String="home",_ id:Int=24,_ mode:String="regular")->Catalog {
            var server=PlexServer(name:"Test",id:fixture,token:mode,client:"fixture",base:URL(string:"http://10.0.0.8:32400")!)
            if mode=="restricted" || mode=="dropFirst" {server.viewer=Viewer(name:"Child",libraries:["5"])}
            let m=Catalog(server,{fatalError()},{fatalError()})
            scopes.append(m.scope)
            m.screen=Browse(key:source,heading:source)
            let tiles=[item(80),item(id)]
            if source=="home" || source=="collections" {m.screen.set([Rail("Continue Watching",tiles)])}
            else {m.screen.grid(tiles)}
            m.screen.jump(row:0,column:1)
            return m
        }
        do {
            let settings=make("home",24,"settings")
            settings.move(.left);settings.move(.left)
            for _ in settings.entries {settings.move(.down)}
            settings.select()
            guard let menu=settings.panel else{fatalError("missing Settings")}
            check(menu.groups.map(\.name)==["Profile & AI","Home & sidebar","Appearance","Playback","Library & server"],"settings groups")
            check(menu.groups.flatMap{Array($0.rows)}==Array(menu.items.indices),"all rows covered once")
            check(menu.cursor==0 && !menu.onGroups && menu.items[0].name=="Set up Luma" && menu.items[1].name=="AI providers","direct AI row")
            check(menu.items.last?.name=="Sign out of Test","sign out last")
            func row()->String {
                guard let panel=settings.panel else{return "closed"}
                return panel.items[panel.cursor].name
            }
            let updates=make("home",24,"updates")
            updates.settings()
            check(updates.panel?.items[4].name=="Software updates","owner settings updates")
            let payload=Data(#"{"schema":1,"build":999,"notes":["One change"]}"#.utf8)
            let release=try! LumaRelease.parse(payload)
            check(release.build==999 && release.digest.count==64,"pinned release")
            check((try? LumaRelease.parse(Data("{}".utf8)))==nil,"malformed feed")
            updates.availableVersion=release
            updates.versionMenu()
            check(updates.panel?.items.first?.name=="Update now" && updates.panel?.note?.contains("One change")==true,"update with notes")
            updates.move(.down)
            check(updates.panel?.items[updates.panel!.cursor].name=="Later","defer with remote")
            updates.back()
            check(updates.panel==nil && updates.macUpdate==nil,"Back never starts install")
            updates.versionMenu()
            updates.select()
            check(updates.macUpdate != nil && updates.panel?.items.first?.name=="Cancel","Update now starts foreground request")
            updates.back()
            check(updates.macUpdate==nil && updates.panel?.title=="Software updates","Back stops update")
            updates.back()
            check(updates.panel==nil,"Back does not reopen old update sheet")
            let scratch=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try! FileManager.default.createDirectory(at:scratch,withIntermediateDirectories:true)
            defer {try? FileManager.default.removeItem(at:scratch)}
            let request=MacUpdate(folder:scratch,release:release,current:86)
            let replyFile=scratch.appendingPathComponent("LumaUpdateStatus.json")
            let pulseFile=scratch.appendingPathComponent("LumaUpdate.json")
            try! request.pulse(ready:false)
            let answer=try! JSONSerialization.jsonObject(with:Data(contentsOf:pulseFile)) as! [String:Any]
            check(answer["ready"] as? Bool==false && answer["digest"] as? String==release.digest,"request identifies release")
            try! JSONEncoder().encode(["id":"old","phase":"ready"]).write(to:replyFile)
            check(request.status()==nil,"ignore prior confirmation")
            try! JSONEncoder().encode(["id":request.id,"phase":"ready"]).write(to:replyFile)
            check(request.status()=="ready","matching confirmation")
            request.stop()
            check(!FileManager.default.fileExists(atPath:pulseFile.path),"cancel removes request")
            updates.availableVersion=nil
            updates.versionMenu()
            check(updates.panel?.items.first?.name=="Check now","offline retry")
            updates.move(.down);updates.move(.down);updates.select()
            check(updates.panel?.title=="Set up updates","Mac instructions")
            updates.back();updates.back()
            check(updates.panel==nil,"Back from setup")
            settings.move(.down);settings.select()
            check(settings.panel?.title=="AI providers" && settings.panel?.items.contains{$0.name=="Claude"}==true && settings.pending==nil,"one step to providers")
            settings.back()
            check(row()=="AI providers" && settings.panel?.onGroups==false,"Back restores direct AI row")
            settings.move(.left);settings.move(.up);settings.move(.right)
            check(row()=="AI providers" && settings.panel?.onGroups==false,"boundary keeps selected item")
            settings.move(.down);settings.select()
            check(settings.panel?.title=="Recommendations","recommendations still reachable")
            guard let shortcut=settings.panel?.items.firstIndex(where:{$0.name=="AI providers"}) else{fatalError("missing legacy path")}
            settings.panel?.cursor=shortcut;settings.select();settings.back()
            check(row()=="AI providers" && settings.panel?.title=="Recommendations","recommended shortcut keeps its own path")
            settings.back()
            check(row()=="Recommendations","return to original row")
            settings.move(.left)
            for n in menu.groups.indices {
                if n>0 {settings.move(.down)}
                check(settings.panel?.onGroups==true && settings.panel?.groupIndex==n,"group preview follows focus")
                settings.select()
                check(settings.panel?.onGroups==false && settings.panel?.groupIndex==n && settings.pending==nil,"OK enters group without changing options")
                settings.move(.left)
            }
            settings.move(.down);settings.move(.right)
            check(row()=="Pin or reorder libraries","group boundary and right")
            for _ in menu.items {settings.move(.up)}
            for i in menu.items.indices {
                check(settings.panel?.cursor==i && row()==menu.items[i].name,"Down visits each setting")
                if ["Navigation sounds","Poster summaries","Background","Title size","Hide episode spoilers"].contains(row()) {
                    let original=settings.panel!.items[i].value
                    settings.select()
                    check(settings.panel?.cursor==i && settings.panel?.items[i].value != original,"toggle in place")
                    settings.select()
                    check(settings.panel?.cursor==i && settings.panel?.items[i].value==original,"toggle back in place")
                }
                if row()=="Playback controls" {
                    settings.select();settings.move(.down);settings.select();settings.select()
                    check(settings.panel?.title=="Playback controls" && settings.panel?.cursor==1,"return to skip back setting")
                    settings.back();check(row()=="Playback controls","Back after interval change")
                }
                settings.move(.down)
            }
            check(settings.panel?.cursor==menu.items.count-1,"no overscroll")
            settings.select();check(row()=="Cancel","sign-out stays protected")
            settings.back();check(row()=="Sign out of Test","return from confirmation")
            settings.back();check(settings.panel==nil && settings.pending==nil,"no stale settings stack")
            let child=make("home",24,"restricted")
            child.settings()
            let visible=child.panel!.items.map(\.name)
            check(child.panel?.groups.first?.name=="Profile" && visible.first=="Switch profile","restricted group")
            check(Set(visible)==Set(["Switch profile","Edit sidebar","Home shelves","Navigation sounds","Poster summaries","Background","Title size","Hide episode spoilers","Playback controls","Languages & Subtitles","Pin or reorder libraries","Restore hidden Continue Watching items","Refresh all libraries"]),"restricted settings allowlist")
            child.move(.left);child.back()
            check(child.panel==nil,"Back from group list")
            print("PASS grouped Settings, direct AI providers, focus, restrictions and Back")
        }
        @MainActor func settle(_ m:Catalog) async throws {
            for _ in 0..<400 {
                if m.pending==nil && !m.loadingEpisodes && !m.sectionsLoading {return}
                try await Task.sleep(nanoseconds:5_000_000)
            }
            fatalError("navigation timeout")
        }
        do {
            let m=make("streaming")
            let rows=(0..<14).map {i -> Title in
                let key=String(format:"%024x",i)
                return Title.fromListing(["ratingKey":key,"type":"movie","title":"Example","guid":"plex://movie/"+key])!
            }
            m.screen.grid(rows)
            let keys=m.markerQuery
            check(keys.keys.count==12,"visible streaming cards only")
            _=EpisodeServer.take()
            await m.loadListingMarkers(keys)
            check(EpisodeServer.take()==["/library/all"],"one read for the visible page")
            check(m.marker(rows[0]) == .complete && m.marker(rows[1]) == .empty,"exact streaming ID")
            // A local edit can leave the visible online IDs unchanged. Do not
            // erase unrelated ticks, and reject replies from the old revision.
            for page in ["mine","home"] {
                let mixed=make(page)
                let local=item(80)
                let tiles=[local,rows[0],rows[1]]
                if page=="home" {mixed.screen.set([Rail("My List",tiles)])}
                else {mixed.screen.grid(tiles)}
                let before=mixed.markerQuery
                await mixed.loadListingMarkers(before)
                check(mixed.marker(rows[0]) == .complete,"initial mixed page "+page)
                let saved=mixed.screen.selected?.id
                mixed.commitWatch(WatchUpdate(target:local,watched:true),verified:[:],continuing:nil)
                let after=mixed.markerQuery
                check(before.keys==after.keys && before != after,"watch edit schedules new match "+page)
                check(mixed.marker(rows[0]) == .complete && mixed.screen.rails[0].titles[0].watched,"unrelated tick preserved "+page)
                _=EpisodeServer.take()
                await mixed.loadListingMarkers(before)
                check(EpisodeServer.take().isEmpty,"reject stale revision "+page)
                await mixed.loadListingMarkers(after)
                check(EpisodeServer.take()==["/library/all"] && mixed.screen.selected?.id==saved,"refresh keeps focus "+page)
                mixed.apply(SceneDetail(title:local),seconds:0,ended:true)
                check(mixed.markerQuery != after && mixed.marker(rows[0]) == .complete,"playback preserves unrelated tick "+page)
            }
            print("PASS 12 mixed Home and My List watch refresh checks")
            let child=make("streaming",24,"restricted")
            child.screen.grid(rows)
            await child.loadListingMarkers(keys)
            check(child.visibleListings.isEmpty && child.marker(rows[0]) == .empty && EpisodeServer.take().isEmpty,"profile separation")
            let failed=make("streaming",24,"noMatch")
            failed.screen.grid(rows)
            await failed.loadListingMarkers(keys)
            check(failed.marker(rows[0]) == .empty && failed.screen.catalog.count==14,"missing library lookup")
            _=EpisodeServer.take()
            m.screen.jump(row:2,column:0)
            await m.loadListingMarkers(keys)
            check(EpisodeServer.take().isEmpty,"stale page")
            let e=item(24)
            var show=item(10),season=item(13)
            show.info.total=2;season.info.total=2
            for page in ["home","5"] {
                let c=make(page)
                if page=="home" {c.screen.set([Rail("Recent",[show,e])])}
                else {c.screen.grid([show,e])}
                c.detail=SceneDetail(title:show,seasons:[season],episodes:[e,item(26)])
                c.apply(SceneDetail(title:e),seconds:0,ended:true)
                c.apply(SceneDetail(title:e),seconds:0,ended:true)
                check(c.marker(c.screen.rails[0].titles[0]) == .partial(1,2),"parent count after playback "+page)
                check(c.marker(c.screen.rails[0].titles[1]) == .complete,"episode tick after playback "+page)
                c.apply(SceneDetail(title:item(26)),seconds:0,ended:true)
                check(c.marker(c.screen.rails[0].titles[0]) == .complete,"parent tick after final episode "+page)
                c.commitWatch(WatchUpdate(target:c.detail!.title,watched:false),verified:[:],continuing:nil)
                check(c.marker(c.screen.rails[0].titles[0]) == .empty && c.marker(c.detail!.episodes[0]) == .empty,"manual reset "+page)
            }
        }
        // canExit is the same condition Cinema uses to remove the tvOS
        // exit handler. A queued press must not take focus off the sidebar.
        for key in ["home","search","mine","collections","streaming","sports","5"] {
            let m=make(key)
            m.sections=[Section(["key":"5","type":"show","title":"Shows"])!]
            if key=="sports" {m.sports.area = .stations}
            if key=="5" {m.screen.grid((20...32).map(item));m.screen.jump(row:1,column:1)}
            check(!m.canExit,key+" consumes Back in content")
            m.back()
            if key=="sports" {
                check(!m.canExit && m.side==nil,key+" filters before sidebar")
                m.back()
            }
            check(m.side==m.here && m.canExit,key+" Back reaches exit at current sidebar entry")
            m.back()
            check(m.side==m.here && m.canExit,key+" late event never bounces to content")
            m.move(.down)
            check(m.canExit,key+" moving highlight still permits exit")
            m.display("Options",[Choice("Cancel"){}])
            check(!m.canExit,key+" panel has priority")
            m.back()
            check(m.canExit && m.panel==nil,key+" Back closes only panel")
            m.error="Temporary error"
            check(!m.canExit,key+" error has priority")
            m.back()
            check(m.canExit && m.error==nil,key+" clear error without leaving")
            m.side=m.here
            m.move(.right)
            check(!m.canExit && m.side==nil,key+" Right still enters current page")
            m.pauseWarmup()
        }
        let empty=make("search")
        empty.screen.grid([]);empty.toolbar=true
        empty.back()
        check(empty.canExit,"empty results lead to sidebar")
        empty.keyboard=true
        check(!empty.canExit,"keyboard blocks root exit")
        empty.keyboard=false;empty.switching=true
        check(!empty.canExit,"profile picker takes precedence")
        empty.switching=false;empty.repair=RepairMenu(item:item(80),kind:.poster,query:"",options:[])
        check(!empty.canExit,"repair overlay takes precedence")
        empty.back()
        check(empty.repair==nil && empty.canExit,"cancel repair before exiting")
        print("PASS",count,"Back and root routing checks")
        count=0
        for source in ["home","search","mine","collections"] {
            let m=make(source)
            m.select();try await settle(m)
            check(m.play==nil && m.error==nil && m.panel==nil && m.detail?.title.id=="10",source+" opens show directly")
            check(m.detail?.seasons.count==3 && m.detail?.season==2 && m.detail?.line==2,source+" on thumbnails")
            check(m.detail?.episodes.map(\.id)==["23","24","26"] && m.detail?.focusedEpisode?.id=="24" && m.detail?.focusedEpisode?.offset==45,source+" episode and progress")
            m.move(.right);check(m.detail?.focusedEpisode?.id=="26",source+" right without Select")
            m.move(.left);m.move(.down);check(m.detail?.line==3,source+" shortcuts")
            m.back();check(m.detail?.line==2,source+" return to row")
            m.move(.up);check(m.detail?.line==1,source+" seasons")
            m.move(.left);m.move(.down);try await settle(m)
            check(m.detail?.line==2 && m.detail?.focusedEpisode?.id=="22",source+" change season without clicking")
            m.back()
            check(m.detail==nil && m.screen.key==source && m.screen.column==1 && m.screen.selected?.id=="24",source+" one Back to source")
            m.pauseWarmup()
        }
        let show=make("search",10)
        show.select();try await settle(show)
        check(show.detail?.line==2 && show.detail?.focusedEpisode?.id=="22","show poster follows Plex continue")
        for id in [21,23] {
            let direct=make("search",id)
            direct.select();try await settle(direct)
            check(direct.detail?.line==2 && direct.detail?.focusedEpisode?.id==String(id),"special and watched results keep exact selection")
        }
        let play=make()
        play.select();try await settle(play)
        _=EpisodeServer.take()
        play.select()
        check(play.detail?.line==2 && play.detail?.focusedEpisode?.id=="24","Select keeps the thumbnail focused while opening")
        try await settle(play)
        check(EpisodeServer.take()==["24"],"one Select requests only the highlighted episode")
        check(play.play?.state.title.id=="24" && play.play?.start==45 && play.play?.queue.map(\.id)==["23","24","26"],"resume and queue")
        play.play?.commit?(play.play!.state,86,false)
        check(play.detail?.focusedEpisode?.offset==86 && play.detail?.line==2,"stopping updates selected tile")
        play.play?.onClose?(86,false,nil)
        play.pauseWarmup()
        check(play.play==nil && play.detail?.line==2 && play.detail?.focusedEpisode?.id=="24","exit onto the resumed thumbnail")
        play.back()
        check(play.detail==nil && play.screen.selected?.id=="24","no hidden Play step on Back")
        for quickPress in [false,true] {
            for id in ["23","26"] {
                let m=make()
                m.select();try await settle(m)
                // Visit Playback Options, then return to the strip and browse to a neighbour.
                m.move(.up);m.move(.up);m.move(.right);m.move(.down);m.move(.down)
                m.move(id=="23" ? .left:.right)
                check(m.detail?.line==2 && m.detail?.focusedEpisode?.id==id && m.play==nil,"browse without starting playback")
                m.select(quick:quickPress);try await settle(m)
                check(m.play?.state.title.id==id && m.play?.start==0 && m.panel==nil,"watched and unwatched neighbours play from zero on Select or Play/Pause")
                if let player=m.play {player.commit?(player.state,62,false);player.onClose?(62,false,nil)}
                m.pauseWarmup()
                check(m.play==nil && m.detail?.line==2 && m.detail?.focusedEpisode?.id==id && m.detail?.focusedEpisode?.offset==62,"leave playback on the exact neighbour")
                m.move(.down);m.move(.right);m.move(.right);m.select();try await settle(m)
                check(m.panel?.title=="Playback Options" && m.play==nil,"Down still exposes episode playback options")
                m.back();m.back()
                check(m.panel==nil && m.detail?.line==2 && m.detail?.focusedEpisode?.id==id,"Back from episode tools returns to the same thumbnail")
            }
        }
        let moved=make("home",24,"replacedEpisode")
        moved.select();try await settle(moved)
        moved.move(.right);moved.select();try await settle(moved)
        check(moved.play==nil && moved.error != nil && moved.detail?.line==2,"replacement with a different identity never plays")
        moved.back();moved.move(.left);moved.select();try await settle(moved)
        check(moved.error==nil && moved.play?.state.title.id=="24","retry another episode after a failed lookup")
        let opening=make("home",24,"stallEpisode")
        opening.select();try await settle(opening)
        _=EpisodeServer.take()
        opening.move(.right);opening.select()
        var didRequest=false
        for _ in 0..<100 where !didRequest {
            try await Task.sleep(nanoseconds:5_000_000)
            didRequest=EpisodeServer.take().contains("26")
        }
        check(didRequest,"stalled episode request reached Plex before the second click")
        opening.select()
        check(opening.pending != nil && opening.detail?.line==2,"second tap during an episode lookup does not cancel it")
        opening.back();try await settle(opening)
        check(opening.pending==nil && opening.play==nil && opening.detail?.focusedEpisode?.id=="26" && opening.detail?.line==2,"Back cancels opening without leaving the thumbnail")
        print("PASS episode click, resume, queue, neighbouring episodes, Play/Pause, playback options, Back, retry and double click")
        let quick=make()
        _=EpisodeServer.take()
        quick.select(quick:true);try await settle(quick)
        let quickRequests=EpisodeServer.take()
        check(quick.play?.state.title.id=="24" && quick.play?.start==45 && quickRequests==["24"],"quick play skips all extra lookups, got \(quickRequests)")
        quick.play?.onClose?(45,false,nil)
        try await settle(quick)
        check(quick.detail?.focusedEpisode?.id=="24" && quick.detail?.line==2 && quick.play==nil,"exit quick playback onto the episode row")
        quick.pauseWarmup()
        quick.back()
        check(quick.detail==nil,"quick playback exit has no hidden detail page")
        let movie=make("mine",80)
        movie.select();try await settle(movie)
        check(movie.detail?.title.type=="movie" && movie.play==nil,"film detail preserved")
        for mode in ["broken","stale","wrong"] {
            let standalone=make("home",24,mode)
            standalone.select();try await settle(standalone)
            check(standalone.detail?.title.id=="24" && standalone.error==nil && standalone.detail?.file != nil && standalone.actions(standalone.detail!).contains("All episodes"),"standalone fallback "+mode)
            standalone.select()
            check(standalone.play?.start==45,"standalone resume "+mode)
        }
        let orphan=make("search",25)
        orphan.select();try await settle(orphan)
        check(orphan.detail?.title.id=="25" && !orphan.actions(orphan.detail!).contains("All episodes"),"missing parent no dead action")
        let family=make("mine",24,"restricted")
        family.select();try await settle(family)
        check(family.detail?.episodes.map(\.id)==["23","24"] && family.detail?.focusedEpisode?.offset==0,"restricted libraries and local history")
        let masked=LibraryShelves.visible(family.detail!,true)
        check(masked.focusedEpisode?.name=="Episode 4" && masked.focusedEpisode?.still=="","hidden spoilers")
        family.select();try await settle(family)
        check(family.play?.state.title.id=="24" && family.play?.start==0 && family.play?.queue.map(\.id)==["23","24"],"one click respects local progress and restricted queue")
        let cancelled=make("home",24,"slow")
        _=EpisodeServer.take()
        cancelled.select()
        var observed=false
        for _ in 0..<100 where !observed {
            try await Task.sleep(nanoseconds:5_000_000)
            observed=EpisodeServer.take().contains("13/children")
        }
        check(observed && cancelled.pending != nil,"slow season in flight")
        cancelled.back()
        try await Task.sleep(nanoseconds:50_000_000)
        check(cancelled.detail==nil && cancelled.play==nil && cancelled.pending==nil && cancelled.error==nil,"Back cancels, no late fallback")
        check((try? PlexAPI.displayName(["username":"Viewer","email":"a@b"]))=="Viewer","confirmation uses Plex identity")
        check((try? PlexAPI.displayName(["username":"a@b","title":"Household"]))=="Household","confirmation avoids email")
        check((try? PlexAPI.displayName(["username":"a@b"]))==nil,"confirmation rejects missing identity")
        let labels=[Track(["id":1,"streamType":3,"index":3,"displayTitle":"English","title":"English","codec":"srt"]),Track(["id":2,"streamType":3,"index":4,"displayTitle":"English","title":"Off","codec":"srt"])]
        check(labels[0].menuLabel=="English · SRT" && labels[1].menuLabel=="English · SRT","remove duplicate and spurious Off metadata")
        check(labels[0].menuLabel(in:labels)=="English · SRT  ·  1 of 2" && labels[1].menuLabel(in:labels).hasSuffix("2 of 2"),"distinct duplicate tracks")
        let folders=make()
        folders.sections=[Section(["key":"5","title":"Movies","type":"movie"])!,Section(["key":"8","title":"Movies Other","type":"movie"])!,Section(["key":"7","title":"TV Shows","type":"show"])!]
        let films=folders.entries.firstIndex{$0.label=="Movies"}!,shows=folders.entries.firstIndex{$0.label=="TV Shows"}!
        check(folders.entries.count==9,"collapsed rail contains one entry per media type")
        do {
            let m=make()
            m.sections=folders.sections
            m.screen=Browse(key:"7",heading:"TV Shows")
            m.screen.columns=6;m.screen.alphabetic=true
            let entries=["The Raven","An Ending","Bears","11 Stars","A Dream","Clouds","Élan","Wild","The Zoo"].enumerated().map{n,name -> Title in
                var t=item(10);t.name=name;t.id=String(900+n);return t
            }
            m.screen.grid(entries)
            check(m.screen.rails.map{$0.titles.count}==[6,3] && m.screen.alphabet.map(\.label)==["#","B","C","D","E","R","W","Z"],"six posters and jump targets")
            m.screen.jump(row:0,column:5)
            let start=m.screen.selected?.id
            m.move(.right)
            check(m.usingLetters && m.screen.selectedLetter=="E","enter index from sixth poster")
            m.move(.down);check(m.screen.selected?.name=="The Raven" && m.usingLetters,"preview the first match")
            m.back();check(!m.usingLetters && m.screen.selected?.id==start,"Back cancels letter jump")
            m.move(.right);m.move(.down);m.select()
            check(!m.usingLetters && m.detail==nil && m.screen.selected?.name=="The Raven","Select lands on poster")
            m.screen.jump(row:1,column:2);m.move(.right);m.move(.up);m.move(.left)
            check(!m.usingLetters && m.screen.selected?.name=="Wild","short row enters and leaves via Left")
            m.screen.sort=1;m.screen.grid(entries)
            check(m.screen.alphabet.isEmpty,"no letters in year order")
            var poster=EpisodeServer.row(10);poster["thumb"]="/library/metadata/10/thumb/8";poster["art"]="/library/metadata/10/art/8"
            check(Title(poster)?.libraryPoster=="/library/metadata/10/thumb/8","show grid uses selected poster")
            let ep=item(24)
            check(ep.libraryPoster=="/library/metadata/10/thumb" && ep.libraryPoster != ep.still,"no episode scene for missing poster")
            print("PASS portrait six-up grid, side index preview, commit and cancel, cover selection, accents and article grouping")
        }
        do {
            check(PosterExcerpt.make("A short line."){$0.count<=15}=="A short line.","whole summary")
            check(PosterExcerpt.make("A short line. More words follow."){$0.count<=21}=="A short line.","complete sentence")
            check(PosterExcerpt.make("One two three four five six"){$0.count<=11}=="One two…","whole words with ellipsis")
            let m=make("7",10,"previews")
            m.sections=folders.sections
            var show=item(10);show.type="show";show.summary="  One\n\n  true story. "
            var film=item(80);film.type="movie";film.name="Voyage";film.summary="Another world."
            var missing=film;missing.id="900";missing.summary=" \n\t"
            var episode=item(24);episode.summary="A spoiler."
            m.screen.grid([show,missing,episode],restore:show.id)
            check(m.posterSummary=="One true story.","clean series synopsis")
            m.move(.right);check(m.posterSummary==nil,"empty summary leaves poster untouched")
            m.move(.right);check(m.posterSummary==nil,"episode description never overlaid")
            m.screen=Browse(key:"5",heading:"Movies");m.screen.alphabetic=true
            m.screen.grid([show,film],restore:film.id)
            check(m.posterSummary==film.summary,"movie synopsis matches focus")
            m.toolbar=true;check(m.posterSummary==nil,"tab focus")
            m.toolbar=false;m.side=m.here;check(m.posterSummary==nil,"sidebar focus")
            m.side=nil;m.pending="Loading";check(m.posterSummary==nil,"loading")
            m.pending=nil;m.screen.jump(row:0,column:1)
            m.move(.right);check(m.usingLetters && m.posterSummary==nil,"no text during letter jumps")
            m.back();check(m.posterSummary != nil,"Back restores preview eligibility")
            m.quickMenu();check(m.panel != nil && m.posterSummary==nil,"hold menu covers preview")
            m.back()
            m.settings()
            check(m.posterSummary==nil,"settings suppress preview")
            m.panel!.items.first{$0.name.hasPrefix("Poster summaries")}!.act()
            m.panel=nil
            check(!m.posterSummaries && m.posterSummary==nil && !make("5",80,"previews").posterSummaries,"saved off switch")
            check(make("5",80,"restricted").posterSummaries,"profile isolation")
            m.settings();m.panel!.items.first{$0.name.hasPrefix("Poster summaries")}!.act()
            m.panel=nil
            check(m.posterSummary != nil && make("5",80,"previews").posterSummaries,"re-enable summaries")
            m.screen=Browse(key:"home",heading:"Home")
            m.screen.grid([episode,show,film],restore:episode.id)
            check(m.posterSummary==episode.summary,"Home Continue Watching episode preview")
            m.spoilers=true
            check(m.posterSummary=="Episode details are hidden until you watch it.","Home hides unwatched episode synopsis")
            m.spoilers=false
            m.side=m.here;check(m.posterSummary==nil,"Home sidebar suppresses preview")
            m.side=nil;m.move(.right);check(m.posterSummary=="One true story.","Home series synopsis")
            m.move(.right);check(m.posterSummary==film.summary,"Home movie synopsis")
            m.screen.grid([missing,film],restore:missing.id)
            let loadedHome=await m.resolvePosterSummary(missing){ t in var d=t;d.summary="  Fetched  plot ";return d}
            check(loadedHome=="Fetched plot","Home summary fallback")
            let staleHome=await m.resolvePosterSummary(missing){t in m.move(.right);var d=t;d.summary="Stale";return d}
            check(staleHome==nil,"Home summary stops after moving")
            for key in ["mine","search"] {
                m.screen=Browse(key:key,heading:key);m.screen.grid([film])
                check(m.posterSummary==nil,"no unrelated preview "+key)
            }
            m.screen=Browse(key:"streaming",heading:"Streaming")
            m.screen.query="Movie";m.screen.grid([film])
            check(m.posterSummary==film.summary && m.streamingCaption(film).hasPrefix("Library"),"library movie in streaming search")
            var cloudCalls=0
            let fetch:(Title)async->Title={ item in
                cloudCalls+=1;var response=item;response.summary="  Synopsis for   "+item.name;return response
            }
            let localText=await m.resolvePosterSummary(film,fetch:fetch)
            check(localText==film.summary && cloudCalls==0,"no lookup for a local synopsis")
            func listing(_ type:String,_ n:Int)->Title{
                let id=String(format:"%024x",n)
                return Title.fromListing(["ratingKey":id,"type":type,"guid":"plex://"+type+"/"+id,"title":"Preview "+String(n),
                                          "thumb":"https://image.tmdb.org/t/p/original/test.jpg","art":"https://image.tmdb.org/t/p/original/bg.jpg"])!
            }
            let a=listing("show",190),b=listing("movie",191)
            m.screen.grid([a,b],restore:a.id)
            check(m.streamingCaption(a)=="Discover" && a.libraryPoster==a.poster && a.libraryPoster != a.art,"Discover cover and origin")
            var tagged=a;tagged.year="2026";tagged.genres=["Drama","Comedy"]
            check(m.streamingCaption(tagged)=="Discover · 2026 · Drama","search retains source, year and genre")
            m.screen.query=""
            check(m.streamingCaption(tagged)=="Drama · 2026" && m.streamingCaption(b)=="Movie","genre with a type fallback")
            m.screen.query="Movie"
            print("PASS Streaming captions preserve genre, search source, year and fallback")
            let wrong=await m.resolvePosterSummary(a){_ in b}
            check(wrong==nil && m.posterSummary==nil,"wrong response rejected")
            let stale=await m.resolvePosterSummary(a){t in m.move(.right);var reply=t;reply.summary="Stale";return reply}
            check(stale==nil && m.posterSummary==nil,"late response cannot overwrite focus")
            let filmPreview=await m.resolvePosterSummary(b,fetch:fetch)
            check(filmPreview=="Synopsis for Preview 191" && cloudCalls==1,"missing movie summary fetched")
            m.move(.left)
            let seriesPreview=await m.resolvePosterSummary(a,fetch:fetch)
            check(seriesPreview=="Synopsis for Preview 190" && cloudCalls==2,"missing series summary fetched")
            m.move(.right)
            let cached=await m.resolvePosterSummary(b,fetch:fetch)
            check(cached==filmPreview && cloudCalls==2,"return to movie uses cache")
            m.settings();m.panel!.items.first{$0.name.hasPrefix("Poster summaries")}!.act();m.panel=nil
            let paused=await m.resolvePosterSummary(b,fetch:fetch)
            check(paused==nil && m.previewTarget==nil && cloudCalls==2,"disabled streaming previews")
            m.settings();m.panel!.items.first{$0.name.hasPrefix("Poster summaries")}!.act();m.panel=nil
            check(m.posterSummary==filmPreview,"settings resume previews")
            let child=make("streaming",10,"restricted")
            child.screen.grid([a])
            let blocked=await child.resolvePosterSummary(a,fetch:fetch)
            check(blocked==nil && cloudCalls==2,"restricted profile does not request streaming metadata")
            print("PASS Streaming summaries, movie and series metadata, cache, local sources, wrong ID, delayed replies, settings, profiles")
            print("PASS poster summaries, show and movie focus, gaps, spoilers, A–Z, controls, settings, persistence and isolation")
        }
        folders.openPage(films);try await settle(folders)
        check(folders.folderTabs.map(\.label)==["All","Main","Other","Recommended"] && folders.toolbar,"discover sections")
        check(folders.screen.catalog.count==8 && folders.screen.rails.map{$0.titles.count}==[6,2],"six portrait posters per row, including a partial row")
        folders.move(.right);folders.move(.right)
        check(folders.screen.key=="8" && folders.screen.catalog.count==1,"Other uses its Plex section")
        folders.move(.down);folders.move(.left)
        check(folders.side==films,"left expands on group")
        folders.move(.right);check(folders.side==nil && folders.screen.key=="8","right restores current folder")
        folders.openPage(shows);try await settle(folders)
        check(folders.folderCursor==0 && folders.screen.catalog.count==1,"independent tv tabs")
        folders.openPage(films);check(folders.folderCursor==2 && folders.screen.key=="8","restore movie tab")
        folders.move(.left);folders.move(.left);folders.move(.down);folders.move(.right);folders.move(.down)
        check(folders.screen.row==1 && folders.screen.column==1,"grid down")
        folders.back();folders.move(.right)
        check(folders.side==nil && folders.screen.row==1 && folders.screen.column==1,"sidebar restores exact card")
        for page in ["home","sports"] {
            let nav=make(page,24,"parent-"+page)
            nav.settings();let settingsTitle=nav.panel?.title
            nav.select();nav.back()
            check(nav.panel?.title==settingsTitle && settingsTitle?.hasPrefix("Settings")==true,"Settings survives setup Back on "+page)
            nav.select();nav.move(.down);nav.select()
            for _ in 0..<4 {nav.move(.down)}
            nav.select()
            check(nav.panel?.title=="Set up Luma","sports save remembers setup parent on "+page)
            nav.back();check(nav.panel?.title==settingsTitle,"Settings survives sports save")
            nav.select();nav.move(.down);nav.move(.down);nav.select()
            check(nav.settingUpRoom,"present room from Settings")
            nav.settingUpRoom=false;nav.setup();nav.back()
            check(nav.panel?.title==settingsTitle,"Settings survives room dismissal")
            for option in [1,2] {
                nav.select();nav.select()
                for _ in 0...Service.allCases.count {nav.move(.down)}
                nav.select();nav.select()
                check(nav.panel?.title=="Review setup","review from settings")
                for _ in 0..<option {nav.move(.down)}
                nav.select()
                if option==1 {
                    check(nav.panel?.title=="Sports & IPTV","save and set up sports")
                    nav.back()
                } else {
                    check(nav.settingUpRoom,"save and set up Shield")
                    nav.settingUpRoom=false;nav.setup()
                }
                check(nav.panel?.title=="Set up Luma","discard committed service editor history")
                nav.back();check(nav.panel?.title==settingsTitle,"Settings survives optional configuration")
            }
            nav.back();check(nav.panel==nil,"Settings closes cleanly")
            if page=="sports" {
                nav.setupSports(SportsSettings())
                for _ in 0..<4 {nav.move(.down)}
                nav.select();check(nav.panel==nil,"Manage sports returns directly to Sports")
            }
        }
        print("PASS setup parents, room dismissal, review shortcuts, Settings over Sports and Manage sports")
        let tuner=make("home",24,"tuner")
        tuner.setup();tuner.move(.down);tuner.select()
        tuner.move(.down);tuner.select();tuner.move(.down);tuner.move(.down)
        tuner.select();tuner.back()
        check(tuner.panel?.title=="Sports & IPTV" && tuner.panel?.cursor==3 && tuner.pending==nil,"cancel discovery preserves focus")
        tuner.select();try await settle(tuner)
        check(tuner.panel?.title=="Plex Live TV","DVR list")
        tuner.back()
        check(tuner.panel?.items[1].icon=="checkmark.square.fill" && tuner.panel?.cursor==3,"Back preserves draft subscriptions")
        tuner.select();try await settle(tuner)
        tuner.select();tuner.back()
        check(tuner.panel?.title=="Plex Live TV" && tuner.pending==nil,"cancel channel lookup returns to DVR")
        tuner.select();try await settle(tuner)
        check(tuner.panel?.title=="Plex IPTV" && tuner.panel?.items.first?.name=="Use this tuner","channel preview")
        tuner.back();check(tuner.panel?.title=="Plex Live TV","Back from preview")
        tuner.move(.down);tuner.select()
        check(tuner.panel?.title=="Sports & IPTV" && tuner.panel?.cursor==3,"explicit Back returns to draft")
        tuner.back()
        check(tuner.panel?.title=="Set up Luma" && SportsSettings.read(tuner.api.server)==SportsSettings(),"Back cannot reopen stale picker")
        tuner.select();tuner.move(.down);tuner.select();tuner.move(.down);tuner.move(.down)
        tuner.select();try await settle(tuner);tuner.select();try await settle(tuner);tuner.select()
        check(tuner.panel?.title=="Sports & IPTV" && tuner.panel?.cursor==5,"Use this tuner focuses Save")
        tuner.select()
        let savedSports=SportsSettings.read(tuner.api.server)
        check(savedSports.tuner?.origin=="http://10.0.0.4:9292" && savedSports.providers==[.kayo],"Save sports persists selected tuner and app")
        check(tuner.panel?.title=="Set up Luma","save returns to setup")
        tuner.move(.down);tuner.select()
        for _ in 0..<4 {tuner.move(.down)}
        check(tuner.panel?.items[4].name=="Disconnect Plex IPTV","disconnect control")
        tuner.select();tuner.select()
        check(SportsSettings.read(tuner.api.server).tuner==nil,"disconnect and save")
        print("PASS sports setup, cancellation, both Back actions, tuner opt-in and disconnect")
        folders.setup();folders.move(.down);folders.select()
        check(folders.panel?.title=="Sports & IPTV","sports directly available in onboarding")
        folders.move(.down);folders.select();folders.select();folders.back();folders.back()
        check(SportsSettings.read(folders.api.server).providers.isEmpty,"Back discards sports edits")
        folders.setup();folders.move(.down);folders.select();folders.move(.down);folders.select()
        folders.move(.down);folders.select();folders.move(.down);folders.move(.down);folders.select()
        check(folders.panel?.title=="Set up Luma" && SportsSettings.read(folders.api.server).providers==[.foxtel,.kayo],"choose Foxtel and Kayo from remote")
        folders.move(.down);folders.move(.down);folders.select()
        check(folders.settingUpRoom && folders.panel==nil,"open room setup")
        folders.settingUpRoom=false
        folders.setup();folders.select();folders.select();folders.back();folders.back()
        check(folders.panel==nil && folders.prefs.stringArray(forKey:folders.scope+"services.au")==nil,"setup back discards edits")
        do {
            let nav=make()
            nav.sections=folders.sections
            for (index,kind) in [(films,"movie"),(shows,"show")] {
                nav.prefs.removeObject(forKey:nav.scope+"folder."+kind)
                nav.openPage(index);try await settle(nav)
                let tabs=nav.folderTabs
                for (n,tab) in tabs.enumerated() {
                    if n>0 {nav.move(.right)}
                    check(nav.toolbar && nav.folderCursor==n && nav.screen.key==tab.key,"horizontal focus selects the folder")
                    if !nav.isRecommended {
                        nav.move(.down);check(!nav.toolbar,"enter titles")
                        for _ in 0..<nav.screen.row {nav.move(.up)}
                        check(!nav.toolbar && nav.screen.row==0,"first row of restored library")
                        nav.move(.up);check(nav.toolbar && nav.folderCursor==n,"first Up from titles returns to folder")
                    }
                    nav.move(.up);nav.move(.up);nav.move(.right)
                    check(nav.libraryControlsFocused && nav.selectedTab==n && nav.screen.key==tab.key,"Up reaches controls without moving the folder")
                    nav.select()
                    let picks=tab.key==Picks.key(kind)
                    check(nav.panel?.title==(picks ? "Recommendations":"Sort & filter"),"correct panel for this tab")
                    check(nav.panel?.items.contains{$0.name=="Unwatched"} == !picks,"filters only on library tabs")
                    check(nav.panel?.items.contains{$0.name=="Refresh recommendations"} == picks,"pick settings only on Recommended")
                    nav.back()
                    check(nav.panel==nil && nav.libraryControlsFocused,"menu Back returns to controls")
                    nav.move(.down)
                    check(nav.folderCursor==n && nav.toolbar && nav.screen.key==tab.key,"Down restores the tab")
                    nav.move(.up);nav.back()
                    check(nav.side==nil && nav.toolbar && nav.folderCursor==n,"Back restores the tab")
                    nav.move(.up);nav.move(.left)
                    check(nav.folderCursor==n && nav.screen.key==tab.key,"Left restores the tab")
                }
                nav.move(.left)
                let key=nav.screen.key
                for (option,sort,filter) in [("Newest year",1,0),("In progress",1,3),("All titles",1,0),("Title A to Z",0,0)] {
                    if !nav.toolbar {for _ in 0...nav.screen.row {nav.move(.up)}}
                    if !nav.libraryControlsFocused {nav.move(.up)}
                    nav.select()
                    guard let i=nav.panel?.items.firstIndex(where:{$0.name==option}) else{fatalError("sort/filter missing")}
                    nav.panel?.cursor=i;nav.select()
                    check(nav.panel==nil && nav.screen.key==key && nav.screen.sort==sort && nav.screen.filter==filter,"apply sort and filter in place")
                    if !nav.toolbar {for _ in 0...nav.screen.row {nav.move(.up)}}
                    if nav.libraryControlsFocused {nav.move(.down)}
                    nav.move(.left)
                    check(nav.screen.key != key && nav.screen.sort==0 && nav.screen.filter==0,"neighbour folder unchanged")
                    nav.move(.right)
                    check(nav.screen.key==key && nav.screen.sort==sort && nav.screen.filter==filter,"restore this folder's choices")
                }
            }
            let child=make("home",24,"restricted")
            child.sections=folders.sections
            child.openPage(child.entries.firstIndex{$0.label=="Movies"}!);try await settle(child)
            child.move(.up);child.select()
            check(!child.folderTabs.contains{$0.key==Picks.key("movie")} && child.panel?.title=="Sort & filter","child library controls without picks")
            print("PASS library controls in Movies and TV Shows, folders, picks, child profile, sort and filter persistence")
        }
        // A manual sort or filter starts a new browse. Exercise the remote,
        // including the case where the old top poster becomes the last one.
        for (index,kind) in [(films,"movie"),(shows,"show")] {
            let server=PlexServer(name:"Test",id:UUID().uuidString,token:"picks",client:"fixture",base:folders.api.server.base)
            let nav=Catalog(server,{fatalError()},{fatalError()})
            scopes.append(nav.scope)
            nav.sections=folders.sections
            nav.openPage(index);try await settle(nav)
            @MainActor func controls() {
                if !nav.toolbar {for _ in 0...nav.screen.row {nav.move(.up)}}
                if !nav.libraryControlsFocused {nav.move(.up)}
                nav.select()
                check(nav.panel?.title=="Sort & filter" && nav.panel?.cursor==0,"menu starts at top")
            }
            @MainActor func apply(_ label:String) {
                let key=nav.screen.key
                controls()
                guard let i=nav.panel?.items.firstIndex(where:{$0.name==label}) else{fatalError(label)}
                for _ in 0..<i {nav.move(.down)}
                nav.select()
                check(nav.panel==nil && nav.screen.key==key && nav.side==nil,"apply in the same folder")
                if nav.screen.rails.isEmpty {
                    check(nav.libraryControlsFocused && nav.prefs.string(forKey:nav.pageKey)==nil,"empty results keep controls and clear old focus")
                    return
                }
                check(!nav.toolbar && nav.screen.row==0 && nav.screen.column==0 && nav.screen.preferred==0,"first result after "+label+" in "+kind)
                check(nav.prefs.string(forKey:nav.pageKey)==nav.screen.selected?.id,"remember the new first poster")
                if nav.screen.rails.count>1 {
                    nav.move(.down)
                    check(nav.screen.row==1 && nav.screen.column==0,"Down goes to first column in row two")
                    nav.move(.up)
                }
            }
            for tab in 0...1 {
                if tab==1 {nav.move(.up);nav.move(.right)}
                check(nav.toolbar && nav.selectedTab==tab && nav.screen.rails.count==3,"All and Main have three rows")
                nav.move(.down)
                let first=nav.screen.selected?.id
                apply("Title Z to A")
                check(nav.screen.rails.last?.titles.last?.id==first,"previous top poster is now last")
                nav.move(.right);let selected=nav.screen.selected?.id
                controls();nav.back();nav.move(.down);nav.move(.down)
                check(!nav.toolbar && nav.screen.selected?.id==selected,"Back cancels without losing the poster")
                apply("Unwatched")
                nav.move(.right);apply("Newest year")
                apply("Watched")
                apply("In progress")
                check(nav.screen.rails.isEmpty,"no progress in this fixture")
                apply("All titles")
                apply("Title A to Z")
            }
            nav.pauseWarmup()
            print("PASS",kind,"Sort & filter starts at first poster, Down, empty results and cancel")
        }
        for restricted in [false,true] {
            let during=make("home",24,restricted ? "restricted":"regular")
            var shell=SceneDetail(title:item(10),seasons:[item(13)])
            shell.line=1
            during.season(shell)
            during.move(.up)
            for _ in 0..<6 {during.move(.right)}
            check(during.loadingEpisodes && during.actions(during.detail!)[during.detail!.action]=="More","focused on More while loading")
            try await settle(during)
            check(during.detail?.focusedEpisode != nil && during.actions(during.detail!)[during.detail!.action]=="More","stable action after season load")
            during.select()
            check(during.panel?.title=="More" && during.play==nil,"correct activation after season load")
        }
        print("PASS title focus and More survive asynchronous episode loading for both profiles")
        do {
            // One season step, Up and three Right presses while Plex is busy.
            // Keep the post-load action stable for a restricted viewer, too.
            var shell=SceneDetail(title:item(10),seasons:[item(11),item(12),item(13)])
            shell.line=1
            for mode in ["dropFirst","disconnect","deny","alwaysLost","regular"] {
                _=EpisodeServer.take()
                let m=make("home",24,mode)
                m.season(shell)
                try await Task.sleep(for:.milliseconds(32))
                m.move(.right);m.move(.up)
                for _ in 0..<3 {m.move(.right)}
                let action=TitleAction.choices(m.detail!,restricted:m.restricted)[m.detail!.action]
                let until=ProcessInfo.processInfo.systemUptime+3
                while m.loadingEpisodes && ProcessInfo.processInfo.systemUptime<until {try await Task.sleep(for:.milliseconds(10))}
                check(!m.loadingEpisodes,"load settled "+mode)
                let calls=EpisodeServer.take()
                let count=["deny","regular"].contains(mode) ? 1:2
                check(calls==Array(repeating:"12/children",count:count),"bounded reads "+mode)
                if mode=="deny" || mode=="alwaysLost" {
                    check(m.error != nil && m.detail?.focusedEpisode==nil,"no invalid success "+mode)
                    m.back();m.back()
                    check(m.detail==nil,"failure leaves Back usable "+mode)
                }else{
                    check(m.error==nil && m.detail?.focusedEpisode?.id=="22","recovered correct episode "+mode)
                    let d=m.detail!
                    check(TitleAction.choices(d,restricted:m.restricted)[d.action]==action,"preserved action "+mode)
                }
            }
            shell.season=1
            for replacement in [false,true] {
                _=EpisodeServer.take()
                let m=make("home",24,"dropFirst")
                m.season(shell)
                try await Task.sleep(for:.milliseconds(245))
                if replacement {m.move(.right);m.move(.down)}else{m.back()}
                try await Task.sleep(for:.milliseconds(1750))
                let calls=EpisodeServer.take()
                check(calls==(replacement ? ["12/children","13/children"]:["12/children"]),"abandoned season never retries")
                check(!m.loadingEpisodes && m.error==nil,"loading cleared on cancellation")
                if replacement {check(m.detail?.focusedEpisode?.parent=="13" && m.detail?.line==2,"newer season wins")}
                else{check(m.detail==nil,"cancelled response did not reopen title")}
            }
            let changed=make()
            changed.season(shell)
            changed.detail=SceneDetail(title:item(80))
            try await settle(changed)
            check(changed.detail?.title.id=="80" && !changed.loadingEpisodes && changed.error==nil,"different title did not inherit a spinner")
            _=EpisodeServer.take()
            print("PASS stalled and disconnected season recovery, access denial, retry cap, Back, replacement and focus")
        }
        let choice=make()
        let priorCopy=choice.prefs.string(forKey:choice.scope+"part.24")
        choice.select();try await settle(choice)
        choice.move(.up);choice.move(.up);choice.move(.right);choice.select();try await settle(choice)
        check(choice.panel?.title=="Playback Options" && choice.play==nil,"playback panel from resume")
        choice.select();choice.select();choice.back()
        check(choice.panel==nil && choice.play==nil && choice.prefs.string(forKey:choice.scope+"part.24")==priorCopy,"discard track choice")
        for _ in 0..<5 {choice.move(.right)}
        choice.select()
        check(choice.panel?.title=="More" && choice.panel?.items.first?.name=="Start Over" && choice.panel?.items.dropFirst().first?.name=="Watch status","show secondary actions")
        choice.select();try await settle(choice)
        check(choice.play?.start==0,"explicit restart")
        let film=make()
        var filmTitle=item(80)
        filmTitle.type="movie";filmTitle.offset=97
        film.detail=SceneDetail(title:filmTitle)
        film.move(.right);film.move(.down);film.move(.right);film.move(.up)
        check(film.detail?.action==1 && film.detail?.line==0,"movie focus survives quick settings")
        film.move(.down);film.move(.right);film.select()
        check(film.synopsis?.title==filmTitle.name,"About in quick settings")
        film.back()
        if film.detail?.line==3 {film.move(.up)}
        for _ in 0..<5 {film.move(.right)}
        film.select()
        check(film.panel?.items.first?.name=="Start Over","movie restart in More")
        film.move(.down)
        check(film.panel?.items[1].name.hasPrefix("Mark ")==true,"movie watch action in More")
        film.back()
        check(film.detail?.action==4 && film.panel==nil,"closing More restores focus")
        print("PASS compact primary actions, restart, watch status, About and focus restoration")
        let replaced=make()
        var foreign=item(80)
        let original:[Object]=[
            ["id":1,"index":1,"streamType":2,"codec":"aac","languageCode":"eng","default":1,"title":"Non-Original"],
            ["id":2,"index":2,"streamType":2,"codec":"aac","languageCode":"fra","title":"[Original] Audio Description"],
            ["id":3,"index":3,"streamType":2,"codec":"eac3","languageCode":"por","title":"Brazilian Portuguese [Original]"],
            ["id":4,"index":4,"streamType":3,"codec":"srt","languageCode":"eng","displayTitle":"English"]]
        foreign.editions=[Edition(["id":70,"Part":[["id":170,"key":"/library/parts/170/file","Stream":original]]])!]
        foreign.offset=0
        replaced.prefs.set("stale",forKey:replaced.scope+"part.80")
        var copy=SceneDetail(title:foreign)
        try replaced.restore(&copy)
        check(copy.automaticSubtitles && copy.subtitle?.id=="4" && copy.audio==nil,"replaced file loads policy and prefers tagged original")
        check(replaced.prefs.string(forKey:replaced.scope+"part.80")=="stale","replacement no write before Apply")
        check(copy.file?.streams[2].original==false,"menu title hint does not authorise handoff")
        let stale=make()
        stale.prefs.set("999",forKey:stale.scope+"part.24")
        stale.select();try await settle(stale)
        for apply in [false,true] {
            stale.startEpisode(stale.detail!,choose:true);try await settle(stale)
            check(stale.panel?.title=="Saved version missing. Choose a copy","version missing while choosing options")
            stale.select()
            check(stale.panel?.title=="Playback Options" && stale.prefs.string(forKey:stale.scope+"part.24")=="999","replacement remains a draft")
            if apply {
                for _ in 0..<3 {stale.move(.down)}
                stale.select()
            }else{stale.back()}
            check(stale.play==nil && stale.panel==nil && stale.prefs.string(forKey:stale.scope+"part.24")==((apply) ? "124":"999"),"apply or cancel replacement")
        }
        let missing=make()
        missing.prefs.set("999",forKey:missing.scope+"part.24")
        missing.select();try await settle(missing)
        check(missing.detail?.line==2 && missing.panel==nil,"missing copy does not block browsing")
        missing.select();try await settle(missing)
        check(missing.panel?.items.count==1 && missing.play==nil,"offer replacement copy")
        missing.select()
        check(missing.play?.state.file?.part=="124" && missing.detail?.line==2,"play confirmed copy and retain series")
        print("PASS",count,"episode navigation checks with intercepted Plex reads and a silent player stand-in")
        let oldCount=count
        let bad=make("home",24,"missingSection")
        bad.sections=folders.sections+[Section(["key":"9","title":"TV Shows Other","type":"show"])!]
        bad.openPage(films);try await settle(bad)
        check(bad.screen.catalog.count==8 && bad.screen.streamNotice=="Movies Other unavailable" && bad.error==nil,"healthy movies survive another folder error")
        bad.move(.right);check(bad.screen.catalog.count==8 && bad.screen.streamNotice.isEmpty,"unaffected folder")
        bad.move(.right);check(bad.screen.rails.isEmpty && !bad.screen.streamNotice.isEmpty,"unavailable folder reached")
        _=EpisodeServer.take()
        bad.select();try await settle(bad)
        check(EpisodeServer.take()==["/library/sections/8/all"] && bad.folderCursor==2,"retry only failing service")
        bad.openPage(shows);try await settle(bad)
        check(bad.screen.catalog.count==1 && bad.screen.streamNotice=="TV Shows Other unavailable","healthy shows survive another folder error")
        bad.search("Item");try await settle(bad)
        check(bad.isSearch && bad.screen.catalog.count>=6 && bad.screen.streamNotice=="2 libraries unavailable" && bad.error==nil,"partial library search")
        bad.options();check(bad.panel?.items.first?.name=="Retry search","search retry")
        bad.back();bad.pauseWarmup()
        bad.sections=bad.sections.filter{$0.id=="9"}
        bad.search("Item");try await settle(bad)
        check(bad.toolbar && !bad.screen.streamNotice.isEmpty && bad.screen.rails.isEmpty,"all sources unavailable")
        let slow=make("home",24,"holdSection")
        slow.sections=folders.sections
        slow.openPage(films)
        for _ in 0..<150 where slow.screen.rails.isEmpty {try await Task.sleep(for:.milliseconds(4))}
        check(slow.pending==nil && slow.sectionsLoading && slow.screen.catalog.count==8,"stalled folder leaves grid available")
        slow.move(.down);slow.move(.right)
        check(slow.screen.column==1 && !slow.toolbar,"navigation active while stalled")
        slow.back();check(slow.canExit,"Back remains usable while stalled")
        slow.pauseWarmup()
        let hide=make("home",24,"hideEpisode")
        hide.quickMenu()
        hide.panel?.cursor=hide.panel!.items.firstIndex{$0.name=="Remove from Continue Watching"}!
        hide.select()
        let hideIndex=hide.panel!.items.firstIndex{$0.name=="Hide on this Apple TV"}!
        hide.panel?.cursor=hideIndex;hide.select()
        check(hide.screen.selected?.id=="80" && hide.prefs.stringArray(forKey:hide.scope+"hidden")==["24"],"quick hide episode does not remove neighbour")
        print("PASS",count-oldCount,"partial Movies, TV Shows, Search, retry, navigation and quick hide checks")
        let stack=make("home",24,"stack")
        stack.sections=[Section(["key":"7","title":"TV Shows","type":"show"])!]
        let launchEpisode=SceneDetail(title:item(24));stack.detail=launchEpisode
        stack.browseEpisodes(launchEpisode);try await settle(stack)
        check(stack.detail?.title.id=="10","open All Episodes")
        let stackParent=stack.detail!
        stack.current(stackParent,stack.actions(stackParent).count-1)
        stack.panel?.cursor=stack.panel!.items.firstIndex{$0.name=="More like this"}!
        stack.select();try await settle(stack)
        check(stack.panel?.items.count==1,"title recommendation from episode parent")
        stack.select();try await settle(stack)
        check(stack.detail?.title.id=="999","open related show from episode parent")
        stack.back();check(stack.detail?.title.id=="10","Back to episode parent")
        stack.back();check(stack.detail?.title.id=="24","Back to standalone episode")
        stack.back();check(stack.detail==nil,"Back to underlying grid")
        print("PASS standalone episode → All Episodes → More like this → series and Back through all three pages")
        try await TraktCheck.run()
        try await AskCheck.run(make("home",24,"picks"),comedy:make("home",24,"askComedy"),child:make("home",24,"restricted"))
        try await PicksCheck.run(make("home",24,"picks"),child:make("home",24,"restricted"))
        try await StreamingNavigation.run(make("home",24,"stream"),restricted:make("home",24,"restricted"))
        do {
            let m=make("home",24,"sidebar")
            let movie=Section(["key":"5","title":"Movies","type":"movie"])!
            let show=Section(["key":"6","title":"TV Shows","type":"show"])!
            m.sections=[movie,show]
            let baseline=m.entries.map(\.id)
            check(baseline==["home","search","mine","collections","streaming","sports","library.movie","library.show","settings"],"all sidebar destinations")
            m.editSidebar()
            check(m.sidebarEditor==nil,"cannot edit from a poster")
            m.back()
            check(m.canExit && m.canEditSidebar,"hold shortcut available at root")
            m.move(.down);m.editSidebar()
            check(!m.canExit && !m.canEditSidebar && m.sidebarEditor?.selected?.id=="search","editor captures Back and disables second hold")
            m.leftApp();m.resumedApp()
            for _ in 0..<80 where m.screen.rails.first?.titles.first?.id != "22" {try await Task.sleep(nanoseconds:5_000_000)}
            check(m.sidebarEditor?.cursor==1 && m.screen.rails.first?.titles.first?.id=="22","returning with editor open keeps focus and refreshes Continue Watching")
            m.pauseWarmup()
            m.select();m.move(.down);m.move(.down)
            check(m.sidebarEditor?.cursor==3 && m.sidebarEditor?.moving==true,"remote picks up Search")
            m.select(quick:true);m.back()
            check(m.sidebarEditor?.rows.map(\.id)==Array(baseline.dropLast()) && m.sidebarEditor?.cursor==1 && m.sidebarEditor?.hidden.isEmpty==true,"Back cancels multi-row move")
            m.move(.up);m.select(quick:true)
            check(m.sidebarEditor?.hidden.isEmpty==true,"Home protected")
            m.move(.down);m.select(quick:true)
            check(m.sidebarEditor?.selectionHidden==true,"Play Pause hides Search")
            m.move(.up);m.select();m.move(.down);m.move(.down);m.select()
            check(m.sidebarEditor?.rows[2].id=="home" && m.sidebarEditor?.moving==false,"placed Home")
            m.move(.right);m.move(.left)
            check(m.sidebarEditor?.cursor==2 && m.play==nil && !m.keyboard,"horizontal gestures stay in editor")
            m.back()
            check(m.sidebarEditor==nil && m.canExit && m.side==1 && m.here==1 && m.entries.first?.id=="mine" && m.entries.last?.id=="settings" && !m.entries.contains(where:{$0.id=="search"}),"deferred save reanchors sidebar")
            m.move(.right);check(m.side==nil && m.isHome,"Right returns to correct page")
            let next=make("home",24,"sidebar")
            next.sections=m.sections
            check(next.entries.map(\.id)==m.entries.map(\.id),"reload current profile")
            let other=make("home",24,"restricted")
            other.sections=[movie];other.back();other.editSidebar()
            check(other.sidebarEditor?.rows.map(\.id)==["home","search","mine","collections","library.movie"],"child profile omits unavailable rows")
            other.select(quick:true);other.move(.down);other.select(quick:true);other.back()
            check(!other.entries.contains(where:{$0.id=="search"}),"child can edit own sidebar")
            next.back();next.move(.down)
            for _ in 0..<12 {next.move(.down)}
            next.select()
            guard let i=next.panel?.items.firstIndex(where:{$0.name=="Edit sidebar"}) else{fatalError("Settings editor missing")}
            for _ in 0..<i {next.move(.down)}
            next.select()
            check(next.sidebarEditor?.selectionHidden==true && next.panel==nil,"settings reopens editor on hidden first row")
            next.select(quick:true);next.back()
            check(next.entries[0].id=="search" && next.side==next.entries.count-1 && next.canExit,"restored and focus back on Settings")
            check(!other.entries.contains(where:{$0.id=="search"}),"separate profiles stay independent")
            next.editSidebar()
            next.select()
            for _ in 0..<12 {next.move(.down)}
            check(next.sidebarEditor?.cursor==7 && next.sidebarEditor?.moving==true,"held Down stops above Reset")
            next.select();next.move(.down);next.select()
            check(next.sidebarEditor?.confirming==true,"confirm reset")
            next.back()
            check(next.sidebarEditor?.confirming==false && next.sidebarEditor?.rows.last?.id=="search","cancel reset")
            next.select();next.select();next.back()
            check(next.entries.map(\.id)==baseline,"restore defaults")
            let hidden=make("home",24,"sidebar")
            hidden.sections=m.sections;hidden.openPage(hidden.entries.firstIndex{$0.id=="sports"}!)
            hidden.back();hidden.editSidebar();hidden.select(quick:true);hidden.back()
            try await settle(hidden);hidden.pauseWarmup()
            check(hidden.isHome && !hidden.entries.contains(where:{$0.id=="sports"}) && hidden.error==nil,"hiding active page goes Home")
            let messy=SidebarLayout(order:["bogus","search","search","home","sports"],hidden:["settings","home"])
            let safe=messy.arranged([("home","Home",""),("search","Search",""),("mine","My List","")])
            check(safe.map(\.id)==["search","home","mine"],"new page appended, unavailable and duplicate IDs filtered")
            var returning=SidebarEditor(SidebarLayout(order:["mine","library.show","home"],hidden:["library.show"]),available:[("home","Home",""),("mine","My List","")],focus:"home")
            returning.press(quick:false);returning.move(.up);returning.press(quick:false)
            check(returning.result.order==["home","library.show","mine"] && returning.result.hidden.contains("library.show"),"temporarily missing section retains preference")
            _=EpisodeServer.take()
            print("PASS remote sidebar, placement, visibility, scope, recovery and navigation")
        }

    }
}
