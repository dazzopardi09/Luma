import Foundation

@main enum TrailerCheck {
    static func main() {
        var count=0
        func check(_ v:Bool,_ msg:String) {precondition(v,msg); count+=1}
        typealias Lookup=TrailerDirectory
        let key=String(repeating:"a",count:24),cid=String(repeating:"b",count:24)
        let guid="plex://movie/"+key
        let meta:Object=["guid":guid,"title":"The Example","type":"movie","year":2021,"ratingKey":"30","Guid":[["id":"imdb://tt1234567"]]]
        let item=Title(meta)!
        let cloud=Title.fromListing(meta.merging(["ratingKey":key]){_,new in new})!
        check(Lookup.imdb(item,metadata:meta)=="tt1234567","exact imdb")
        check(Lookup.imdb(cloud,metadata:meta)==nil,"no numeric id for online")
        for (field,value) in [("guid","plex://movie/"+cid),("type","show"),("ratingKey","33")] {
            var wrong=meta;wrong[field]=value
            check(Lookup.imdb(item,metadata:wrong)==nil,"other identity")
        }
        var wrong=meta;wrong["Guid"]=[["id":"imdb://tt1234567"],["id":"imdb://tt7654321"]]
        check(Lookup.imdb(item,metadata:wrong)==nil,"ambiguous id")
        let signed="https://video.internetvideoarchive.net/video.mp4?cmd=6&customerid=7&publishedid=9&fmt=11&e=1234&h="+String(repeating:"a",count:32)
        let clip:Object=["type":"clip","subtype":"trailer","extraType":1,"duration":132000,"title":"The Example","ratingKey":cid,"primaryGuid":guid,"guid":"plex://clip/"+cid,"key":"/library/metadata/"+key+"/extras/"+cid,"Media":[["url":signed,"videoCodec":"h264","audioCodec":"aac"]]]
        let clean=Lookup.native(item,extras:[clip])!
        check(clean.seconds==132 && clean.url.absoluteString==signed,"native trailer")
        check(Lookup.native(cloud,extras:[clip]) != nil,"streaming trailer")
        for (field,value) in [("title","The Example (Blu-ray trailer)"),("title","The Example 2"),("title","The Example (Red Band Trailer)"),("title","A featurette"),("subtype","behindTheScenes"),("extraType","4"),("duration","30000"),("duration","7200000"),("key","/different"),("primaryGuid","plex://show/"+key),("redBand","1")] {
            var bad=clip;bad[field]=value
            check(Lookup.native(item,extras:[bad])==nil,"not a safe match: "+field)
        }
        for u in [signed+"&X-Plex-Token=abc",signed+"#a",signed.replacingOccurrences(of:".net/",with:".net.other/"),signed.replacingOccurrences(of:"https:",with:"http:"),signed.replacingOccurrences(of:"//video",with:"//user@video"),signed.replacingOccurrences(of:"/video.mp4",with:"/../private.mp4")]{
            check(Lookup.licensedURL(u)==nil,"untrusted media URL")
        }
        let id="abcdefghij1"
        let result:Object=["meta":["imdb_id":"tt1234567","id":"tt1234567","type":"movie","trailers":[["type":"Clip","source":"zzzzzzzzzzz"],["type":"Trailer","source":id],["type":"Trailer","source":id],["type":"Trailer","source":"evil?url=xx"]]] as Object]
        check(Lookup.videoIDs(result,imdb:"tt1234567",kind:"movie")==[id],"safe YouTube IDs")
        check(Lookup.videoIDs(result,imdb:"tt1234567",kind:"series").isEmpty,"type check")
        check(Lookup.videoIDs(result,imdb:"tt7654321",kind:"movie").isEmpty,"id check")
        let video:Object=["type":"video","author_name":"Sony Pictures Entertainment","author_url":"https://www.youtube.com/@sonypictures","title":"THE EXAMPLE • Official Trailer (HD)"]
        let link=Lookup.upload(video,video:id,item:item)!
        check(link.url.absoluteString=="https://www.youtube.com/watch?v="+id,"provider URL")
        for badTitle in ["The Example: Origins | Official Trailer","The Example Season Six Official Trailer","The Example Season 16 Official Trailer","The Example Trailer | Origins","Other Film Official Trailer","The Example 2 Trailer","The Example | Season 4 Trailer","The Example Official Blu-Ray Trailer","The Example Official Trailer Reaction","The Example Official Trailer Breakdown","The Example Red Band Trailer","The Example Trailer Fan Edit","The Example Official Teaser"] {
            var bad=video;bad["title"]=badTitle
            check(Lookup.upload(bad,video:id,item:item)==nil,"wrong video")
        }
        let show=Title(meta.merging(["type":"show","guid":"plex://show/"+key]){_,new in new})!
        for heading in ["The Example","The Example (2021)"] {
            for season in ["Season 1","Season One","Series 1"] {
                var candidate=video
                candidate["title"]=heading+" | "+season+" | Official Trailer"
                check(Lookup.upload(candidate,video:id,item:show) != nil,"allow first season")
                check(Lookup.upload(candidate,video:id,item:item)==nil,"movie cannot use series trailer")
            }
            for season in ["Season 2","Season 16","Season Six","Season 1 Part 2","Series 3","Season One Recap","Origins"] {
                var candidate=video
                candidate["title"]=heading+" | "+season+" | Official Trailer"
                check(Lookup.upload(candidate,video:id,item:show)==nil,"reject unrelated series trailer")
            }
        }
        var fan=video;fan["author_url"]="https://www.youtube.com/@sonypictures-fan"
        check(Lookup.upload(fan,video:id,item:item)==nil,"display name spoof")
        var menu=TrailerMenu(item,clip:clean,link:link)
        check(menu.rows.count==3 && menu.selection.hasPrefix("Play in Luma"),"prefer automatic return")
        menu.move(.down)
        check(menu.selection.contains("Sony Pictures"),"studio entry")
        menu.scan=link.url;menu.move(.down)
        check(menu.cursor==1,"QR locks cursor")
        let search=TrailerMenu(item,clip:nil,link:nil)
        check(search.rows.count==1 && search.selection.hasPrefix("Search YouTube"),"search only")
        let sourceURL=URL(string:"https://v3-cinemeta.strem.io/meta/movie/tt29365002.json")!
        let dest="https://cinemeta-live.strem.io/meta/movie/tt29365002.json"
        check(Lookup.catalogRedirect(from:sourceURL,location:dest,status:307)?.absoluteString==dest,"Westgate redirect")
        for altered in [dest+"?alt",dest+"#frag",dest.replacingOccurrences(of:"tt29365002",with:"tt29999999"),dest.replacingOccurrences(of:"movie",with:"series"),dest.replacingOccurrences(of:"https:",with:"http:"),dest.replacingOccurrences(of:".io/",with:".io.evil/"),dest.replacingOccurrences(of:"//",with:"//user@")] {
            check(Lookup.catalogRedirect(from:sourceURL,location:altered,status:307)==nil,"reject alternate catalog target")
        }
        check(Lookup.catalogRedirect(from:sourceURL,location:dest,status:200)==nil,"status gate")
        check(Lookup.catalogRedirect(from:URL(string:dest)!,location:dest,status:307)==nil,"no redirect loop")
        let western=Title.fromListing(["title":"Westgate","year":2025,"ratingKey":key,"type":"movie","guid":guid])!
        let madman:Object=["type":"video","author_url":"https://www.youtube.com/@madmanfilms","author_name":"Madman Films","title":"Westgate - Official Trailer"]
        let matched=Lookup.upload(madman,video:"_YSwXIio9O4",item:western)!
        let watchMenu=TrailerMenu(western,clip:nil,link:matched)
        check(watchMenu.selection.contains("Madman Films"),"Westgate opens on matched trailer")
        check(Lookup.watchID(matched.url)=="_YSwXIio9O4","direct video only")
        for bad in [matched.url.absoluteString+"&list=foo",matched.url.absoluteString+"#test","https://www.youtube.com/watch?v=bad","https://www.youtube.com/results?search_query=Westgate","https://www.youtube.com/"] {
            check(Lookup.watchID(URL(string:bad)!)==nil,"reject non-video app link")
        }
        let punctuation=Title(meta.merging(["title":"A+B & C: Café?", "year":2026]){_,new in new})!
        var fallback=TrailerMenu(punctuation,clip:nil,link:nil)
        guard case .phoneSearch(let qr)=fallback.rows[0] else{fatalError("expected QR fallback")}
        fallback.scan=qr
        check(fallback.scanTerm=="A+B & C: Café? 2026 movie official trailer","prefilled search")
        check(qr.absoluteString.contains("A%2BB%20%26%20C"),"escaped literal + and &")
        check(Lookup.watchID(qr)==nil,"QR URL cannot launch TV app")
        let stan=Offer(["country":"AU","offerType":"subscription","platform":"stan","platformUrl":"https://www.stan.com.au/watch/example"])!
        for copies in 0...3 {
            for offers in 0...3 {
                var state=WatchChoices(title:cloud,copies:Array(repeating:item,count:copies),offers:Array(repeating:stan,count:offers),notice:"")
                let total=copies+offers
                check((0..<state.count).compactMap(state.sourceIndex)==Array(0..<total),"every source still selectable")
                check(state.selection==(copies>0 ? "Open in Luma":offers>0 ? "Stan":"Trailers"),"preferred source unchanged")
                state.cursor=state.trailerIndex
                check(state.selection=="Trailers","menu position")
                state.fallback=stan;state.move(.down)
                check(state.cursor==state.trailerIndex && state.selection.hasPrefix("Scan"),"provider QR preserved")
            }
        }
        print("PASS",count,"trailer checks")
    }
}
