import Foundation

struct Viewer: Codable, Equatable, Identifiable {
    var id=UUID().uuidString
    var name:String
    var libraries:Set<String>
    func allows(_ section:String)->Bool {section.numericKey && libraries.contains(section)}
}

// Secondary profiles keep a separate local ledger. Never send a child's playback
// to the linked adult account. Bind each entry to both its ratingKey and GUID.
struct LocalHistory:Codable {
    struct Record:Codable {
        var guid:String,parent:String,show:String,watched:Bool,offset:Double
        var time:Date
    }
    private var records=[String:Record]()
    init(_ data:Data?=nil){
        if let data,let ledger=try? JSONDecoder().decode(Self.self,from:data) {self=ledger}
    }
    var data:Data?{try? JSONEncoder().encode(self)}
    var pending:[String] {
        records.filter{$0.value.offset>0}.sorted{$0.value.time>$1.value.time}.prefix(25).map(\.key)
    }
    mutating func save(_ t:Title){
        guard t.playable,!t.guid.isEmpty else{return}
        records[t.id]=Record(guid:t.guid,parent:t.parent,show:t.seriesID,watched:t.watched,offset:t.offset,time:Date())
    }
    func apply(_ t:Title)->Title {
        var t=t
        if t.type=="show" || t.type=="season" {
            let count=records.values.filter{$0.watched && (t.type=="show" ? $0.show:$0.parent)==t.id}.count
            t.info.completed=min(t.info.total,count)
            t.watched=t.info.total>0 && count>=t.info.total;t.offset=0
        }else{
            let entry=records[t.id]
            t.watched=entry?.guid==t.guid && entry?.watched==true
            t.offset=entry?.guid==t.guid ? entry?.offset ?? 0:0
        }
        return t
    }
}
extension PlexAPI {
    var viewerKey:String {"plex."+server.scope+".privateHistory"}
    var history:LocalHistory {LocalHistory(UserDefaults.standard.data(forKey:viewerKey))}
    func decoded(_ box:Object,rows:[Object]?=nil)->[Title]{
        let titles=(rows ?? box.many("Metadata")).compactMap(Title.init)
        guard let who=server.viewer else{return titles}
        let ledger=history
        return titles.compactMap{ t in
            let section=t.library.isEmpty ? box.s("librarySectionID"):t.library
            guard who.allows(section) else{return nil}
            return ledger.apply(t)
        }
    }
    func highlights(_ section:String) async throws -> (fresh:[Title],picks:[Title]) {
        guard section.numericKey,server.viewer?.allows(section) != false else{throw PlexProblem.invalid}
        let response=try await container("/hubs/sections/"+section,["count":"18"])
        func titles(_ tag:String)->[Title] {
            guard let hub=response.many("Hub").first(where:{$0.s("hubIdentifier")=="movie."+tag+"."+section}) else{return []}
            return decoded(["librarySectionID":section],rows:hub.many("Metadata")).filter{$0.type=="movie" && ($0.library.isEmpty || $0.library==section)}
        }
        return (titles("recentlyreleased"),server.viewer==nil ? titles("topunwatched"):[])
    }
    func favourites(_ ids:[String]) async throws->[Title] {
        var result=[Title]()
        let ids=ids.filter(\.numericKey)
        for i in stride(from:0,to:ids.count,by:40) {
            try Task.checkCancellation()
            let keys=ids[i..<min(i+40,ids.count)]
            do { result+=decoded(try await container("/library/metadata/"+keys.joined(separator:","))) }
            catch PlexProblem.failed(404) {
                for id in keys {try Task.checkCancellation();if let item=try? await detail(id){result.append(item)}}
            }
        }
        return result
    }
}
struct HomeLayout:Codable {
    var hidden=Set<String>(),order=[String]()
    init(_ data:Data?=nil) {
        if let data,let existing=try? JSONDecoder().decode(Self.self,from:data){self=existing}
    }
    func sorted(_ names:[String])->[String] {
        order.filter{names.contains($0)}+names.filter{!order.contains($0)}
    }
    mutating func first(_ name:String){order.removeAll{$0==name};order.insert(name,at:0);hidden.remove(name)}
    mutating func toggle(_ name:String){if !hidden.insert(name).inserted {hidden.remove(name)}}
}
enum EpisodeRules {
    static func initial(_ seasons:[Title],last:String?,resume:Title?)->Int{
        if let resume,let n=seasons.firstIndex(where:{$0.id==resume.parent && $0.parent==resume.seriesID}){return n}
        if let last,let n=seasons.firstIndex(where:{$0.id==last}){return n}
        return seasons.firstIndex{$0.number>0 && !$0.watched} ?? seasons.firstIndex{$0.number>0} ?? 0
    }
    static func start(_ items:[Title],last:String?,resume:Title?)->Int{
        if let resume,let n=items.firstIndex(where:{$0.id==resume.id && $0.guid==resume.guid}){return n}
        if let n=items.firstIndex(where:{$0.offset>0 && !$0.watched}){return n}
        if let n=items.firstIndex(where:{$0.id==last && !$0.watched}){return n}
        return items.firstIndex{!$0.watched} ?? items.firstIndex{$0.id==last} ?? 0
    }
    static func nextSeason(after item:Title,in seasons:[Title])->Title?{
        guard item.type=="episode",item.seriesID.numericKey,item.seasonNumber>0 else{return nil}
        return seasons.filter{$0.type=="season" && $0.parent==item.seriesID && $0.number>item.seasonNumber && $0.info.total>0}.min{$0.number<$1.number}
    }
    static func crosses(_ current:Title,_ candidate:Title)->Bool{
        current.type=="episode" && candidate.type=="episode" && current.seriesID.numericKey &&
        current.seriesID==candidate.seriesID && current.parent != candidate.parent &&
        current.seasonNumber>0 && candidate.seasonNumber>current.seasonNumber && candidate.number>0
    }
}
struct SeriesTracks {
    let prefs:UserDefaults,scope:String
    func seriesKey(_ t:Title,_ type:Int)->String {scope+"series."+t.seriesID+"."+String(type)}
    func partKey(_ f:Edition,_ type:Int)->String {scope+(type==2 ? "audio.":"sub.")+f.part}
    func save(_ track:Track?,type:Int,item:Title,file:Edition,series:Bool){
        if series {
            guard item.type=="episode",item.seriesID.numericKey else{return}
            let key=seriesKey(item,type)
            prefs.removeObject(forKey:key+".auto")
            if let track {
                guard !track.language.isEmpty else{return}
                prefs.set([track.language,track.forced ? "forced":"full",track.commentary ? "commentary":"main",track.codec],forKey:key)
            }else{prefs.removeObject(forKey:key)}
            // An explicit series choice supersedes earlier per-episode choices.
            // An override made later belongs to the new preference generation.
            prefs.set(UUID().uuidString,forKey:key+".revision")
            prefs.removeObject(forKey:partKey(file,type))
        }else{
            let part=partKey(file,type)
            prefs.set(track?.id ?? "default",forKey:part)
            prefs.set(prefs.string(forKey:seriesKey(item,type)+".revision"),forKey:part+".revision")
        }
    }
    func choice(_ type:Int,item:Title,file:Edition)->Track? {
        let options=file.streams.filter{$0.usable && $0.type==type}
        let part=partKey(file,type)
        if let id=prefs.string(forKey:part),
           item.type != "episode" || prefs.string(forKey:part+".revision")==prefs.string(forKey:seriesKey(item,type)+".revision") {
            if id=="default"{return nil}
            if let exact=options.first(where:{$0.id==id}) {return exact}
        }
        guard item.type=="episode",item.seriesID.numericKey,let spec=prefs.stringArray(forKey:seriesKey(item,type)),spec.count==4 else{return type==2 ? policy.chooseAudio(file):nil}
        let suitable=options.filter{$0.language==spec[0] && $0.forced==(spec[1]=="forced") && $0.commentary==(spec[2]=="commentary")}
        return suitable.first{$0.codec==spec[3]} ?? suitable.first ?? (type==2 ? policy.chooseAudio(file):nil)
    }
}

