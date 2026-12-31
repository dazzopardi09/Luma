import Foundation

// A request is data, never a command. Only the viewer's selected service
// can trigger a Discover lookup. Free text never becomes a network query.
enum AskMood:String,CaseIterable {
    case funny="Something funny", tense="A thriller", mystery="A mystery", action="Action",
         romance="Romance", science="Sci-fi", trueStory="A documentary", drama="Drama",
         horror="Something scary", any="Surprise me"
    var tags:[String] {
        switch self {
        case .funny:return ["comedy","stand-up comedy","stand up comedy","sitcom"]
        case .tense:return ["thriller","suspense"]
        case .mystery:return ["mystery","crime"]
        case .action:return ["action","action & adventure"]
        case .romance:return ["romance","romantic comedy"]
        case .science:return ["science fiction","sci-fi","sci-fi & fantasy","sci fi"]
        case .trueStory:return ["documentary","docuseries"]
        case .drama:return ["drama"]
        case .horror:return ["horror"]
        case .any:return []
        }
    }
    var terms:[String] {
        switch self {
        case .funny:return tags+["funny","comedies","laugh","light hearted","lighthearted"]
        case .tense:return tags+["tense","thrillers","suspenseful","gripping"]
        case .mystery:return tags+["detective","whodunit","mysteries"]
        case .action:return tags+["explosions"]
        case .romance:return tags+["romantic","love story","rom com"]
        case .science:return tags+["scifi","space"]
        case .trueStory:return tags+["documentaries","doco","docos"]
        case .drama:return tags+["dramatic","dramas"]
        case .horror:return tags+["scary","spooky"]
        case .any:return ["anything","surprise","recommend","something to watch","what should i watch"]
        }
    }
}
enum AskSeen:String,CaseIterable {
    case fresh="Haven’t seen", either="Either is fine", again="Watch again"
}
struct AskRequest:Equatable {
    var mood=AskMood.funny
    var minutes:Int?
    var seen=AskSeen.fresh
    var kind:String?
    var service:Service?
    var like:String?
    // Canonical moods only. Neither dictation nor the text of a reference
    // title belongs in the plan prompt.
    var psychological=false
    var moodLabel:String {psychological ? "Psychological thriller":mood.rawValue}
    var source:String {service?.label ?? "Plex"}
    var typeLabel:String {kind=="movie" ? "Films only":kind=="show" ? "TV series only":"Films and TV series"}
    var timeLabel:String {minutes.map{"Under \($0) min"} ?? "Any length"}
    var summary:String {
        [like.map{"Like “"+String($0.prefix(36))+"”"} ?? moodLabel,
         kind=="movie" ? "Films":kind=="show" ? "TV shows":"",
         timeLabel,seen.rawValue,source].filter{!$0.isEmpty}.joined(separator:"  ·  ")
    }
    static func normal(_ text:String)->String {
        text.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:Locale(identifier:"en_AU"))
            .filter{$0 != "'" && $0 != "’"}.split{!$0.isLetter && !$0.isNumber}.joined(separator:" ")
    }
    enum Problem:Error {
        case unclear,service,complex
        var message:String {
            switch self {
            case .unclear:return "Try “a funny film under 90 minutes” or “something like Tehran”."
            case .service:return "Choose one service you’ve enabled in Streaming, or use Plex."
            case .complex:return "Try one mood and an optional time limit, or use the buttons."
            }
        }
    }
    // Small, bounded English grammar. Unknown requests stay in the field.
    static func parse(_ text:String,source:Service?,services:[Service]) throws ->Self {
        guard text.count<=240 else{throw Problem.complex}
        var s=normal(text)
        guard !s.isEmpty else{throw Problem.unclear}
        var q=Self(mood:.any,service:source)
        func has(_ phrase:String)->Bool {(" "+s+" ").contains(" "+phrase+" ")}
        // "I'd like a comedy" and "I feel like a comedy" express a mood.
        for phrase in ["id like ","i would like ","feel like ","feeling like "] {
            s=s.replacingOccurrences(of:phrase,with:" ")
        }
        if let pivot=s.range(of:#"\b(like|similar to) "#,options:.regularExpression) {
            let name=String(s[pivot.upperBound...])
            guard !name.isEmpty else{throw Problem.unclear}
            q.like=name
            s=String(s[..<pivot.lowerBound])
        }
        if let pivot=s.range(of:#"\bon "#,options:.regularExpression) {
            let name=String(s[pivot.upperBound...])
            let aliases:[String:Service]=["prime":.prime,"prime video":.prime,"paramount plus":.paramount,"max":.max,"9 now":.nine,"ten":.ten]
            let service=aliases[name] ?? Service.allCases.first{normal($0.label)==name}
            if name=="plex" {q.service=nil}
            else if let service,services.contains(service) {q.service=service}
            else {throw Problem.service}
            s=String(s[..<pivot.lowerBound])
        }
        let film=["movie","movies","film","films"].contains(where:has)
        let series=["series","shows","tv show","a show","sitcom"].contains(where:has)
        guard !(film && series) else{throw Problem.complex}
        q.kind=film ? "movie":series ? "show":nil
        let fresh=["havent seen","have not seen","havent watched","not seen","unwatched","never seen","never watched","new to me"].contains(where:has)
        if !fresh && ["again","rewatch","seen before","already watched","already seen"].contains(where:has) {q.seen = .again}
        if has("either") || has("including watched") {q.seen = .either}
        for word in ["havent seen","havent watched","have not seen","not seen","no longer than"] {
            s=s.replacingOccurrences(of:word,with:" ")
        }
        if ["not","no","except","without","avoid","over","longer than","at least","dont","isnt"].contains(where:has) {throw Problem.complex}
        for (word,value) in [("an hour and a half","90 minutes"),("one and a half hours","90 minutes"),("half an hour","30 minutes"),("an hour","60 minutes"),("one hour","60 minutes"),("two hours","120 minutes"),("ninety","90"),("sixty","60"),("forty five","45"),("thirty","30")] {
            s=s.replacingOccurrences(of:word,with:value)
        }
        let pattern=#"\b([0-9]{1,3}) *(minutes?|mins?|hours?|hrs?)\b"#
        let ranges=try NSRegularExpression(pattern:pattern).matches(in:s,range:NSRange(s.startIndex...,in:s))
        if let range=ranges.first,let number=Range(range.range(at:1),in:s),let unit=Range(range.range(at:2),in:s),let amount=Int(s[number]) {
            let length=amount*(s[unit].first=="h" ? 60:1)
            guard ranges.count==1,(1...600).contains(length) else{throw Problem.complex}
            q.minutes=length
        }else if ["under","minutes","mins","hour","hours","less than"].contains(where:has) {throw Problem.complex}
        let moods=AskMood.allCases.filter{$0 != .any && $0.terms.contains(where:has)}
        guard moods.count<=1 else{throw Problem.complex}
        if let first=moods.first {q.mood=first}
        if q.mood == .tense,has("psychological") {q.psychological=true}
        guard !moods.isEmpty || q.like != nil || q.kind != nil || q.minutes != nil ||
                fresh || q.seen != .fresh || AskMood.any.terms.contains(where:has) else{throw Problem.unclear}
        return q
    }
}

