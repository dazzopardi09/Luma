import Foundation

@main enum StreamingCheck {
    @MainActor static func main() async throws {
        var total=0
        func check(_ ok:Bool,_ message:String){
            precondition(ok,message);total+=1
        }
        let k="0123456789abcdef01234567"
        let d:Object=["type":"movie","ratingKey":k,"guid":"plex://movie/"+k,"title":"Example"]
        let cloud=Title.fromListing(d)!
        check(cloud.online && !cloud.playable && cloud.editions.isEmpty && !ListReference(cloud).isLocalItem,"cloud is browse only")
        var dated=d;dated["title"]="Example (2021)";dated["year"]=2021
        check(Title.fromListing(dated)?.display=="Example" && Title.fromListing(dated)?.caption.contains("2021")==true,"matching year shown once")
        dated["title"]="Example (1985)"
        check(Title.fromListing(dated)?.display=="Example (1985)","different year remains part of the title")
        var page=Browse(key:"streaming",heading:"Search");page.streamNotice="Discover unavailable"
        let saved=page;page=Browse(key:"streaming",heading:"Streaming")
        check(page.streamNotice.isEmpty && saved.streamNotice=="Discover unavailable","page-local warning")
        check(Title(d)==nil,"server guard")
        var local=d;local["ratingKey"]="45"
        let film=Title(local)!
        check(!film.online && film.playable && film.discoverID==k,"local playback")
        var home=Browse(key:"home",heading:"Home")
        check(home.homeShelf==nil,"empty Home")
        check(HomeShelf.width*1.5==375 && HomeShelf.width*6+HomeShelf.gap*5==1660,"six full portrait posters fit")
        home.set([Rail("Continue Watching",Array(repeating:film,count:10)),Rail("Recently Added",[cloud]),Rail("Third",Array(repeating:film,count:9))])
        check(home.homeShelf?.next=="Recently Added" && home.homeShelf?.columns==0..<6,"first Home shelf")
        for _ in 0..<9 {
            _=home.move(.right)
            check(home.homeShelf?.columns.count==6 && home.homeShelf?.columns.contains(home.column)==true,"horizontal focus remains visible")
        }
        _=home.move(.down)
        check(home.homeShelf?.name=="Recently Added" && home.homeShelf?.columns==0..<1 && home.column==0,"short Home shelf")
        _=home.move(.down)
        check(home.homeShelf?.next==nil && home.homeShelf?.columns==3..<9 && home.column==8,"last shelf without a false down cue")
        _=home.move(.up);_=home.move(.up)
        check(home.column==9 && home.homeShelf?.columns==4..<10,"restore original Home focus")
        var remake=d
        let other=String(repeating:"2",count:24)
        remake["guid"]="plex://movie/"+other;remake["ratingKey"]=other
        let another=Title.fromListing(remake)!
        check(Discover.merge([film],[cloud,another,another]).map(\.id)==["45",another.id],"different editions and deduplication")
        for broken in ["","1","../"+k,k+"?key=1",String(repeating:"A",count:24)] {
            var x=d;x["ratingKey"]=broken;x["guid"]="plex://movie/"+broken
            check(Title.fromListing(x)==nil,"catalogue id validation")
        }
        var wrong=d;wrong["guid"]="plex://show/"+k
        check(Title.fromListing(wrong)==nil,"type must match")
        check(Service.selected(nil).isEmpty && Service.selected([]).isEmpty,"preference defaults")
        let s:Object=["country":"AU","offerType":"subscription","platform":"stan","platformUrl":"https://www.stan.com.au/watch/bump?code=untrusted"]
        check(Offer(s)?.web.absoluteString=="https://www.stan.com.au/watch/bump","clean link")
        let stan=Offer(s)!.web
        let canonical="<link rel=\"canonical\" href=\"https://www.stan.com.au/watch/bump\" />"
        let article="<article data-guid=\"62908\" data-path=\"/programs/62908\">"
        check(Offer.stanProgramme(canonical+article,listing:stan)?.absoluteString=="https://play.stan.com.au/programs/62908","Stan association")
        check(Offer.stanProgramme(article,listing:stan)==nil,"no canonical")
        check(Offer.stanProgramme(canonical+article.replacingOccurrences(of:"/62908",with:"/111"),listing:stan)==nil,"mismatched ID")
        check(Offer.stanProgramme(canonical+article,listing:URL(string:"https://www.stan.com.au/watch/other")!)==nil,"different canonical")
        check(Offer.stanProgramme(canonical+article.replacingOccurrences(of:"62908",with:"../62908"),listing:stan)==nil,"non-numeric program")
        for (key,bad) in [("country","GB"),("offerType","buy"),("offerType","rent"),("offerType","paid"),("platform","x")] {
            var x=s;x[key]=bad
            check(Offer(x)==nil,"country and price policy")
        }
        for bad in ["https://www.stan.com.au.example.com/watch/a","http://www.stan.com.au/watch/a","https://user@www.stan.com.au/watch/film","https://www.stan.com.au:9090/watch/test","https://www.stan.com.au/watch/../account","https://www.stan.com.au/watch/%2e%2e/account","https://www.stan.com.au/watch//example.org","https://www.stan.com.au/watch/","https://www.stan.com.au/billing","ftp://www.stan.com.au/watch/x"] {
            var x=s;x["platformUrl"]=bad;check(Offer(x)==nil,"rejected provider URL")
        }
        var n=s;n["platform"]="netflix";n["platformUrl"]="https://www.netflix.com/au/title/80192646"
        var ad=n;ad["platform"]="netflix-basic-with-ads"
        n["platformInfo"]=["tvOS":["url":"nflx://www.netflix.com/watch/80192646?source=topshelf"]]
        check(Offer.choices([s,n,ad],preferred:[.netflix]).map(\.service)==[.netflix],"only subscribed services")
        let offers=Offer.choices([s,n,ad],preferred:[.netflix,.stan])
        check(offers.map(\.service)==[.netflix,.stan],"preferred provider and ad tier collapse")
        check(offers.first?.app?.absoluteString=="nflx://www.netflix.com/title/80192646","explicit Netflix title link")
        n["platformInfo"]=["tvOS":["url":"nflx://www.netflix.com/watch/45"]]
        check(Offer(n)?.app==nil,"mismatched app link")
        for (provider,url) in [("binge","https://binge.com.au/en-AU/show-detail/test/ArticleId%3Aabcd/id"),("max","https://play.max.com/show/abc"),("abc-iview","https://iview.abc.net.au/show/bluey"),("sbs-on-demand","https://www.sbs.com.au/ondemand/tv-series/test/")] {
            var t=s;t["platform"]=provider;t["platformUrl"]=url;t["offerType"]="free"
            check(Offer(t)?.web.absoluteString==url,"exact service link")
        }
        check(Service.selected(Service.initialTabs(nil,detected:[])).isEmpty,"no detections on first use")
        check(Service.selected(Service.initialTabs(nil,detected:[.netflix,.stan,.paramount])).isEmpty,"paid-only installation requires opt-in")
        check(Service.selected(["netflix","stan"]) == [.netflix,.stan],"keep existing opt-ins")
        let known=Service.detected{["tenplay","ninenow","stan","paramountplus"].contains($0.scheme)}
        check(known==[.nine,.ten,.stan,.paramount],"local handlers")
        check(Service.initialTabs(nil,detected:known)==["9now","tenplay"],"no paid assumptions")
        check(Service.initialTabs(["stan","abc-iview","tenplay"],detected:known)==["stan","abc-iview","tenplay","9now"],"extend without removing or duplicating")
        check(Service.initialTabs([],detected:known)==nil && Service.initialTabs(["stan"],detected:[])==nil,"Plex only and missing apps")
        check(Service.picker(known).prefix(known.count).allSatisfy{known.contains($0)} && Set(Service.picker(known))==Set(Service.allCases),"manual options retained")
        check(Service.nine.menuLabel(known).contains("Detected") && Service.max.menuLabel(known)=="HBO Max","only detected items marked")
        func channel(_ id:String,_ link:String)->Offer? {
            var t=s;t["platform"]=id;t["platformUrl"]=link;t["offerType"]=id=="paramount-plus" ? "subscription":"free"
            return Offer(t)
        }
        for (id,link,service) in [("9now","https://www.9now.com.au/demo",Service.nine),
                                  ("9now","https://www.9now.com.au/demo/season-1/episode-1",.nine),
                                  ("tenplay","https://10.com.au/movie/season-2/episode-1",.ten),
                                  ("tenplay","https://10play.com.au/sample",.ten),
                                  ("paramount-plus","https://www.paramountplus.com/au/shows/test/",.paramount)] {
            let result=channel(id,link+"?code=remove#fragment")
            check(result?.service==service && result?.web.absoluteString==link && result?.free==(service != .paramount),"AU title and tracking stripped")
            for bad in ["https://evil.test/x","https://www.9now.com.au.evil.test/x",link+"/../reset",link+"/%2e%2e/login",link+"/account",link+"@bad",link+"/%2Fxx",link.replacingOccurrences(of:"https:",with:"http:")] {
                check(channel(id,bad)==nil,"blocked malformed/foreign destination")
            }
        }
        let ten=channel("tenplay","https://10play.com.au/sample/season-2/episode-1?ref=ignore#extra")!
        let series=await ten.resolved(forSeries:true)
        let movie=await ten.resolved()
        var attempts=[String]()
        func tryCatchUp(_ offer:Offer,accept:Int) async throws -> Bool {
            attempts.removeAll()
            return try await offer.openCatchUp { link,universal in
                attempts.append((universal ? "link ":"app ")+link.absoluteString)
                return attempts.count==accept
            }
        }
        let both=["link https://10.com.au/sample","link https://10play.com.au/sample"]
        let exact=try await tryCatchUp(series,accept:1)
        check(exact && attempts==Array(both.prefix(1)),"10 series opens once without starting an arbitrary episode")
        let programmePath="/show/sample/sh123456abc"
        let catalogue=channel("tenplay","https://10.com.au"+programmePath+"?ref=ignore")!
        let programme=await catalogue.resolved(forSeries:true)
        let openedProgramme=try await tryCatchUp(programme,accept:1)
        let nativeTen="app tenplay://show/sample/sh123456abc"
        check(openedProgramme && attempts==[nativeTen],"10 passes the slug and show ID to the TV app")
        let retries=try await tryCatchUp(programme,accept:3)
        check(retries && attempts==[nativeTen,"link https://10.com.au"+programmePath,"link https://10play.com.au"+programmePath],"10 retries keep the full path")
        check(channel("tenplay","https://10.com.au/show/sample/wrong")?.catchUpTitle==nil,"no guessed 10 command")
        check(channel("tenplay","https://10.com.au/show/login/sh123")==nil,"reserved path rejected")
        let legacy=try await tryCatchUp(series,accept:2)
        check(legacy && attempts==both,"legacy title link can open without a second app launch")
        let missing=try await tryCatchUp(series,accept:0)
        check(!missing && attempts==both,"missing 10 returns control to Luma without opening Home")
        let filmLink=try await tryCatchUp(movie,accept:1)
        check(filmLink && attempts==["link https://10.com.au/sample/season-2/episode-1"],"10 media path preserved and tracking removed")
        let nine=channel("9now","https://www.9now.com.au/sample/?tracking=1#fragment")!
        let handled9=try await tryCatchUp(nine,accept:1)
        check(handled9 && attempts==["app ninenow://www.9now.com.au/sample"],"9Now needs the host, no trailing slash or tracking")
        let failed9=try await tryCatchUp(nine,accept:0)
        check(!failed9 && attempts==["app ninenow://www.9now.com.au/sample","link https://www.9now.com.au/sample/"],"9Now never sends the viewer to Home automatically")
        check(Service.allCases.map(\.rawValue)==["netflix","stan","amazon-prime-video","binge","max","abc-iview","sbs-on-demand","9now","tenplay","paramount-plus"],"only supported providers")
        check(Service.selected(["retired","stan"]) == [.stan],"ignore removed providers in saved preferences")
        check(Service.initialTabs(["retired","stan"],detected:known)==["stan","9now","tenplay"],"do not revive retired tabs")
        check(channel("retired","https://example.com/show")==nil,"removed service cannot supply a watch option")
        let ep=channel("9now","https://www.9now.com.au/sample/season-1/episode-2")!
        let page9=await ep.resolved(forSeries:true)
        check(page9.catchUpTitle?.absoluteString=="ninenow://www.9now.com.au/sample","9Now series goes to the programme")
        let otherService=try await tryCatchUp(Offer(s)!,accept:1)
        check(!otherService && attempts.isEmpty,"10 handling stays provider-specific")
        let cancelled=Task { @MainActor in
            try await series.openCatchUp { _,_ in
                attempts.append("cancel")
                withUnsafeCurrentTask { $0?.cancel() }
                return false
            }
        }
        do {_ = try await cancelled.value;check(false,"cancellation must stop the app fallback")}
        catch is CancellationError {check(attempts==["cancel"],"no app launch after Back")}
        let wrap="https://paramountplus.qflm.net/id?u="
        check(channel("paramount-plus",wrap+"https%3A%2F%2Fwww.paramountplus.com%2Fau%2Fmovies%2Fexample%2F")?.web.absoluteString=="https://www.paramountplus.com/au/movies/example/","unwrap AU destination")
        check(channel("paramount-plus",wrap+"https://evil.org/shows/demo/")==nil && channel("paramount-plus",wrap+"https://www.paramountplus.com/shows/title/&u=other")==nil,"reject redirection")
        check(channel("9now","https://10.com.au/demo")==nil && channel("tenplay","https://10.com.au/login")==nil,"provider mismatch and account path")
        var prime=s;prime["platform"]="amazon-prime-video"
        check(Offer(prime)==nil,"no arbitrary affiliate target")
        prime["platformInfo"]=["tvOS":["url":"aiv://play?gti=amzn1.dv.gti.12345678-abcd-1234-abcd-123456789012"]]
        check(Offer(prime)?.web.host=="www.primevideo.com","prime direct destination")
        for value in ["https://example.org/1.jpg","https://metadata-static.plex.tv/1.jpg?token=secret","https://image.tmdb.org/../a.jpg","http://image.tmdb.org/a.jpg","https://test@image.tmdb.org/a.jpg"] {
            check(Discover.artwork(value,wide:false)==nil,"rejected cloud artwork")
        }
        check(Discover.artwork("https://image.tmdb.org/t/p/original/one.jpg",wide:false)?.path=="/t/p/w500/one.jpg","downsized art")
        print("PASS",total,"streaming checks")
    }
}
