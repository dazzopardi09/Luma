import Foundation

// Every request is intercepted. No network, account or real watch history is used.
private final class HistoryFixture:URLProtocol {
    static var row=Object()
    static var writes=[String]()
    static var accept=true,fail=false
    override class func canInit(with request:URLRequest)->Bool {true}
    override class func canonicalRequest(for request:URLRequest)->URLRequest {request}
    override func startLoading(){
        let u=request.url!
        precondition(u.host=="10.0.0.9" && request.value(forHTTPHeaderField:"X-Plex-Token")=="fixture")
        let key=Self.row.s("ratingKey")
        let query=URLComponents(url:u,resolvingAgainstBaseURL:false)!.queryItems!
        precondition(!query.contains{$0.name.lowercased().contains("token")})
        var data=Data(),status=200
        switch request.httpMethod {
        case "GET":
            precondition(u.path=="/library/metadata/"+key)
            data=try! JSONSerialization.data(withJSONObject:["MediaContainer":["Metadata":[Self.row]]])
        case "PUT":
            let watched=u.path=="/:/scrobble"
            precondition(watched || u.path=="/:/unscrobble")
            precondition(query.count==2 && query.contains(URLQueryItem(name:"key",value:key)) &&
                query.contains(URLQueryItem(name:"identifier",value:"com.plexapp.plugins.library")))
            Self.writes.append(u.path)
            if Self.fail {status=403}
            else if Self.accept {
                Self.row["viewCount"]=watched ? 1:0
                Self.row["viewedLeafCount"]=watched ? Self.row.i("leafCount"):0
                Self.row["viewOffset"]=0
            }
        default:preconditionFailure()
        }
        client!.urlProtocol(self,didReceive:HTTPURLResponse(url:u,statusCode:status,httpVersion:nil,headerFields:nil)!,cacheStoragePolicy:.notAllowed)
        client!.urlProtocol(self,didLoad:data)
        client!.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading(){}
}
@main enum Check {
    static func main() async throws {
        var passed=0
        func check(_ ok:Bool,_ label:String){precondition(ok,label);passed+=1}
        let config=URLSessionConfiguration.ephemeral
        config.protocolClasses=[HistoryFixture.self]
        let server=PlexServer(name:"test",id:"local",token:"fixture",client:"mock",base:URL(string:"http://10.0.0.9:32400")!)
        let api=PlexAPI(server,mock:URLSession(configuration:config))
        func row(_ kind:String,_ id:String,_ name:String="Example") -> Object {
            ["type":kind,"title":name,"ratingKey":id,"guid":"plex://"+kind+"/"+String(repeating:"a",count:23)+id,"leafCount":["show","season"].contains(kind) ? 12:0,"viewedLeafCount":0,"viewCount":0,"duration":960000,"parentRatingKey":"3","grandparentRatingKey":"4"]
        }
        for (n,kind) in ["movie","episode","season","show"].enumerated(){
            HistoryFixture.row=row(kind,String(n+1))
            let t=Title(HistoryFixture.row)!
            HistoryFixture.writes=[]
            let seen=try await api.setWatched(WatchUpdate(target:t,watched:true))
            check(seen.watched && HistoryFixture.writes==["/:/scrobble"],kind+" yes")
            _=try await api.setWatched(WatchUpdate(target:t,watched:true))
            check(HistoryFixture.writes.count==1,"no duplicate")
            let reset=try await api.setWatched(WatchUpdate(target:seen,watched:false))
            check(!reset.watched && HistoryFixture.writes==["/:/scrobble","/:/unscrobble"],kind+" no")
        }
        HistoryFixture.writes=[]
        let item=Title(row("movie","1"))!
        let change=WatchUpdate(target:item,watched:true)
        HistoryFixture.row=row("movie","1")
        HistoryFixture.row["guid"]="wrong"
        do {_=try await api.setWatched(change);preconditionFailure()}catch WatchUpdateError.stale{}
        check(HistoryFixture.writes.isEmpty,"wrong guid")
        HistoryFixture.row=row("movie","1");HistoryFixture.row["viewOffset"]=5000
        do {_=try await api.setWatched(change);preconditionFailure()}catch WatchUpdateError.stale{}
        check(HistoryFixture.writes.isEmpty,"stale position")
        let online=Title.fromListing(row("movie",String(repeating:"a",count:24)).merging(["guid":"plex://movie/"+String(repeating:"a",count:24)]){_,new in new})!
        do {_=try await api.setWatched(WatchUpdate(target:online,watched:true));preconditionFailure()}catch PlexProblem.invalid{}
        check(HistoryFixture.writes.isEmpty,"no cloud writes")
        HistoryFixture.row=row("movie","1");HistoryFixture.accept=false
        do {_=try await api.setWatched(change);preconditionFailure()}catch WatchUpdateError.unconfirmed{}
        check(HistoryFixture.writes.count==1,"no repeated writes")
        HistoryFixture.fail=true
        do {_=try await api.setWatched(change);preconditionFailure()}catch WatchUpdateError.unconfirmed{}
        check(HistoryFixture.writes.count==2,"server error")
        var partial=row("show","4")
        partial["viewCount"]=5;partial["viewedLeafCount"]=5
        let show=Title(partial)!
        check(!show.watched && show.info.completed==5,"partial show")
        let episode=Title(row("episode","2"))!,season=Title(row("season","3"))!
        let group=WatchUpdate(target:show,watched:true)
        var other=row("episode","9");other["grandparentRatingKey"]="600";other["parentRatingKey"]="500"
        check(group.includes(episode) && !group.includes(Title(other)!),"isolated show")
        let scope=WatchUpdate(target:season,watched:true)
        check(scope.includes(episode) && !scope.includes(Title(other)!),"isolated season")
        var home=Browse(key:"home",heading:"Home")
        home.set([Rail("Continue Watching",[item]),Rail("Movies",[item])])
        home.applyWatch(change,verified:[:],continuing:[])
        check(home.rails.count==1 && home.selected!.watched,"continue refresh")
        var grid=Browse(key:"1",heading:"Movies")
        let titles=[item,Title(row("movie","6","A Bird"))!,Title(row("movie","7","The Zebra"))!,Title(row("movie","8","Étoile"))!]
        grid.filter=1;grid.grid(titles);grid.applyWatch(change,verified:[:],continuing:nil)
        check(grid.catalog.count==4 && grid.rails[0].titles.count==3 && grid.selected?.id=="6","filtered neighbour")
        let labels=grid.jumps.map(\.label)
        check(labels==["B","E","Z"],"jump accent and articles")
        let jump=grid.jumps.last!
        grid.jump(row:jump.row,column:jump.column)
        check(grid.selected?.id=="7","jump target")
        grid.filter=3;grid.grid([item,show])
        check(grid.selected?.id==show.id,"in progress")
        var d=SceneDetail(title:item)
        let foreign=Title(["ratingKey":934,"type":"movie","originalTitle":"  El viaje  ","title":"The Journey"])!
        let same=Title(["ratingKey":935,"type":"movie","originalTitle":"THE JOURNEY","title":"The Journey"])!
        check(foreign.originalTitle=="El viaje" && same.originalTitle.isEmpty,"original title without duplicate")
        check(Discovery.rank([item,foreign],term:"el viaje").first?.id==foreign.id,"original title rank")
        check(Discovery.rank([item,foreign],term:"THE JOURNÉY").first?.id==foreign.id,"case and accent insensitive rank")
        let about=Synopsis(foreign,source:"4K")
        check(about.original=="El viaje" && about.source=="4K","About uses original and file details")
        let prompt=SheetMenu(title:"Watch status",items:[Choice("Cancel","xmark"){},Choice("Mark watched"){}],note:"May clear progress")
        check(FocusLabels.menu(prompt)=="Watch status, Cancel, 1 of 2, May clear progress","confirmation context")
        var selected=SheetMenu(title:"Subtitles",items:[Choice("Off","checkmark"){}])
        check(FocusLabels.menu(selected)=="Subtitles, Off, Selected","selected track")
        check(FocusLabels.menu(SheetMenu(title:"Libraries",items:[Choice("Done","checkmark"){}]))=="Libraries, Done","action is not a selected preference")
        selected.cursor=100
        check(FocusLabels.menu(selected)=="Subtitles","stale menu index")
        check(FocusLabels.about(about).contains("El viaje") && FocusLabels.about(about).hasSuffix("4K"),"About voice label")
        var hidden=episode
        hidden.name="Episode 2";hidden.series="Shows";hidden.badge="S1 E2"
        check(FocusLabels.card(hidden)=="Shows, S1 E2, Episode 2","episode name respects visible fields")
        check(FocusLabels.setting(d,2).name=="About","setting label")
        check(FocusLabels.control(["Play","More"],selected:1)=="More, 2 of 2","control position")
        check(FocusLabels.control(["Play"],selected:1)=="Playback controls","stale control")
        let opts=TitleAction.choices(d)
        check(opts == [.play,.playback,.trailers,.list,.more],"movie actions")
        check(TitleAction.secondary(d).suffix(2) == [.watched,.sources],"movie secondary actions")
        check(!TitleAction.secondary(d,restricted:true).contains(.sources) && !TitleAction.choices(d,restricted:true).contains(.trailers),"restricted choices")
        var resumed=d
        resumed.title.offset=23
        check(TitleAction.secondary(resumed)==[.restart,.watched,.sources] && TitleAction.choices(resumed)==opts,"stable resume actions")
        d.move(.right,count:opts.count);d.move(.down,count:opts.count)
        check(d.line==3 && d.action==1,"movie options")
        d.move(.right,count:opts.count);d.move(.up,count:opts.count)
        check(d.line==0 && d.action==1 && d.setting==1,"restore movie focus")
        var s=SceneDetail(title:show,seasons:[season],episodes:[episode])
        let actions=TitleAction.choices(s)
        check(actions == [.play,.playback,.trailers,.list,.more] && TitleAction.secondary(s).contains(.watched),"series actions")
        s.move(.down,count:actions.count);s.move(.down,count:actions.count)
        check(s.line==2 && s.focusedEpisode?.id==episode.id,"episode focus")
        s.move(.down,count:actions.count)
        check(s.line==3 && s.highlightingEpisode && s.episodeTools(inList:false).first?.0=="Mark watched","episode toolbar")
        for _ in 0..<6 {s.move(.right,count:actions.count)}
        check(s.episodeAction==3 && s.focusedEpisode?.id==episode.id,"episode shortcuts bounded")
        s.move(.up,count:actions.count)
        check(s.line==2 && s.focusedEpisode?.id==episode.id,"episode shortcuts return")
        var watched=episode;watched.watched=true
        s.updateEpisode(watched);s.updateEpisode(watched)
        check(s.title.info.completed==show.info.completed+1 && s.seasons[0].info.completed==season.info.completed+1,"no duplicate counts")
        check(s.episodeTools(inList:true)[0].0=="Mark unwatched" && s.episodeTools(inList:true)[1].0=="In My List","shortcut labels")
        check(WatchMarker(item) == .empty,"unwatched movie")
        var copy=item;copy.offset=22
        check(WatchMarker(copy) == .empty,"progress alone is not watched")
        copy.watched=true
        check(WatchMarker(copy) == .complete,"rewatch has tick and progress")
        check(WatchMarker(watched) == .complete && WatchMarker(episode) == .empty,"episode statuses")
        check(WatchMarker(show) == .partial(5,12),"partial show even with viewCount")
        check(WatchMarker(show).announced("Test")=="Test, 5 of 12 episodes watched","voiceover count")
        check(WatchMarker(copy).announced("Test")=="Test, watched","voiceover complete")
        check(WatchMarker(episode).announced("Test")=="Test","no clutter")
        var finished=show;finished.info.completed=12;finished.watched=true
        check(WatchMarker(finished) == .complete,"complete show")
        var seasonCopy=season;seasonCopy.watched=true
        check(WatchMarker(seasonCopy) == .empty,"zero completed episodes")
        seasonCopy.info.completed=12
        check(WatchMarker(seasonCopy) == .complete,"complete season")
        seasonCopy.info.total=0;seasonCopy.info.completed=0
        check(WatchMarker(seasonCopy) == .empty,"unknown season totals")
        check(WatchMarker.matches([item,copy],requested:[item.guid]) == [item.guid:.complete],"exact copy")
        check(WatchMarker.matches([show,finished,show],requested:[show.guid]) == [show.guid:.complete],"duplicate series")
        check(WatchMarker.matches([copy,online],requested:[online.guid]).isEmpty,"same name is not an ID")
        check(WatchMarker.matches([show,show],requested:[show.guid]) == [show.guid:.partial(5,12)],"avoid double counting")
        var menu=SheetMenu(title:"index",items:(0..<10).map{n in Choice(String(n)){}},indexTitles:(0..<10).map(String.init))
        menu.move(.left);menu.move(.up)
        check(menu.cursor==0,"index top corner")
        for _ in 0..<8 {menu.move(.right)}
        check(menu.cursor==6,"index no right wrap")
        menu.move(.down);menu.move(.right);menu.move(.down)
        check(menu.cursor==9,"index short row")
        menu.move(.left);menu.move(.up)
        check(menu.cursor==1,"index up")
        check(TitleAction.choices(SceneDetail(title:episode))[1] == .allEpisodes,"preserve episode browse")
        var long=row("movie","1");long["summary"]=String(repeating:"The quick brown fox jumps. ",count:80)
        var notes=Synopsis(Title(long)!)
        for _ in 0..<100 {notes.move(.right)}
        check(notes.index==notes.pages.count-1 && notes.pages.count>1 && notes.pages.allSatisfy{$0.count<=390},"long synopsis")
        print("PASS",passed,"watch, routing and library tests with an intercepted Plex API")
    }
}