struct AskPicks {
    var titles=[Title]()
    var note=""
    var genres=[String]()
    var seedName:String?
    var advisorPrompt:String? {
        PickResult(titles:titles,summary:genres).advisorPrompt
    }
}
// Home uses the same ranked Plex candidates as Ask Luma. A directional
// press only changes focus. Keep the account identifier, never its tokens.
struct HomePicker {
    static let moods:[AskMood]=[.any]+AskMood.allCases.filter{$0 != .any}
    let provider:PickProvider?
    var cursor=1 // 0 is Home options, 1 starts at Surprise me.
    var words=""
    var hasWords:Bool {!words.isEmpty}
    func request(_ services:[Service])throws->AskRequest {
        if hasWords {return try AskRequest.parse(words,source:nil,services:services)}
        guard let mood else{throw AskRequest.Problem.unclear}
        return AskRequest(mood:mood)
    }
    func preview(_ services:[Service])->String {
        do {return try request(services).summary}
        catch {return (error as? AskRequest.Problem)?.message ?? AskRequest.Problem.unclear.message}
    }
    var mood:AskMood? {cursor==0 ? nil:Self.moods[cursor-1]}
    var visible:Range<Int> {
        let start=min(max(1,cursor-2),Self.moods.count-4)
        return start..<(start+5)
    }
    var hint:String {
        if case .claude=provider,mood != nil || hasWords {
            return "OK asks Claude using API credits. Sends mood, genres and up to 8 titles with years and formats. Charges may apply."
        }
        if hasWords {
            return provider==nil ? "OK finds picks. Up edits your words. Back clears them." :
                "OK asks ChatGPT with your mood, favourite genres and up to 8 titles, years and formats. Back clears your words."
        }
        if mood==nil {return "OK opens Home options. Right returns to Ask Luma."}
        if provider==nil {return "OK finds unwatched titles in Plex. Left or Right changes the mood."}
        return "OK asks ChatGPT using your plan, mood, favourite genres and up to 8 Plex titles with years and formats."
    }
    mutating func move(_ direction:Direction){
        if direction == .left {cursor=max(0,cursor-1)}
        if direction == .right {cursor=min(Self.moods.count,cursor+1)}
    }
}

