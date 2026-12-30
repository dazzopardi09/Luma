import Foundation

@main enum StreamingCheck {
    static func main() {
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
        let known=Service.detected{["tenplay","com.swm.live","ninenow","stan","paramountplus"].contains($0.scheme)}
        check(known==[.seven,.nine,.ten,.stan,.paramount],"local handlers")
        check(Service.initialTabs(nil,detected:known)==["7plus","9now","tenplay"],"no paid assumptions")
        check(Service.initialTabs(["stan","abc-iview","tenplay"],detected:known)==["stan","abc-iview","tenplay","7plus","9now"],"extend without removing or duplicating")
        check(Service.initialTabs([],detected:known)==nil && Service.initialTabs(["stan"],detected:[])==nil,"Plex only and missing apps")
        check(Service.picker(known).prefix(known.count).allSatisfy{known.contains($0)} && Set(Service.picker(known))==Set(Service.allCases),"manual options retained")
        check(Service.nine.menuLabel(known).contains("Detected") && Service.max.menuLabel(known)=="HBO Max","only detected items marked")
        func channel(_ id:String,_ link:String)->Offer? {
            var t=s;t["platform"]=id;t["platformUrl"]=link;t["offerType"]=id=="paramount-plus" ? "subscription":"free"
            return Offer(t)
        }
        for (id,link,service) in [("7plus","https://7plus.com.au/the-shows",Service.seven),
                                  ("9now","https://www.9now.com.au/demo",.nine),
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
        let wrap="https://paramountplus.qflm.net/id?u="
        check(channel("paramount-plus",wrap+"https%3A%2F%2Fwww.paramountplus.com%2Fau%2Fmovies%2Fexample%2F")?.web.absoluteString=="https://www.paramountplus.com/au/movies/example/","unwrap AU destination")
        check(channel("paramount-plus",wrap+"https://evil.org/shows/demo/")==nil && channel("paramount-plus",wrap+"https://www.paramountplus.com/shows/title/&u=other")==nil,"reject redirection")
        check(channel("9now","https://7plus.com.au/demo")==nil && channel("tenplay","https://10.com.au/login")==nil,"provider mismatch and account path")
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
