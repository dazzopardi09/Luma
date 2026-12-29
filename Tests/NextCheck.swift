import Foundation

private final class ServiceMock:URLProtocol {
    static var requests=0
    static var item=Object()
    override class func canInit(with request:URLRequest)->Bool {true}
    override class func canonicalRequest(for request:URLRequest)->URLRequest {request}
    override func startLoading(){
        precondition(request.httpMethod=="GET" && request.url!.path=="/library/metadata/7")
        Self.requests+=1
        let data=try! JSONSerialization.data(withJSONObject:["MediaContainer":["Metadata":[Self.item]]])
        client!.urlProtocol(self,didReceive:HTTPURLResponse(url:request.url!,statusCode:200,httpVersion:nil,headerFields:nil)!,cacheStoragePolicy:.notAllowed)
        client!.urlProtocol(self,didLoad:data)
        client!.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading(){}
}

@main enum NextCheck {
    static func main() async throws {
        var n=0
        func check(_ value:Bool,_ key:String) {precondition(value,key);n+=1}
        func row(_ id:Int,_ kind:String="episode",_ season:Int=1,_ number:Int=1)->Object {
            ["type":kind,"ratingKey":String(id),"title":"Plot twist","guid":"plex://\(kind)/\(id)","parentRatingKey":kind=="season" ? "55":String(100+season),"grandparentRatingKey":"55","parentIndex":season,"index":number,"summary":"Ending revealed","duration":1200000,"thumb":"/library/metadata/7/thumb","art":"/library/metadata/7/art","librarySectionID":5,"leafCount":10,"viewCount":1,"viewOffset":35000]
        }
        let s0=Title(row(100,"season",0,0))!,s1=Title(row(101,"season",1,1))!,s2=Title(row(102,"season",2,2))!
        var first=Title(row(7))!,last=Title(row(8,"episode",1,10))!,next=Title(row(9,"episode",2,1))!
        first.watched=false;first.offset=0;last.watched=false;next.watched=false
        check(EpisodeRules.initial([s0,s1,s2],last:s1.id,resume:next)==2,"season resume")
        check(EpisodeRules.start([first,last],last:first.id,resume:last)==1,"episode resume")
        check(EpisodeRules.start([first,last],last:first.id,resume:nil)==1,"partial wins")
        check(EpisodeRules.nextSeason(after:last,in:[s0,s2,s1])?.id==s2.id,"skip special")
        check(EpisodeOrder.next(after:last,in:[last,next])?.id==next.id,"autoplay crossing")
        var wrong=next;wrong.seriesID="8"
        check(EpisodeOrder.next(after:last,in:[last,wrong])==nil,"different series")
        check(!EpisodeRules.crosses(last,Title(row(3,"episode",0,1))!),"special excluded")
        first.chapters=[Chapter(title:"Plot twist",seconds:60,thumb:"revealing")]
        let hidden=LibraryShelves.clean(first,true)
        check(hidden.chapters.first?.title=="Chapter 1" && hidden.chapters.first?.thumb=="" && hidden.chapters.first?.seconds==60,"chapters still seek without spoilers")
        check(hidden.poster.isEmpty && hidden.still.isEmpty && hidden.art.isEmpty && !hidden.summary.contains("revealed") && hidden.name=="Episode 1","spoilers")
        var seen=first;seen.watched=true
        check(LibraryShelves.clean(seen,true).still==seen.still && LibraryShelves.clean(first,false).name==first.name,"reveal")
        var book=LocalHistory();book.save(last)
        check(LocalHistory(book.data).pending==["8"],"local resume")
        check(book.apply(last).offset==35 && book.apply(seen).watched==false,"ledger independence")
        var changed=last;changed.guid="different"
        check(book.apply(changed).offset==0,"replaced file")
        var server=PlexServer(name:"test",id:"local",token:"fixture",client:"fixture",base:URL(string:"http://10.0.0.8:32400")!)
        let owner=server.scope
        server.viewer=Viewer(name:"Example",libraries:["5"])
        let config=URLSessionConfiguration.ephemeral;config.protocolClasses=[ServiceMock.self]
        let api=PlexAPI(server,mock:URLSession(configuration:config))
        defer {UserDefaults.standard.removeObject(forKey:api.viewerKey)}
        var adult=row(8);adult["librarySectionID"]=2
        var missing=row(9);missing.removeValue(forKey:"librarySectionID")
        let box:Object=["Metadata":[row(7),adult,missing]]
        let allowed=api.decoded(box)
        check(allowed.map(\.id)==["7"] && !allowed[0].watched && allowed[0].offset==0,"allowed libraries only")
        check(api.decoded(["librarySectionID":"5"],rows:[missing,adult]).map(\.id)==["9"],"inherited section")
        check(server.scope != owner && !TitleAction.choices(SceneDetail(title:Title(row(8,"movie"))!),restricted:true).contains(.sources),"restricted account")
        ServiceMock.item=row(7)
        let saved=try await api.setWatched(WatchUpdate(target:allowed[0],watched:true))
        check(saved.watched && api.history.apply(first).watched,"local watched")
        server.viewer=Viewer(name:"Other",libraries:["5"])
        let other=PlexAPI(server,mock:URLSession(configuration:config))
        check(other.viewerKey != api.viewerKey && !other.history.apply(first).watched,"viewer independence")
        let undone=try await api.setWatched(WatchUpdate(target:saved,watched:false))
        check(!undone.watched,"local unwatched")
        func edition(_ id:Int,_ codec:String="eac3",lang:String="ita")->Edition{
            let streams:[Object]=[["streamType":2,"index":1,"id":id,"codec":codec,"languageCode":lang],["streamType":3,"index":2,"id":id+10,"codec":"srt","languageCode":"eng","forced":1]]
            return Edition(["id":id,"Part":[["id":id,"key":"/library/parts/\(id)/file","Stream":streams]]])!
        }
        let a=edition(1),b=edition(2,"aac")
        try await api.timeline(first,edition:a,seconds:45,state:"playing",session:"check")
        check(ServiceMock.requests==2,"no owner timeline or scrobbles")
        let prefs=UserDefaults.standard,scope=UUID().uuidString
        defer {for key in prefs.dictionaryRepresentation().keys where key.hasPrefix(scope){prefs.removeObject(forKey:key)}}
        let store=SeriesTracks(prefs:prefs,scope:scope)
        store.save(a.streams.first,type:2,item:last,file:a,series:true)
        store.save(a.streams.last,type:3,item:last,file:a,series:true)
        check(store.choice(2,item:next,file:b)?.id=="2" && store.choice(3,item:next,file:b)?.id=="12","language and forced subtitles across seasons")
        check(store.choice(2,item:wrong,file:b)==nil && store.choice(2,item:next,file:edition(4,lang:"fra"))==nil,"no unrelated fallback")
        store.save(nil,type:3,item:next,file:b,series:false)
        check(store.choice(3,item:next,file:b)==nil,"local override off")
        store.save(b.streams.last,type:3,item:next,file:b,series:false)
        store.save(nil,type:3,item:last,file:a,series:true)
        check(store.choice(3,item:next,file:b)==nil,"new series off clears older subtitle overrides")
        store.save(b.streams.last,type:3,item:next,file:b,series:false)
        check(store.choice(3,item:next,file:b)?.id=="12","new episode override after series off")
        let foreign:[Object]=[
            ["streamType":2,"index":1,"id":51,"codec":"aac","languageCode":"spa","original":1],
            ["streamType":2,"index":2,"id":52,"codec":"aac","languageCode":"eng","default":1],
            ["streamType":3,"index":3,"id":53,"codec":"srt","languageCode":"eng","forced":1],
            ["streamType":3,"index":4,"id":54,"codec":"srt","languageCode":"eng","hearingImpaired":1],
            ["streamType":3,"index":5,"id":55,"codec":"srt","languageCode":"eng"],
            ["streamType":3,"index":6,"id":56,"codec":"srt","languageCode":"deu"]]
        let file=Edition(["id":50,"Part":[["id":60,"key":"/library/parts/60/file","Stream":foreign]]])!
        let user=SeriesTracks(prefs:prefs,scope:scope+"L.")
        var media=next;media.editions=[file]
        var d=SceneDetail(title:media);user.load(&d)
        check(user.policy.main=="en" && !user.policy.preferDub && user.policy.mode == .different,"default preference")
        check(d.audio==nil && d.subtitle?.id=="55" && d.automaticSubtitles,"original with full English, avoid forced and SDH")
        let decide=user.policy.decision(file:file)
        check(decide(1,"spa") && !decide(2,"eng") && !decide(1,"en-US") && decide(2,"fr"),"actual soundtrack wins")
        check(decide(1,"und") && !decide(2,"und") && !decide(99,"und"),"Plex index fallback with unknown language")
        check(user.policy.candidate(b)==nil,"skip forced-only")
        check(LanguagePolicy.code("deu")=="de" && LanguagePolicy.code("ger")=="de" && LanguagePolicy.code("Italian")=="it" && LanguagePolicy.code("pt-BR")=="pt","ISO aliases")
        user.save(nil,type:3,item:media,file:file,series:false);user.load(&d)
        check(!d.automaticSubtitles && d.subtitle==nil,"explicit off sticks")
        user.useAutomatic(media,file);user.load(&d)
        check(d.automaticSubtitles && d.subtitle?.id=="55","automatic restored")
        user.save(nil,type:3,item:media,file:file,series:true);user.load(&d)
        check(!d.automaticSubtitles && d.subtitle==nil,"series off sticks")
        user.useAutomatic(media,file,series:true)
        prefs.set(true,forKey:user.scope+"preferDub");user.load(&d)
        check(d.audio?.id=="52" && d.subtitle==nil,"prefer matching dub")
        prefs.set("de",forKey:user.scope+"mainLanguage");user.load(&d)
        check(d.audio==nil && d.subtitle?.id=="56","German captions, dub unavailable")
        prefs.set("Always",forKey:user.scope+"subtitleMode")
        check(user.policy.enable("deu"),"always captions")
        prefs.set("Off",forKey:user.scope+"subtitleMode")
        check(user.policy.candidate(file)==nil,"disable auto captions")
        user.save(file.streams[4],type:3,item:media,file:file,series:false);user.load(&d)
        check(!d.automaticSubtitles && d.subtitle?.id=="55","explicit track wins when defaults off")
        check(store.policy.mode == .different && store.policy.main=="en","viewer isolation")
        var layout=HomeLayout()
        let items=(1...14).map{Title(row($0,"movie"))!}
        let rails=[Rail("Home",items),Rail("My List",[first]),Rail("New releases",[next])]
        layout.toggle("My List");layout.first("New releases")
        let rows=LibraryShelves.sorted(rails,layout:HomeLayout(try JSONEncoder().encode(layout)))
        check(rows.map(\.name)==["New releases","Home"],"shelf persistence")
        var page=Browse(key:"home",heading:"Home");page.set(rails)
        check(LibraryShelves.nextPosters(page).map(\.id)==["7","8","9","10"],"bounded prefetch")
        page.column=3;page.set(rows);check(page.selected?.id=="4" && page.row==1,"refresh keeps focus")
        var group=ShelfGroup(name:"Test")
        var older=items[2],newer=items[1];older.release="2011-02-01";newer.release="2012-01-01"
        group.toggle(newer);group.toggle(older)
        let values=[older,newer]
        check(group.arranged(values).first?.id==newer.id,"manual order")
        group.chronological=true
        check(group.arranged(values).first?.id==older.id,"release order")
        group.shift(newer,1)
        check(!group.chronological && group.arranged(values).first?.id==older.id,"manual reorder")
        let key=String(repeating:"a",count:24)
        let online=Title.fromListing(["type":"movie","title":older.name,"guid":"plex://movie/"+key,"ratingKey":key])!
        var list=PersonalList(nil);list.toggle(older);list.toggle(online)
        let card=try JSONDecoder().decode(ListingCard.self,from:JSONEncoder().encode(ListingCard(online)))
        let restored=PersonalList(list.data).resolve([older,card.title!])
        check(restored.count==2 && Set(restored.map(\.id))==[older.id,online.id],"list sources")
        let menu=WatchChoices(title:online,copies:[older,newer],offers:[],notice:"")
        check(menu.sourceIndex(0)==0 && menu.sourceIndex(1)==nil && menu.sourceIndex(2)==nil && menu.sourceIndex(3)==1,"correct source index")
        let xml="<rx><cmd><name>GetAudioInfo</name><list><param name=\"sound\">DOLBY SURROUND</param><param name=\"signal\">PCM</param><param name=\"fs\">48 kHz</param></list></cmd></rx>"
        check(try HandoffNetwork.inputSignal(Data(xml.utf8))=="PCM  ·  48 kHz","signal, not DSP")
        check((try? HandoffNetwork.inputSignal(Data(xml.replacingOccurrences(of:"PCM",with:"---").utf8)))==nil,"input missing")
        print("PASS \(n) library, profile, preference, remote menu, autoplay, privacy and receiver checks")
    }
}