struct AskJourney {
    enum Step {case mood,time,seen,source,results}
    static let lengths:[Int?]=[90,60,120,nil]
    static let describe=AskMood.allCases.count
    static let source=describe+1
    var step=Step.mood
    var request=AskRequest()
    var cursor=0
    var answer=AskPicks()
    var lastProvider:PickProvider?
    static let window=6
    static let limit=24
    var firstVisible:Int {max(0,min(cursor-3,answer.titles.count-Self.window))}
    var words=""
    var fromText=false
    var fromHome=false
    var summary:String {
        var display=request
        if let label=answer.seedName {display.like=label}
        return display.summary
    }
    static func label(_ item:Title)->String {
        if !item.year.isEmpty,item.name.hasSuffix(" ("+item.year+")") {
            return String(item.name.dropLast(item.year.count+3))
        }
        return item.name
    }
    var selected:Title? {answer.titles.indices.contains(cursor) ? answer.titles[cursor]:nil}
    var visible:[Title] {Array(answer.titles.dropFirst(firstVisible).prefix(Self.window))}
    mutating func remove(_ item:Title) {
        let ids=PickPreferences.identities(item)
        answer.titles.removeAll{!ids.isDisjoint(with:PickPreferences.identities($0))}
        cursor=max(0,min(cursor,answer.titles.count-1))
    }
    func filterOffers(_ rows:[Offer],enabled:[Service])->[Offer] {
        rows.filter{enabled.contains($0.service) && (request.service==nil || request.service==$0.service)}
    }
    var heading:String {
        switch step {
        case .mood:return "What are you in the mood for?"
        case .time:return "How much time have you got?"
        case .seen:return "Something new or familiar?"
        case .source:return "Where do you want to watch?"
        case .results:return answer.titles.isEmpty ? "No matches this time":"Your picks"
        }
    }
    func options(_ services:[Service])->[String] {
        switch step {
        case .mood:return AskMood.allCases.map(\.rawValue)+["Use your own words","Look in  ·  "+request.source]
        case .time:
            let times=Self.lengths.map{limit in limit.map{"Under \($0) minutes"} ?? "Any length"}
            let films=request.kind=="movie" ? "Films only  ·  Selected":"Films only"
            let series=request.kind=="show" ? "TV series only  ·  Selected":"TV series only"
            return times+[films,series]
        case .seen:return AskSeen.allCases.map(\.rawValue)
        case .source:return ["Plex"]+services.map(\.label)
        case .results:
            if answer.titles.isEmpty {return ["Change my choices"]}
            return answer.titles.map{[$0.name,$0.pickReason,request.source,"Right for options"].joined(separator:", ")}
        }
    }
    mutating func move(_ dir:Direction,services:[Service]) {
        let count=options(services).count
        let width=step == .mood || step == .time || step == .source ? 2:1
        switch dir {
        case .up:if cursor>=width {cursor-=width}
        case .down:if cursor/width<(count-1)/width {cursor=min(cursor+width,count-1)}
        case .left:if cursor%width>0 {cursor-=1}
        case .right:if cursor%width<width-1 && cursor+1<count {cursor+=1}
        }
    }
    mutating func back()->Bool {
        switch step {
        case .mood:return false
        case .source:step = .mood;cursor=Self.source
        case .time:step = .mood;cursor=AskMood.allCases.firstIndex(of:request.mood) ?? 0
        case .seen:step = .time;cursor=Self.lengths.firstIndex(of:request.minutes) ?? 0
        case .results:
            if fromText {step = .mood;cursor=Self.describe}
            else {step = .seen;cursor=AskSeen.allCases.firstIndex(of:request.seen) ?? 0}
            answer=AskPicks();lastProvider=nil
        }
        return true
    }
}