struct LanguagePolicy {
    enum SubtitleMode:String,CaseIterable {
        case different="When audio differs",always="Always",off="Off"
    }
    let main:String,preferDub:Bool,mode:SubtitleMode
    init(prefs:UserDefaults,scope:String){
        main=Self.code(prefs.string(forKey:scope+"mainLanguage") ?? "") ?? "en"
        preferDub=prefs.bool(forKey:scope+"preferDub")
        mode=SubtitleMode(rawValue:prefs.string(forKey:scope+"subtitleMode") ?? "") ?? .different
    }
    static func name(_ code:String)->String {
        Locale(identifier:"en").localizedString(forLanguageCode:code) ?? code.uppercased()
    }
    static let languages:[String]={
        let codes=Locale.LanguageCode.isoLanguageCodes.map(\.identifier).filter{$0.count==2}
        return Array(Set(codes+["yue","fil"])).sorted{name($0)<name($1)}
    }()
    static let named=Dictionary(languages.map{(name($0).lowercased(),$0)},uniquingKeysWith:{a,_ in a})
    static func code(_ value:String)->String? {
        let lower=value.lowercased().trimmingCharacters(in:.whitespacesAndNewlines)
        if let result=named[lower]{return result}
        let key=String(lower.prefix{$0 != "-" && $0 != "_"})
        guard (2...3).contains(key.utf8.count),key.utf8.allSatisfy({(97...122).contains($0)}),
              !["und","mul","zxx","mis"].contains(key) else{return nil}
        if let a=["fre":"fr","ger":"de","dut":"nl","chi":"zh","cmn":"zh","gre":"el","cze":"cs","rum":"ro","wel":"cy","slo":"sk","alb":"sq","arm":"hy","per":"fa","may":"ms","baq":"eu","bur":"my","geo":"ka","ice":"is","mac":"mk","tib":"bo","cym":"cy"].first(where:{$0.key==key}) {return a.value}
        let code=Locale.LanguageCode(key)
        return code.identifier(.alpha2) ?? (code.isISOLanguage ? key:nil)
    }
    var label:String {Self.name(main)}
    func chooseAudio(_ file:Edition)->Track? {
        guard preferDub else{return nil}
        let tracks=file.streams.filter{t in
            let tags=(t.label+" "+t.extended).lowercased()
            return t.type==2 && t.usable && Self.code(t.language)==main && !t.commentary &&
                !tags.contains("audio description") && !tags.contains("descriptive audio")
        }
        return tracks.first{$0.original} ?? tracks.first{$0.primary} ?? tracks.first
    }
    func candidate(_ file:Edition)->Track? {
        guard mode != .off else{return nil}
        let matches=file.streams.filter { t in
            guard t.type==3,t.usable,!t.forced,!t.commentary,Self.code(t.language)==main else{return false}
            if t.key.isEmpty {return t.index != nil}
            return t.key.hasPrefix("/library/streams/") && ["srt","subrip","webvtt"].contains(t.codec)
        }
        func rank(_ t:Track)->Int {
            (t.hearingImpaired ? 20:0)+(t.key.isEmpty ? 0:4)+(["pgs","hdmv_pgs_subtitle","dvd_subtitle","vobsub"].contains(t.codec) ? 2:0)+(t.primary ? 0:1)
        }
        return matches.min{rank($0)<rank($1)}
    }
    func enable(_ audioCode:String)->Bool {
        guard mode != .always else{return true}
        guard mode != .off,let spoken=Self.code(audioCode) else{return false}
        return spoken != main
    }
    // Estimate only for menus. The player checks the actual demuxed stream.
    func preview(_ file:Edition,audio:Track?)->Track? {
        var best:Track?,score = -1
        for track in file.streams where track.type==2 && track.usable {
            let tags=(track.label+" "+track.extended).lowercased()
            let words=tags.components(separatedBy:CharacterSet.alphanumerics.inverted)
            let extra=track.commentary || tags.contains("audio description") || tags.contains("descriptive audio")
            let dub = !track.original && (words.contains("dub") || words.contains("dubbed"))
            let tagged=words.contains("original") && !tags.contains("not original") && !tags.contains("non-original") && !tags.contains("non original")
            var rank=extra ? 0:32
            if !dub {rank+=16}
            rank+=track.original ? 6:(tagged ? 2:0)
            if track.primary {rank+=1}
            if rank>score {score=rank;best=track}
        }
        return enable((audio ?? best)?.language ?? "") ? candidate(file):nil
    }
    func decision(file:Edition)->(Int32,String)->Bool {
        {index,detected in
            let fallback=file.streams.first{$0.type==2 && $0.index==Int(index)}?.language
            return self.enable(Self.code(detected) ?? fallback ?? "")
        }
    }
}

