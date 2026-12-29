import Foundation
let oldGUID="plex://movie/111111111111111111111111"
let newGUID="plex://movie/222222222222222222222222"
let stored="upload://posters/"+String(repeating:"a",count:40)
let online="https://image.tmdb.org/t/p/original/abc.jpg"
// Expected SHA-1 of the synthetic abc.jpg URL above, computed independently.
let cachedPoster="metadata://posters/tv.plex.agents.movie_69edf05f83ff4424c39820e3aafaa1fe1a3a0911"
let seriesPoster="metadata://posters/tv.plex.agents.series_69edf05f83ff4424c39820e3aafaa1fe1a3a0911"
let original:Object=["ratingKey":"77","librarySectionID":"1","title":"Dry","guid":oldGUID,"type":"movie","year":2021,"thumb":"/library/metadata/77/thumb/1"]
private final class Fake:URLProtocol {
    static var title=original
    static var changed=false,stale=false,denied=false,absent=false,locked=false
    static var reads=0,writes=0,selectionChecks=0,thumbnailDelay=0
    static var replaceAfterSave=false,cacheAfterSave=false,chooseCached=false
    override class func canInit(with r:URLRequest)->Bool{true}
    override class func canonicalRequest(for r:URLRequest)->URLRequest{r}
    override func startLoading(){
        let u=request.url!,path=u.path
        precondition(u.host=="192.168.2.9" && request.value(forHTTPHeaderField:"X-Plex-Token")=="fake")
        let q=Dictionary(uniqueKeysWithValues:(URLComponents(url:u,resolvingAgainstBaseURL:false)?.queryItems ?? []).map{($0.name,$0.value ?? "")})
        var box=Object(),code=200
        if request.httpMethod=="PUT" {
            Self.writes+=1
            if Self.denied {code=403}
            else if path=="/library/metadata/77/match" {
                precondition(q==["guid":newGUID,"name":"The Dry"])
                Self.title["guid"]=newGUID;if Self.replaceAfterSave {Self.title["addedAt"]="1650000002"};if !Self.locked {Self.title["title"]="The Dry"}
            }else {
                precondition(path=="/library/metadata/77/poster" && q==["url":Self.chooseCached ? cachedPoster:online])
                Self.changed=true;Self.thumbnailDelay=1;Self.selectionChecks=0
            }
        }else {
            precondition(request.httpMethod=="GET")
            Self.reads+=1
            switch path {
            case "/library/metadata/77":
                if Self.changed && Self.selectionChecks>0 && Self.thumbnailDelay==0 {
                    Self.title["thumb"]="/library/metadata/77/thumb/2";Self.thumbnailDelay = -1
                }else if Self.thumbnailDelay>0 && Self.selectionChecks>0 {Self.thumbnailDelay-=1}
                var t=Self.title
                if Self.stale {t["guid"]="plex://movie/333333333333333333333333"}
                box["Metadata"]=[t]
            case "/library/metadata/77/matches":
                precondition(q["manual"]=="1" && q["year"]==nil && q["agent"]=="tv.plex.agents.movie" && q["title"]=="Dry")
                let m:Object=["type":"movie","name":"The Dry","year":2021,"guid":newGUID,"thumb":"https://images.plex.tv/photo?url=https%3A%2F%2Fimage.tmdb.org%2Ft%2Fp%2Foriginal%2Fabc.jpg"]
                box["SearchResult"]=Self.absent ? []:[m,m,["name":"Other","type":"movie","guid":"../bad"]]
            case "/library/metadata/77/posters":
                if Self.changed {Self.selectionChecks+=1}
                let id=Self.chooseCached || (Self.changed && Self.cacheAfterSave) ? cachedPoster:online
                box["Metadata"]=[["ratingKey":stored,"selected":!Self.changed],["ratingKey":id,"selected":Self.changed],["ratingKey":"http://example.com/private"],["ratingKey":"file:///bad"]] as [Object]
            case "/library/metadata/77/file":
                precondition(q==["url":stored] || q==["url":cachedPoster])
            default:preconditionFailure("unexpected request")
            }
        }
        let data=try! JSONSerialization.data(withJSONObject:["MediaContainer":box])
        client!.urlProtocol(self,didReceive:HTTPURLResponse(url:u,statusCode:code,httpVersion:nil,headerFields:nil)!,cacheStoragePolicy:.notAllowed)
        client!.urlProtocol(self,didLoad:data);client!.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading(){}
}
@main enum RepairCheck {
    static func main()async throws {
        var count=0
        func check(_ b:Bool,_ text:String){precondition(b,text);count+=1}
        var server=PlexServer(name:"Test",id:"d",token:"fake",client:"test",base:URL(string:"http://192.168.2.9:32400")!)
        let cfg=URLSessionConfiguration.ephemeral;cfg.protocolClasses=[Fake.self]
        let repair=LibraryRepair(api:PlexAPI(server,mock:URLSession(configuration:cfg)))
        let old=Title(original)!
        var poster=try await repair.menu(old,.poster)
        check(poster.options.count==2 && poster.option!.selected,"current and safe posters")
        _=try await repair.preview(poster.option!,for:old)
        check(Fake.writes==0,"preview is read only")
        poster.move(.right)
        check(poster.option!.id==online,"next poster")
        let forbidden=try? await repair.commit(poster)
        check(forbidden==nil && Fake.writes==0,"unconfirmed disabled")
        poster.confirming=true
        let cancelled=try? await repair.commit(poster)
        check(cancelled==nil && Fake.writes==0,"cancel default")
        poster.move(.right)
        let updated=try await repair.commit(poster)
        check(Fake.writes==1 && updated.poster.hasSuffix("/2"),"one poster write and readback")
        check(Fake.selectionChecks==2 && Fake.thumbnailDelay == -1,"selection visible before thumbnail, readback waits")
        let replay=try? await repair.commit(poster)
        check(replay==nil && Fake.writes==1,"stale poster not repeated")
        var match=try await repair.menu(updated,.match)
        check(match.options.count==1 && match.option?.preview==online,"valid match, duplicate removed")
        match.move(.down)
        check(match.search,"edit search");match.move(.up)
        check(match.cursor==0 && match.option?.name=="The Dry","return to choice")
        var wide=RepairMenu(item:old,kind:.match,query:"Dry",options:Array(repeating:match.option!,count:12))
        wide.move(.right);wide.move(.down)
        check(wide.search && wide.visibleCursor==1,"search preserves visible window")
        wide.move(.up);check(wide.cursor==1,"up restores prior match")
        match.confirming=true;match.move(.right);match.cancelConfirmation()
        check(!match.confirming && !match.apply,"back cancels without side effects")
        match.confirming=true;match.move(.right)
        Fake.stale=true
        let stale=try? await repair.commit(match)
        check(stale==nil && Fake.writes==1,"reject replaced library id")
        Fake.stale=false;Fake.absent=true
        let gone=try? await repair.commit(match)
        check(gone==nil && Fake.writes==1,"reject removed option")
        Fake.absent=false;Fake.denied=true
        do {_=try await repair.commit(match);preconditionFailure()}catch RepairIssue.denied{}
        check(Fake.writes==2,"denied request no retry")
        Fake.denied=false
        let fixed=try await repair.commit(match)
        check(Fake.writes==3 && fixed.guid==newGUID && fixed.name=="The Dry","one confirmed match")
        var list=PersonalList(nil);list.toggle(updated);list.repairReference(updated,fixed)
        check(list.contains(fixed) && !list.contains(old),"list GUID follows deliberate repair")
        var b=Browse(key:"1",heading:"Movies")
        b.grid([old]);b.repairTitle{$0.id==old.id ? fixed:$0}
        check(b.catalog.first?.guid==newGUID && b.selected?.guid==newGUID,"grid and current tile updated")
        var s=Browse(key:"home",heading:"Home");s.set([Rail("Movies",[old])]);s.repairTitle{_ in fixed}
        check(s.selected?.name=="The Dry","shelf updated")
        let reads=Fake.reads
        server.viewer=Viewer(name:"Guest",libraries:["1"])
        let child=LibraryRepair(api:PlexAPI(server,mock:URLSession(configuration:cfg)))
        let blocked=try? await child.menu(old,.poster)
        let hidden=try? await child.commit(match)
        check(blocked==nil && hidden==nil && reads==Fake.reads && Fake.writes==3,"viewer cannot read or edit")
        var unmatched=old;unmatched.guid="";unmatched.poster="";unmatched.serverAddedAt="1650000000"
        check(LibraryRepair.supports(unmatched,kind:.poster) && LibraryRepair.supports(unmatched,kind:.match),"missing GUID repair options")
        check(LibraryRepair.sameItem(unmatched,unmatched,opening:false),"timestamp-backed match")
        var replacement=unmatched;replacement.serverAddedAt="1650000001"
        check(!LibraryRepair.sameItem(unmatched,replacement,opening:false),"unmatched timestamp changed")
        unmatched.serverAddedAt=""
        check(!LibraryRepair.sameItem(unmatched,unmatched,opening:false),"insufficient stable identity")
        func part(_ id:String)->Edition {Edition(["id":id,"Part":[["id":id,"key":"/library/parts/"+id+"/movie.mkv"]]])!}
        unmatched.editions=[part("11")];replacement=unmatched;replacement.editions=[part("12")]
        check(LibraryRepair.sameItem(unmatched,unmatched,opening:false) && !LibraryRepair.sameItem(unmatched,replacement,opening:false),"file part binding")
        var fresh=original;fresh["guid"]="";fresh["addedAt"]="1650000000";fresh["thumb"]=""
        Fake.title=fresh
        var noMatch=try await repair.menu(Title(fresh)!,.match)
        noMatch.confirming=true;noMatch.apply=true
        Fake.title["addedAt"]="1650000001"
        let replaced=try? await repair.commit(noMatch)
        check(replaced==nil && Fake.writes==3,"unmatched replacement rejected before write")
        Fake.title=fresh
        let repaired=try await repair.commit(noMatch)
        check(repaired.guid==newGUID && Fake.writes==4,"unmatched repair readback")
        Fake.title=original;Fake.locked=true
        var locked=try await repair.menu(old,.match)
        locked.confirming=true;locked.apply=true
        let renamed=try await repair.commit(locked)
        check(renamed.name=="Dry" && renamed.guid==newGUID && locked.option?.label=="The Dry (2021)" && Fake.writes==5,"locked display title and correct match")
        let postMatch=try await repair.menu(renamed,.poster)
        check(postMatch.item.guid==newGUID && !postMatch.options.isEmpty,"accept poster picker after locked title")
        Fake.title=fresh;Fake.replaceAfterSave=true
        let wrongFile=try? await repair.commit(noMatch)
        check(wrongFile==nil && Fake.writes==6,"post-write item replacement is not accepted")
        check(!LibraryRepair.sameFile(unmatched,replacement),"changed part after write")
        var invalid=old;invalid.type="episode"
        check(!LibraryRepair.supports(invalid,kind:.poster),"no episode changes")
        invalid.type="show";check(LibraryRepair.supports(invalid,kind:.poster) && !LibraryRepair.supports(invalid,kind:.match),"shows poster only")
        invalid.id="discover.bad";check(!LibraryRepair.supports(invalid,kind:.poster),"no streaming changes")
        check(RepairOption.source("https://images.plex.tv/photo?url=https%3A%2F%2Fbad.example%2Ffoo.jpg")==nil,"blocked external provider")
        check(!RepairOption.local("upload://posters/../secret"),"blocked invalid local id")
        check(RepairOption.storedKey(online,type:"movie")==cachedPoster,"Plex movie identifier matches independent example")
        check(RepairOption.storedKey(online,type:"show")==seriesPoster,"Plex series identifier")
        let cachedRow:Object=["ratingKey":cachedPoster,"selected":true]
        let seriesRow:Object=["ratingKey":seriesPoster,"selected":true]
        check(RepairOption.confirmed(online,type:"show",rows:[seriesRow]),"saved show")
        check(!RepairOption.confirmed(online,type:"show",rows:[cachedRow]),"reject wrong agent")
        check(!RepairOption.confirmed(online,type:"movie",rows:[seriesRow]),"reject wrong movie cache")
        check(!RepairOption.confirmed(online,type:"movie",rows:[cachedRow,seriesRow]),"never accept contradictory selection")
        check(!RepairOption.confirmed(online+"s",type:"movie",rows:[cachedRow]),"unrecognised source")
        check(!RepairOption.confirmed(online.replacingOccurrences(of:"abc",with:"def"),type:"movie",rows:[cachedRow]),"wrong cache entry")
        check(!RepairOption.confirmed(online,type:"movie",rows:[["ratingKey":cachedPoster,"selected":false]]),"offered but not selected")
        for bad in [cachedPoster+"?",cachedPoster+"\n",cachedPoster+"%2f",cachedPoster+"/../../",String(cachedPoster.dropLast()),cachedPoster+"a",cachedPoster.replacingOccurrences(of:"movie",with:"other")] {
            check(!RepairOption.local(bad) && RepairOption.poster(["ratingKey":bad],number:1)==nil,"reject malformed local reference")
        }
        for cached in [false,true] {
            Fake.title=original;Fake.changed=false;Fake.replaceAfterSave=false
            Fake.cacheAfterSave=true;Fake.chooseCached=cached;Fake.thumbnailDelay=0;Fake.selectionChecks=0
            var page=try await repair.menu(old,.poster)
            page.move(.right);page.confirming=true;page.apply=true
            let before=Fake.writes
            let refreshed=try await repair.commit(page)
            check(refreshed.poster.hasSuffix("/2") && Fake.writes==before+1 && Fake.selectionChecks==2,"cache rewrite or reselect with one write")
            let current=try await repair.menu(refreshed,.poster)
            check(current.option?.id==cachedPoster && current.option?.selected==true,"focus current stored poster")
            _=try await repair.preview(current.option!,for:refreshed)
            let second=try? await repair.commit(page)
            check(second==nil && Fake.writes==before+1,"no duplicate stale write")
        }
        if CommandLine.arguments.contains("--readback") {
            let sample=try JSONSerialization.jsonObject(with:FileHandle.standardInput.readDataToEndOfFile()) as! Object
            let rows=sample.many("posters")
            let options=rows.compactMap{RepairOption.poster($0,number:1)}
            check(RepairOption.confirmed(sample.s("lastChoice"),type:"movie",rows:rows),"exact logged selection matches current server result")
            check(options.filter{$0.selected}.count==1 && options.count==sample.i("count"),"all supported real choices and current")
            print("PASS read-only Plex readback",options.count,"choices, selected",options.firstIndex{$0.selected}!+1)
        }
        if CommandLine.arguments.contains("--sample") {
            let sample=try JSONSerialization.jsonObject(with:FileHandle.standardInput.readDataToEndOfFile()) as! Object
            let item=Title(sample["item"] as! Object)!
            let posters=sample.many("posters").compactMap{RepairOption.poster($0,number:1)}
            let choices=sample.many("matches").compactMap{RepairOption.match($0,current:item.guid)}
            check(posters.count==5 && posters.filter{$0.selected}.count==1,"Plex artwork fixture")
            check(choices.first?.name=="The Dry" && choices.first?.preview.isEmpty==false,"Plex match fixture")
            print("Local Plex fixture",posters.count,"posters",choices.count,"matches")
        }
        print("PASS",count,"library repair checks, mock writes only")
    }
}