// Compare the reference synopsis with the viewer's own catalogue. Rare
// overlapping words carry more weight than common words. Never quote a
// matched plot point back to the viewer (it might give away the ending).
private struct StoryMatch {
    let topics:[(String,Set<String>)] = [
        ("Espionage",["spy","spies","espionage","undercover","counterintelligence","intelligence","mossad","mi5","mi6","cia","operative","operatives","infiltrate","infiltrates"]),
        ("Investigations",["detective","detectives","investigator","investigation","investigates","homicide","forensic"]),
        ("Politics",["politics","politician","political","diplomat","election","president","senator"]),
        ("Space exploration",["spaceship","spacecraft","astronaut","astronauts","planet","galaxy","interstellar"]),
        ("Heists",["heist","robbery","robbers","robber","thieves"]),
        ("Survival",["stranded","survive","survival","survivors","shipwrecked"])
    ]
    let terms:Set<String>
    let count:Int
    var frequency=[String:Int]()
    static func words(_ t:Title)->Set<String> {
        Set(AskRequest.normal(String(t.summary.prefix(900))).split(separator:" ").filter{$0.count>=3}.map(String.init))
    }
    init(_ seed:Title,_ items:[Title]) {
        terms=Self.words(seed)
        count=items.count
        for item in items {
            for token in terms.intersection(Self.words(item)) {frequency[token,default:0]+=1}
        }
    }
    func compare(_ item:Title)->(score:Double,reason:String) {
        let words=Self.words(item)
        let topic=topics.first{!terms.isDisjoint(with:$0.1) && !words.isDisjoint(with:$0.1)}
        var strength=0.0
        for token in terms.intersection(words) where token.count>4 {
            let rarity=log(Double(count+1)/Double(1+frequency[token,default:0]))
            strength+=min(2.5,max(0,rarity-2))
        }
        if let topic {return (12+min(4,strength),topic.0+" in both stories")}
        return (min(5,strength),strength>=3 ? "Similar story":"")
    }
}

// Use the same account-scoped evidence as Recommended, but apply the request
// before trimming the list. A first-time viewer can still get genre matches.
struct AskLibrary {
    var local:[Title]
    var progress:[Title]
    var prefs:PickPreferences
    var history:ViewingHistory
    var profile:PickProfile?
    var listings=[Title]()
    var incomplete=false

    // A thinner detail response must never erase evidence from a shelf.
    static func enriched(_ original:Title,with details:Title)->Title {
        guard original.online,details.guid==original.guid,details.id==original.id else{return original}
        var result=details
        result.providerIDs=Array(Set(original.providerIDs+details.providerIDs)).sorted()
        if result.genres.isEmpty {result.genres=original.genres}
        if result.duration<=0 {result.duration=original.duration}
        if result.poster.isEmpty {result.poster=original.poster}
        return result
    }