extension SeriesTracks {
    var policy:LanguagePolicy {LanguagePolicy(prefs:prefs,scope:scope)}
    func automatic(_ title:Title,_ file:Edition)->Bool {
        let part=partKey(file,3),series=seriesKey(title,3)
        if let override=prefs.string(forKey:part),
           title.type != "episode" || prefs.string(forKey:part+".revision")==prefs.string(forKey:series+".revision") {
            if override=="auto" {return true}
            if override=="default" || file.streams.contains(where:{$0.type==3 && $0.usable && $0.id==override}) {return false}
        }
        guard title.type=="episode",title.seriesID.numericKey else{return true}
        if prefs.stringArray(forKey:series) != nil {return choice(3,item:title,file:file)==nil}
        return prefs.string(forKey:series+".revision")==nil || prefs.bool(forKey:series+".auto")
    }
    func useAutomatic(_ title:Title,_ file:Edition,series:Bool=false) {
        let key=seriesKey(title,3)
        if series {
            save(nil,type:3,item:title,file:file,series:true)
            prefs.set(true,forKey:key+".auto")
        }else{
            let part=partKey(file,3)
            prefs.set("auto",forKey:part)
            prefs.set(prefs.string(forKey:key+".revision"),forKey:part+".revision")
        }
    }
    func load(_ d:inout SceneDetail) {
        guard let f=d.file else{return}
        d.audio=choice(2,item:d.title,file:f)
        d.pickedAudio=false
        d.automaticSubtitles=automatic(d.title,f)
        d.subtitle=d.automaticSubtitles ? policy.preview(f,audio:d.audio):choice(3,item:d.title,file:f)
    }
}
