import Foundation
import CryptoKit

enum RepairKind:String {case match="Fix Match",poster="Change Poster"}
enum RepairIssue:Error,LocalizedError {
    case stale,denied,unknown,invalid,posterPending
    var errorDescription:String? {
        switch self {
        case .stale:return "The library changed. Reopen the title to see the latest choices."
        case .denied:return "Plex didn’t allow this edit. Use the server owner’s account."
        case .unknown:return "Plex hasn’t confirmed this change yet. Reopen the title before trying again."
        case .posterPending:return "Plex hasn’t confirmed the poster yet. Open Change Poster to check the current image."
        case .invalid:return "This poster couldn’t be loaded. Choose another image."
        }
    }
}

struct RepairOption:Identifiable,Equatable {
    let id:String,name:String,year:String,description:String,preview:String
    let selected:Bool
    var label:String {year.isEmpty ? name:name+" ("+year+")"}
    static func source(_ raw:String)->String? {
        if Discover.artwork(raw,wide:false) != nil {return raw}
        guard let c=URLComponents(string:raw),c.scheme=="https",c.host=="images.plex.tv",c.path=="/photo",
              c.user==nil,c.password==nil,c.port==nil,c.fragment==nil,
              let urls=c.queryItems?.filter({$0.name=="url"}),urls.count==1,
              let value=urls.first?.value,Discover.artwork(value,wide:false) != nil else{return nil}
        return value
    }
    // Plex replaces a downloaded URL with its agent-specific artwork ID.
    // SHA-1 is only Plex's file naming convention, never an authorization check.
    static func agent(_ type:String)->String? {
        switch type {
        case "movie":return "metadata://posters/tv.plex.agents.movie_"
        case "show":return "metadata://posters/tv.plex.agents.series_"
        default:return nil
        }
    }
    static func storedKey(_ url:String,type:String)->String? {
        guard let prefix=agent(type),Discover.artwork(url,wide:false) != nil else{return nil}
        return prefix+Insecure.SHA1.hash(data:Data(url.utf8)).map{String(format:"%02x",$0)}.joined()
    }
    static func local(_ value:String)->Bool {
        guard value.utf8.count<=160,value.utf8.allSatisfy({$0>=33 && $0<=126}) else{return false}
        return value.range(of:"^(upload://posters/[a-fA-F0-9]{32,64}|media://[a-fA-F0-9]/[a-fA-F0-9]{31,63}[.]bundle/Contents/Thumbnails/thumb[0-9]+[.]jpg|metadata://posters/tv[.]plex[.]agents[.](movie|series)_[a-f0-9]{40})$",options:.regularExpression) != nil
    }
    static func offered(_ key:String,type:String)->Bool {
        if key.hasPrefix("metadata:") {
            guard let prefix=agent(type) else{return false}
            return key.hasPrefix(prefix) && local(key)
        }
        return local(key) || Discover.artwork(key,wide:false) != nil
    }
    static func confirmed(_ chosen:String,type:String,rows:[Object])->Bool {
        guard offered(chosen,type:type) else{return false}
        let current=Set(rows.filter{$0.i("selected")==1}.map{$0.s("ratingKey")})
        guard current.count==1,let selected=current.first else{return false}
        return selected==chosen || selected==storedKey(chosen,type:type)
    }
    static func poster(_ row:Object,number:Int)->Self? {
        let key=row.s("ratingKey")
        guard local(key) || Discover.artwork(key,wide:false) != nil else{return nil}
        let provider=["tmdb":"TMDB","imdb":"IMDb","tvdb":"TheTVDB","gracenote":"Gracenote"][row.s("provider").lowercased()] ?? "Plex"
        let name=key.hasPrefix("upload:") ? "Custom poster":key.hasPrefix("media:") ? "Video frame":provider
        return Self(id:key,name:name+"  ·  "+String(number),year:"",description:"",preview:key,selected:row.i("selected")==1)
    }
    static func match(_ row:Object,current:String)->Self? {
        let guid=row.s("guid"),name=row.s("name"),year=row.s("year")
        guard row.s("type")=="movie",guid.hasPrefix("plex://movie/"),Discover.valid(String(guid.dropFirst(13))),
              !name.isEmpty,name.count<=350 else{return nil}
        return Self(id:guid,name:name,year:year.numericKey && year.count==4 ? year:"",
                    description:String(row.s("summary").prefix(520)),preview:source(row.s("thumb")) ?? "",selected:guid==current)
    }
}