    func rank(_ q:AskRequest,now:Double=Date().timeIntervalSince1970)->AskPicks {
        let pool=local.filter{Picks.eligible($0) && !prefs.ignored.contains($0.library) && profile?.excluded.contains($0.library) != true}
        let active=Set(progress.map{$0.type=="episode" ? $0.seriesID:$0.id})
        var touched=Set<String>(),finished=Set<String>(),hidden=prefs.hidden
        var signals=[String:Double](),counts=[String:Int](),rated=[Int:Int]()
        for t in pool where t.ratedAt>0 {rated[t.ratedAt,default:0]+=1}
        func keys(_ t:Title)->Set<String> {Set(ViewingHistory.keys(t)+[Picks.id(t)])}
        func learn(_ key:String,_ value:Double) {
            guard value != 0 else{return}
            signals[key,default:0]+=value
            counts[key,default:0]+=1
        }
        for item in pool {
            let ids=keys(item)
            if item.watched {finished.formUnion(ids)}
            if item.watched || item.offset>0 || item.info.completed>0 || active.contains(item.id) {touched.formUnion(ids)}
            if !prefs.hidden.isDisjoint(with:ids) {hidden.formUnion(ids);continue}
            let evidence=profile?.verified(item) ?? Picks.evidence(item,counts:rated,now:now)
            let strength=prefs.preferred.contains(Picks.id(item)) ? 2.4:evidence
            if strength != 0 {
                for feature in Picks.features(item) {learn(feature.key,strength)}
            }
        }
        for event in history.entries+prefs.streaming.values.sorted(by:{$0.keys.lexicographicallyPrecedes($1.keys)}) {
            if touched.isDisjoint(with:event.keys) && !Picks.family(event.genres) {
                for genre in event.genres {learn("g"+genre.lowercased(),event.strength)}
            }
            touched.formUnion(event.keys)
            if event.finished {finished.formUnion(event.keys)}
        }
        let seed=q.like.flatMap{label in pool.first{AskRequest.normal(AskJourney.label($0))==label || AskRequest.normal($0.name)==label || AskRequest.normal($0.originalTitle)==label}}
        if q.like != nil && seed==nil {return AskPicks(note:"I couldn’t find that title in your eligible Plex libraries. Try the exact name or pick a mood.")}
        let anchor=Set(seed.map{Picks.features($0).map(\.key)} ?? [])
        if let seed {hidden.formUnion(keys(seed))}
        let adjustments=prefs.adjustments
        var scored=[(Double,Title)]()
        let kind=q.kind ?? seed?.type
        let candidates=(q.service==nil ? pool:listings).filter{kind==nil || $0.type==kind}
        let stories=seed.map{StoryMatch($0,candidates)}
        for t in candidates {
            if Task.isCancelled {return AskPicks()}
            guard !Picks.family(t.genres) else{continue}
            if let limit=q.minutes,!(t.duration>0 && t.duration<Double(limit)*60) {continue}
            let genre=t.genres.first{q.mood.tags.contains($0.lowercased())}
            guard genre != nil || q.mood == .any else{continue}
            let ids=keys(t)
            guard hidden.isDisjoint(with:ids) else{continue}
            if q.seen == .fresh && !touched.isDisjoint(with:ids) {continue}
            if q.seen == .again && finished.isDisjoint(with:ids) {continue}
            var score=0.0,top=0.0,why="",related=false
            for feature in Picks.features(t) {
                let key=feature.key
                let affinity=signals[key,default:0]/(2+Double(counts[key,default:0]))+(profile?.score(key) ?? 0)
                let shared=anchor.contains(key)
                related = related || shared
                let weight=(affinity+adjustments[key,default:0]+(shared ? 3:0))*feature.importance
                score+=weight
                if weight>top {
                    top=weight
                    if key.first=="g" {why=(shared ? "Also ":"You like ")+feature.label.lowercased()}
                    else {why=(key.first=="p" ? "With ":"Directed by ")+feature.label}
                }
            }
            let story=stories?.compare(t)
            guard seed==nil || related || (story?.score ?? 0)>=10 else{continue}
            let vote=prefs.votes.values.contains(Picks.id(t))
            if vote {score+=5;why="Your saved pick"}
            if why.isEmpty {why=genre ?? t.genres.first ?? (t.type=="show" ? "TV series":"Film")}
            if let genre,!why.lowercased().contains(genre.lowercased()){why=genre+"  ·  "+why}
            score/=sqrt(Double(max(t.genres.count,1)))
            if let story {
                score+=story.score
                if !story.reason.isEmpty {why=story.reason}
            }
            if q.psychological {
                // Plex often tags these films only as Thriller. Prefer relevant
                // descriptions locally and let the plan choose between matches.
                let words=Set(AskRequest.normal(t.summary).split(separator:" "))
                if !words.isDisjoint(with:["psychological","paranoia","gaslighting","delusion","obsession","paranoid","hallucinations","psychologist"]) {
                    score+=6
                }
            }
            var copy=t;copy.pickReason=why
            score+=(Double(t.info.rating) ?? 0)*0.02
            scored.append((score,copy))
        }
        scored.sort{$0.0==$1.0 ? $0.1.id<$1.1.id:$0.0>$1.0}
        var used=Set<String>(),titles=[Title]()
        for (_,item) in scored {
            let ids=keys(item)
            guard used.isDisjoint(with:ids) else{continue}
            used.formUnion(ids);titles.append(item)
            if titles.count==AskJourney.limit {break}
        }
        let genres=signals.keys.filter{$0.first=="g" && signals[$0,default:0]>0}
            .sorted{signals[$0]==signals[$1] ? $0<$1:signals[$0]!>signals[$1]!}
            .map{String($0.dropFirst())}.filter{$0.count<=23 && $0.allSatisfy{$0.isLetter || $0==" " || $0=="-"}}
        let note=incomplete ? "Some libraries were unavailable. Viewing history may be incomplete.":""
        return AskPicks(titles:titles,note:note,genres:Array(genres.prefix(4)),seedName:seed?.name)
    }
}

