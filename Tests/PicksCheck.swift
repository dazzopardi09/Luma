import Foundation

extension EpisodeServer {
    static func pick(_ n:Int,shows:Bool=false)->Object {
        var row=Self.row(shows ? 10:80)
        let names=["The Orchard","The Last Crossing","Crossroads","Eastern Skies","Another Day","After the Rain","The Summit","Outpost","Into the Blue","The Clearing","The Hunt","A Very Long Journey Across the Continent","In the Light","The Night Shift","Oceans"]
        row["title"]=names[n%15];row["year"]=2009+n%15
        row["ratingKey"]=n;row["guid"]="plex://"+(shows ? "show":"movie")+"/\(n)"
        row["librarySectionID"]=shows ? "7":"5"
        row["art"]=String(n);row["Genre"]=[["tag":n%2==0 ? "Mystery":"Thriller"],["tag":"Drama"]]
        if shows {row["leafCount"]=12;row["viewedLeafCount"]=n==10 ? 12:0}
        if n==80 || n==10 {row["viewCount"]=1}
        return row
    }
}
enum PicksCheck {
    @MainActor static func run(_ m:Catalog,child:Catalog) async throws {
        var count=0
        func check(_ result:Bool,_ name:String){precondition(result,name);count+=1}
        func film(_ n:Int)->Title {Title(EpisodeServer.pick(n))!}
        func show(_ n:Int)->Title {Title(EpisodeServer.pick(n,shows:true))!}
        let now=Double(2_000_000_000)
        var coverFixture=EpisodeServer.row(24)
        let scene="/library/metadata/24/thumb/2",poster="/library/metadata/10/thumb/6",background="/library/metadata/10/art/2"
        coverFixture["thumb"]=scene
        coverFixture["grandparentThumb"]=poster
        coverFixture["grandparentArt"]=background
        coverFixture["art"]="/library/metadata/24/art/5"
        let resumeTitle=Title(coverFixture)!
        check(resumeTitle.resumePoster==poster && resumeTitle.resumeBackdrop==background,"Continue prefers show artwork")
        check(resumeTitle.still==scene,"episode card keeps the original still")
        let protected=LibraryShelves.clean(resumeTitle,true)
        check(protected.still.isEmpty && protected.resumePoster==poster,"protected episode keeps show cover only")
        coverFixture["grandparentThumb"]=""
        let missingPoster=Title(coverFixture)!
        check(missingPoster.resumePoster.isEmpty && missingPoster.resumeBackdrop==background,"no episode thumbnail when cover missing")
        coverFixture["grandparentArt"]=""
        let raw=Title(coverFixture)!
        check(raw.resumePoster.isEmpty && raw.resumeBackdrop.isEmpty,"no episode art when series artwork missing")
        coverFixture["art"]=background
        check(Title(coverFixture)!.resumeBackdrop==background,"recognise show art supplied in art")
        coverFixture["grandparentThumb"]=scene;coverFixture["grandparentArt"]=scene;coverFixture["art"]=scene
        let reused=Title(coverFixture)!
        check(reused.resumePoster.isEmpty && reused.resumeBackdrop.isEmpty,"avoid reused snapshots")
        var filmRow=EpisodeServer.row(80)
        filmRow["thumb"]="/library/metadata/80/thumb/1";filmRow["art"]="/library/metadata/80/art/1"
        var filmThumb=Title(filmRow)!
        check(filmThumb.resumePoster==filmThumb.poster && filmThumb.resumeBackdrop==filmThumb.art && !filmThumb.resumePoster.isEmpty,"movie poster before backdrop")
        filmThumb.offset=730
        check(filmThumb.resumePoster==filmRow.s("thumb"),"movie cover independent of resume time")
        print("PASS 9 Continue Watching artwork checks")
        var movie=film(80)
        var dated=film(83)
        dated.name="An Example (2024)";dated.year="2024"
        let qr=PickResult(titles:[dated,film(81)],summary:["Drama"])
        check(PickResult.numberedLabel(dated,index:0)=="1    An Example  ·  2024","Recommended QR label has one year")
        check(qr.advisorPrompt?.split(separator:"\n").dropFirst().first=="1 An Example 2024","Recommended QR payload has one year")
        dated.year=""
        check(PickResult.numberedLabel(dated,index:1)=="2    An Example (2024)","keep title when date metadata is missing")
        let empty=PickPreferences()
        var copy=movie;copy.id="998";copy.watched=false
        var pause=film(84);pause.offset=80;pause.lastWatched=Int(now)-86_400
        var cartoon=film(85);cartoon.genres=["Animation"]
        var active=film(82)
        let data=[movie,copy,pause,cartoon,active,film(83),film(83)]
        let p=Picks.rank(data,"movie",progress:[active],prefs:empty)
        check(p.titles.map(\.id)==["83"],"watched, duplicates, paused, in progress and family hidden")
        check(Picks.rank([film(89)],"movie",progress:[],prefs:empty).titles.isEmpty,"cold start never invents picks")
        check(Picks.evidence(pause,counts:[:],now:now)==0,"recent pauses neutral")
        check(Picks.evidence(pause,counts:[:],now:now+86400*60)<0,"old unfinished movie weak negative")
        pause.offset=5
        check(Picks.evidence(pause,counts:[:],now:now+86400*90)==0,"accidental play ignored")
        movie.ratedAt=50;movie.personalRating=2
        check(Picks.evidence(movie,counts:[50:5],now:now)==1,"bulk rating ignored")
        check(Picks.evidence(movie,counts:[50:4],now:now)<0,"individual low score counts")
        movie.ratedAt=0;movie.plays=3
        check(Picks.evidence(movie,counts:[:],now:now)>1,"repeat film counts, undated rating ignored")
        var series=show(10);series.plays=12
        check(Picks.evidence(series,counts:[:],now:now)==1,"episodes never count as repeated shows")
        var unfinished=show(12);unfinished.info.completed=2
        var episode=Title(EpisodeServer.row(22))!;episode.seriesID="11"
        let tv=Picks.rank([series,show(11),unfinished,show(14)],"show",progress:[episode],prefs:empty)
        check(tv.titles.map(\.id)==["14"],"current episode suppresses entire series")
        check(Picks.evidence(unfinished,counts:[:],now:now)<1,"partly watched season weaker signal")
        var ignored=empty;ignored.ignored.insert("5")
        check(Picks.rank(data,"movie",progress:[],prefs:ignored).titles.isEmpty,"library opt out")
        active.genres=["Sports"]
        check(Picks.rank([film(80),film(83),active],"movie",progress:[],prefs:empty,seed:film(80)).titles.map(\.id)==["83"],"contextual results match seed")
        var pref=PickPreferences(useImport:true)
        let target=m.api.server.id
        let ref=(target+"|plex:80|"+movie.year+"|"+movie.name).digest
        let profile=PickProfile(owner:target.digest,weights:[:],ratings:[ref:10],excluded:["6"],serverID:target)
        let encoded=try JSONEncoder().encode(profile)
        check(PickProfile.load(child.api.server,bytes:encoded)==nil,"restricted viewer cannot import")
        let other=PlexServer(name:"Test",id:"different",token:"x",client:"x",base:m.api.server.base)
        check(PickProfile.load(other,bytes:encoded)==nil,"other server cannot import")
        check(PickProfile.load(m.api.server,bytes:encoded)?.verified(movie)==2.25,"verified personal rating")
        movie.year="1998"
        check(profile.verified(movie)==nil,"rematched title cannot inherit rating")
        var elsewhere=film(84);elsewhere.providerIDs=["tmdb:1234"]
        let entry=ViewingHistory.Event(keys:["movie|tmdb:1234"],kind:"movie",genres:["Drama"],finished:true,strength:1)
        check(Picks.rank([elsewhere,film(83)],"movie",progress:[],prefs:empty,history:ViewingHistory(entries:[entry])).titles.map(\.id)==["83"],"streaming history teaches, blocks same title")
        var manual=empty;manual.streaming[elsewhere.guid]=entry
        check(Picks.rank([elsewhere,film(83)],"movie",progress:[],prefs:manual).titles.map(\.id)==["83"],"explicit streaming status matters")
        pref.hidden.insert(Picks.id(film(83)))
        check(Picks.rank(data,"movie",progress:[],prefs:pref,profile:profile).titles.allSatisfy{$0.id != "83"},"hidden stays hidden")
        m.sections=[Section(["key":"5","title":"Movies","type":"movie"])!,Section(["key":"7","title":"TV Shows","type":"show"])!,Section(["key":"8","title":"Movies Kids","type":"movie"])!]
        child.sections=m.sections
        func open(_ label:String,_ model:Catalog) {model.openPage(model.entries.firstIndex{$0.label==label}!)}
        func wait(_ model:Catalog) async throws {
            for _ in 0..<300 {
                if model.pending==nil && !model.sectionsLoading && !model.screen.streamNotice.contains("…") {return}
                try await Task.sleep(nanoseconds:5_000_000)
            }
            fatalError("picks timeout")
        }
        open("Movies",child);try await wait(child)
        check(child.folderTabs.allSatisfy{$0.label != "Recommended"},"restricted viewers never see adult picks")
        open("Movies",m);try await wait(m)
        check(m.folderTabs.map(\.label)==["All","Main","Kids","Recommended"],"movies end tab")
        for _ in 1..<m.folderTabs.count {m.move(.right)}
        try await wait(m)
        check(m.isRecommended && m.screen.catalog.count==14 && m.toolbar,"ranked grid")
        m.move(.down);m.move(.right)
        let picked=m.screen.selected!
        m.select();try await wait(m)
        check(m.detail?.title.id==picked.id,"open movie")
        m.current(m.detail!,m.actions(m.detail!).count-1)
        m.panel?.cursor=m.panel!.items.firstIndex{$0.name=="More like this"}!
        m.select();try await wait(m)
        check(m.panel?.title=="More like "+picked.name,"movie contextual picks")
        check(m.panel?.isPosters==true && m.panel!.titles.count==m.panel!.items.count,"related picks show posters")
        check(zip(m.panel!.titles,m.panel!.items).allSatisfy{$1.name.hasPrefix($0.name+"  ·")},"poster and choice stay paired")
        m.move(.down);m.move(.left);check(m.panel?.cursor==0,"poster row edges")
        for _ in 0..<20 {m.move(.right)}
        check(m.panel?.cursor==m.panel!.items.count-1 && m.panel!.cursor>0,"right reaches the last match")
        let wanted=m.panel!.titles[1]
        while m.panel!.cursor>1 {m.move(.left)}
        m.select();try await wait(m)
        check(m.detail?.title.id==wanted.id,"focused poster opens its own title")
        m.back();check(m.detail?.title.id==picked.id,"back to the seed title")
        m.current(m.detail!,m.actions(m.detail!).count-1)
        m.panel?.cursor=m.panel!.items.firstIndex{$0.name=="More like this"}!
        m.select();try await wait(m)
        m.select();try await wait(m)
        check(m.detail?.title.id != picked.id,"open related title")
        m.back();check(m.detail?.title.id==picked.id,"return to original movie")
        m.back();check(m.screen.selected?.id==picked.id && m.detail==nil,"exact tab and position restored")
        m.quickMenu();m.panel?.cursor=1;m.select()
        for _ in 0..<100 {if m.screen.catalog.count<14 {break};try await Task.sleep(nanoseconds:5_000_000)}
        check(!m.screen.catalog.contains{$0.id==picked.id},"dismissal refreshed without watch writes")
        check(m.screen.catalog.count==13,"one dismissal cannot erase other matches")
        let vault=PlanVault(scope:m.scope.digest)
        let priorAI=try vault.read()
        let key=try ClaudeConnection("sk-ant-api"+"03-"+String(repeating:"y",count:36))
        let account=PlanAccount(client:"provider",subject:"test",label:"Test",access:"mock",refresh:"mock",scopes:["chatgpt.tokens.use.direct","resource.invoke"])
        try vault.write(PlanProfiles(home:.local,claude:key,accounts:[account],active:account.client))
        m.options()
        check(!m.panel!.items.contains{$0.name=="Ask Claude" || $0.name=="Ask ChatGPT"},"local Recommended hides direct actions")
        func choose(_ name:String) {
            guard let index=m.panel?.items.firstIndex(where:{$0.name==name}) else{fatalError("Missing "+name)}
            m.panel?.cursor=index;m.select()
        }
        func providerRows()->[String] {m.panel!.items.map(\.name).filter{$0=="Ask Claude" || $0=="Ask ChatGPT"}}
        choose("AI providers");choose("Primary  ·  Luma only");choose("ChatGPT")
        choose("Secondary  ·  Off");choose("Claude");m.back()
        check(providerRows()==["Ask ChatGPT","Ask Claude"],"Recommended refreshes when a primary and secondary are enabled")
        check(m.panel!.items[m.panel!.cursor].name=="AI providers","Back retains AI providers focus")
        m.select();choose("Primary  ·  ChatGPT");choose("Claude");m.back()
        check(providerRows()==["Ask Claude","Ask ChatGPT"],"Recommended refreshes order after swapping roles")
        m.select();choose("Secondary  ·  ChatGPT");choose("Off");m.back()
        check(providerRows()==["Ask Claude"],"Recommended removes a disabled provider immediately")
        m.back()
        var asked=0
        m.testClaudePick={input,n in
            asked+=1
            let body=try JSONSerialization.jsonObject(with:Data(input.utf8)) as! [String:Any]
            check(Set(body.keys)==["genres","titles"] && n==8 && !input.contains(picked.name),"Recommended excludes hidden title and sends only genres and titles")
            return PlanSuggestion(index:0,reason:"Short explanation")
        }
        m.options()
        m.panel?.cursor=m.panel!.items.firstIndex{$0.name=="Ask Claude"}!
        m.select()
        check(asked==0 && m.panel?.title=="Ask Claude","no spend while browsing")
        m.select();try await wait(m)
        check(asked==1 && m.panel?.title=="Claude’s pick" && m.play==nil,"Recommended Claude pick without autoplay")
        m.back();m.testClaudePick=nil;try vault.write(priorAI)
        m.options();m.select();m.select()
        let text=m.panel!.advisorPrompt!
        check(!text.contains("plex://") && !text.contains("10.0.") && !text.contains(film(80).name) && !text.contains(picked.name),"chat handoff excludes history, hidden, credentials and IDs")
        m.panel?.cursor=2;m.select()
        for _ in 0..<100 {if m.screen.catalog.first?.pickReason=="Claude pick"{break};try await Task.sleep(nanoseconds:5_000_000)}
        check(m.screen.catalog.first?.pickReason=="Claude pick","accepted advice influences ranking")
        m.options();m.select();m.move(.down);m.select();m.select()
        for _ in 0..<100 {if m.screen.catalog.first?.pickReason=="Claude + Codex pick"{break};try await Task.sleep(nanoseconds:5_000_000)}
        check(m.screen.catalog.first?.pickReason=="Claude + Codex pick","both votes recorded locally")
        open("TV Shows",m);try await wait(m)
        check(m.folderTabs.last?.label=="Recommended","shows end tab")
        for _ in 1..<m.folderTabs.count {m.move(.right)}
        try await wait(m)
        check(m.isRecommended && m.screen.catalog.allSatisfy{$0.type=="show"} && !m.screen.rails.isEmpty,"TV picks separate")
        let d=SceneDetail(title:series);m.detail=d
        m.current(d,m.actions(d).count-1)
        check(m.panel?.items.contains{$0.name=="More like this"}==true,"series contextual entry")
        m.back();m.back();m.move(.left);check(m.screen.key=="7","left returns to last real library")
        open("Movies",m);try await wait(m)
        let elsewhereID=m.screen.catalog.first!.id
        m.move(.left)
        check(!m.isRecommended,"on ordinary folder before external viewing")
        m.leftApp();EpisodeServer.finish(Int(elsewhereID)!)
        let tab=m.folderCursor
        m.resumedApp();try await wait(m)
        check(!m.isRecommended && m.folderCursor==tab && m.toolbar && m.screen.catalog.first{$0.id==elsewhereID}?.watched==true,"ordinary folder refreshes external watched tick and retains tab focus")
        m.move(.down);m.move(.right)
        let tile=m.screen.selected?.id
        m.leftApp();m.resumedApp();try await wait(m)
        check(!m.toolbar && m.screen.selected?.id==tile,"normal grid focus remains on title")
        m.move(.up);m.move(.right);try await wait(m)
        check(m.isRecommended && !m.screen.rails.isEmpty && !m.screen.catalog.contains{$0.id==elsewhereID},"external completion disappears without a resume entry")
        let second=m.screen.catalog.first!.id
        m.leftApp();EpisodeServer.finish(Int(second)!)
        m.resumedApp();try await wait(m)
        check(!m.screen.catalog.contains{$0.id==second},"resume directly on Recommended refreshes history")
        let original=film(80)
        m.detail=SceneDetail(title:original)
        let justFinished=m.screen.catalog.first!
        m.leftApp();EpisodeServer.finish(Int(justFinished.id)!)
        m.resumedApp()
        check(m.sectionsLoading,"library refresh outstanding")
        m.current(m.detail!,m.actions(m.detail!).count-1)
        m.panel?.cursor=m.panel!.items.firstIndex{$0.name=="More like this"}!
        m.select();try await wait(m)
        check(m.panel?.title=="More like "+original.name && m.panel!.items.allSatisfy{!$0.name.hasPrefix(justFinished.name+"  ·")}, "related picks during refresh exclude newly completed title")
        m.back();m.back()
        EpisodeServer.finish(0)
        let sid=String(repeating:"e",count:24)
        let listing=Title.fromListing(["ratingKey":sid,"guid":"plex://movie/"+sid,"title":"Sample","type":"movie","Genre":[["tag":"History"]]])!
        check(m.marker(listing) == .empty,"browsing a link is not a viewing")
        m.streamFeedback(listing,finished:false)
        check(m.marker(listing) == .empty,"streaming in progress never shows as finished")
        m.streamFeedback(listing,finished:true)
        check(m.marker(listing) == .complete && child.marker(listing) == .empty,"manual completion local to this account")
        m.screen=Browse(key:"streaming",heading:"Streaming");m.screen.grid([listing]);m.toolbar=false
        m.quickMenu()
        let undo=m.panel!.items.firstIndex{$0.name=="Clear streaming status"}!
        m.panel?.cursor=undo;m.select()
        check(m.marker(listing) == .empty,"manual status reversible")
        m.setup();m.move(.down);m.move(.down);m.move(.down);m.select()
        check(m.panel?.title=="Trakt history","optional Trakt onboarding")
        print("PASS",count,"recommendation, profile isolation, advice and navigation checks")
    }
}