struct RepairMenu:Identifiable {
    let id=UUID()
    let item:Title,kind:RepairKind,query:String,options:[RepairOption]
    var cursor=0,confirming=false,apply=false
    var previousCursor=0
    var visibleCursor:Int {search ? previousCursor:cursor}
    var option:RepairOption? {options.indices.contains(cursor) ? options[cursor]:nil}
    var search:Bool {kind == .match && cursor==options.count}
    var selection:String {
        if confirming {return (apply ? "Apply to Plex":"Cancel")+", "+(option?.label ?? "")+", Changes this library for everyone"}
        if search {return "Search for a different title"}
        guard let option else{return "No posters available"}
        return option.label+(option.selected ? ", Current":"")+", "+option.description
    }
    mutating func move(_ d:Direction) {
        if confirming {
            if d == .left || d == .up {apply=false}
            if d == .right || d == .down {apply=true}
            return
        }
        if search {if d == .up || d == .left {cursor=previousCursor};return}
        if d == .right && cursor+1<options.count {cursor+=1}
        if d == .left && cursor>0 {cursor-=1}
        if d == .down && kind == .match {previousCursor=cursor;cursor=options.count}
    }
    mutating func cancelConfirmation(){confirming=false;apply=false}
}

struct LibraryRepair {
    let api:PlexAPI
    static func supports(_ t:Title,kind:RepairKind)->Bool {
        t.id.numericKey && (t.type=="movie" || (t.type=="show" && kind == .poster))
    }
    static func path(_ t:Title)->String {"/library/metadata/"+t.id}
    // An unmatched item can have no Plex GUID. Bind the confirmation to the
    // server's creation timestamp or to the same set of file parts instead.
    static func sameFile(_ t:Title,_ latest:Title)->Bool {
        guard t.id==latest.id,t.type==latest.type,t.library==latest.library,
              t.serverAddedAt.isEmpty || t.serverAddedAt==latest.serverAddedAt else{return false}
        let original=Set(t.editions.map{$0.part})
        return original.isEmpty || original==Set(latest.editions.map{$0.part})
    }
    static func sameItem(_ t:Title,_ latest:Title,opening:Bool)->Bool {
        if !opening && !sameFile(t,latest) {return false}
        guard t.id==latest.id,t.type==latest.type,
              t.library==latest.library || (opening && t.library.isEmpty) else{return false}
        if !t.serverAddedAt.isEmpty && t.serverAddedAt != latest.serverAddedAt {return false}
        if !t.guid.isEmpty {return t.guid==latest.guid}
        guard t.name==latest.name,t.year.isEmpty || t.year==latest.year,
              latest.library.numericKey,opening || latest.guid.isEmpty else{return false}
        let parts=Set(latest.editions.map{$0.part}),expected=Set(t.editions.map{$0.part})
        if !expected.isEmpty {return parts==expected}
        if opening && !parts.isEmpty {return true}
        return (opening || !t.serverAddedAt.isEmpty) && latest.serverAddedAt.numericKey &&
            (Int(latest.serverAddedAt) ?? 0)>0
    }
    private func verify(_ t:Title,_ kind:RepairKind,opening:Bool) async throws ->Title {
        guard api.server.viewer==nil,Self.supports(t,kind:kind) else{throw RepairIssue.denied}
        let latest=try await api.detail(t.id)
        guard Self.sameItem(t,latest,opening:opening) else{throw RepairIssue.stale}
        return latest
    }
    func menu(_ original:Title,_ kind:RepairKind,query:String?=nil,opening:Bool=true)async throws ->RepairMenu {
        let item=try await verify(original,kind,opening:opening)
        let term=String((query ?? item.name).trimmingCharacters(in:.whitespacesAndNewlines).prefix(200))
        let path=Self.path(item)
        var options=[RepairOption]()
        var seen=Set<String>()
        switch kind {
        case .poster:
            let box=try await api.container(path+"/posters")
            for row in box.many("Metadata") {
                guard RepairOption.offered(row.s("ratingKey"),type:item.type),
                      let option=RepairOption.poster(row,number:options.count+1) else{continue}
                if seen.insert(option.id).inserted {options.append(option)}
                else if option.selected,let i=options.firstIndex(where:{$0.id==option.id}),
                        let current=RepairOption.poster(row,number:i+1) {options[i]=current}
            }
        case .match:
            guard !term.isEmpty else{throw RepairIssue.invalid}
            // Search without a year. The wrong date can be part of the bad match.
            let params=["title":term,"manual":"1","agent":"tv.plex.agents.movie","language":"en"]
            let box=try await api.container(path+"/matches",params)
            for row in box.many("SearchResult") {
                if let option=RepairOption.match(row,current:item.guid),seen.insert(option.id).inserted {options.append(option)}
            }
        }
        var menu=RepairMenu(item:item,kind:kind,query:term,options:options)
        if kind == .poster {menu.cursor=options.firstIndex(where:{$0.selected}) ?? 0}
        return menu
    }
    func preview(_ option:RepairOption,for t:Title)async throws ->Data {
        guard api.server.viewer==nil,Self.supports(t,kind:.poster) else{throw RepairIssue.denied}
        if RepairOption.local(option.preview) {
            guard RepairOption.offered(option.preview,type:t.type) else{throw RepairIssue.invalid}
            return try await api.data(Self.path(t)+"/file",["url":option.preview],headers:["Accept":"image/*"])
        }
        guard let url=Discover.artwork(option.preview,wide:false) else{throw RepairIssue.invalid}
        let (data,r)=try await PlexAPI.session.data(for:URLRequest(url:url,timeoutInterval:9))
        guard (r as? HTTPURLResponse)?.statusCode==200,r.mimeType?.hasPrefix("image/")==true else{throw RepairIssue.invalid}
        return data
    }
    func commit(_ menu:RepairMenu) async throws ->Title {
        guard menu.confirming,menu.apply,let choice=menu.option,!choice.selected else{throw RepairIssue.denied}
        // Bind the write to the same item and a freshly offered option. Never send a
        // preview URL or an arbitrary text field as the new poster.
        let list=try await self.menu(menu.item,menu.kind,query:menu.query,opening:false)
        guard let option=list.options.first(where:{$0.id==choice.id && $0.name==choice.name && $0.year==choice.year}),
              !option.selected else{throw RepairIssue.stale}
        if menu.kind == .poster {
            guard list.item.poster==menu.item.poster,
                  list.options.first(where:{$0.selected})?.id==menu.options.first(where:{$0.selected})?.id else{throw RepairIssue.stale}
        }
        let path=Self.path(list.item)
        let url:URL
        switch menu.kind {
        case .poster:url=try api.server.url(path+"/poster",["url":option.id])
        case .match:url=try api.server.url(path+"/match",["guid":option.id,"name":option.name])
        }
        try Task.checkCancellation()
        do {
            _=try await PlexAPI.fetch(url,client:api.server.client,token:api.server.token,method:"PUT",timeout:10,
                                     headers:["Cache-Control":"no-store"],connection:api.local)
        }catch PlexProblem.login {throw RepairIssue.denied}
        catch {throw RepairIssue.unknown}
        for wait:UInt64 in [200,450,900,1500,2300,3300] {
            try await Task.sleep(nanoseconds:wait*1_000_000)
            if menu.kind == .poster {
                // Selection and artwork can become visible on different requests.
                guard let results=try? await api.container(path+"/posters"),
                      RepairOption.confirmed(option.id,type:list.item.type,rows:results.many("Metadata"))
                else{continue}
            }
            guard let updated=try? await api.detail(list.item.id) else{continue}
            guard Self.sameFile(list.item,updated) else{throw RepairIssue.stale}
            if menu.kind == .match {
                // Plex can retain an intentionally locked title after a correct match.
                if updated.guid==option.id {return updated}
            }else {
                guard Self.sameItem(list.item,updated,opening:false) else{throw RepairIssue.stale}
                guard !updated.poster.isEmpty,updated.poster != list.item.poster else{continue}
                return updated
            }
        }
        throw menu.kind == .poster ? RepairIssue.posterPending:RepairIssue.unknown
    }
}

extension Browse {
    mutating func repairTitle(_ apply:(Title)->Title) {
        if isGrid {grid(catalog.map(apply),restore:selected?.id);return}
        for i in rails.indices {rails[i].titles=rails[i].titles.map(apply)}
    }
}