enum AskEngine {
    static func find(_ q:AskRequest,api:PlexAPI,sections:[Section],progress:[Title],prefs:PickPreferences,
                     history:ViewingHistory,services:[Service]) async throws ->AskPicks {
        guard api.server.viewer==nil else{return AskPicks()}
        let profile=prefs.useImport ? PickProfile.load(api.server):nil
        let sources=sections.filter{prefs.includes($0) && profile?.excluded.contains($0.id) != true}
        guard !sources.isEmpty || q.service != nil else{return AskPicks(note:"No eligible libraries. Check Recommendations in Settings.")}
        var library=AskLibrary(local:[],progress:progress,prefs:prefs,history:history,profile:profile)
        await withTaskGroup(of:[Title]?.self){group in
            for s in sources {
                group.addTask {
                    guard let rows=try? await api.catalog(s.id) else{return nil}
                    return rows.map{entry in var item=entry;item.library=s.id;return item}
                }
            }
            for await batch in group {
                if let batch {library.local+=batch}else{library.incomplete=true}
            }
        }
        try Task.checkCancellation()
        library.local.sort{$0.id<$1.id}
        guard let target=q.service else{return library.rank(q)}
        guard services.contains(target) else{return AskPicks(note:"Choose this service in Streaming first.")}
        let cloud=Discover(api:api)
        guard let rows=try? await cloud.shelf(target) else{return AskPicks(note:"Plex Discover couldn’t load this service. Try again or choose Plex.")}
        // Some service shelves omit the genre and runtime. Bound both the
        // number of metadata reads and the number in flight.
        library.listings=rows
        let missing=rows.indices.filter{rows[$0].genres.isEmpty || (q.minutes != nil && rows[$0].duration<=0)}.prefix(12)
        for start in stride(from:0,to:missing.count,by:4) {
            try Task.checkCancellation()
            await withTaskGroup(of:(Int,Title).self){group in
                for i in missing.dropFirst(start).prefix(4) {
                    group.addTask{(i,await cloud.metadata(rows[i]))}
                }
                for await (i,t) in group {library.listings[i]=AskLibrary.enriched(rows[i],with:t)}
            }
        }
        try Task.checkCancellation()
        var result=library.rank(q)
        let candidates=result.titles
        var available=Set<String>(),failed=false
        for start in stride(from:0,to:candidates.count,by:4) {
            try Task.checkCancellation()
            await withTaskGroup(of:(String,Bool?).self){group in
                for item in candidates.dropFirst(start).prefix(4) {
                    group.addTask {
                        let offers=try? await cloud.availability(item,preferred:[target])
                        return (item.id,offers?.contains{$0.service==target})
                    }
                }
                for await (id,ok) in group {
                    if ok==true {available.insert(id)}
                    if ok==nil {failed=true}
                }
            }
            if available.count>=12 {break}
        }
        result.titles=Array(candidates.filter{available.contains($0.id)}.prefix(12))
        if result.titles.isEmpty {result.note=failed ? "Couldn’t verify availability. Try again or choose Plex.":"No verified match in this service’s current highlights. Try a different mood or length."}
        return result
    }
}
