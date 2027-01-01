import Foundation

enum Direction {case up,down,left,right}
enum PosterExcerpt {
    // Prefer a complete sentence. Only shorten inside the first sentence
    // when it won't fit on the poster, reserving room for the ellipsis.
    static func make(_ text:String,fits:@escaping (String)->Bool)->String {
        let sample=String(text.prefix(1024))
        if sample==text && fits(sample) {return sample}
        let range=sample.startIndex..<sample.endIndex
        var result=""
        sample.enumerateSubstrings(in:range,options:.bySentences){_,r,_,stop in
            let sentence=String(sample[..<r.upperBound]).trimmingCharacters(in:.whitespacesAndNewlines)
            if fits(sentence) {result=sentence}else{stop=true}
        }
        if !result.isEmpty {return result}
        sample.enumerateSubstrings(in:range,options:.byWords){_,r,_,stop in
            let excerpt=String(sample[..<r.upperBound])+"…"
            if fits(excerpt) {result=excerpt}else{stop=true}
        }
        return result.isEmpty ? sample:result
    }
}

struct Rail {
    let name:String
    var titles:[Title]
    init(_ label:String,_ items:[Title]) {name=label;titles=items}
}
// The selected shelf gets a full row of six 2:3 covers. Only the name
// of the next shelf is shown below so moving down never crops the focus.
struct HomeShelf {
    static let count=6
    static let width:CGFloat=250
    static let gap:CGFloat=32
    let name:String
    let columns:Range<Int>
    let next:String?
}
struct Browse {
    var key:String
    var heading:String
    var rails=[Rail]()
    var row=0,column=0,preferred=0
    var isGrid=false
    var columns=6
    private(set) var catalog=[Title]()
    var filter=0,sort=0
    var query=""
    var streamNotice=""
    var selected:Title? {
        guard rails.indices.contains(row),rails[row].titles.indices.contains(column) else{return nil}
        return rails[row].titles[column]
    }
    var visibleStart:Int {max(0,min(column-2,(rails.indices.contains(row) ? rails[row].titles.count:0)-HomeShelf.count))}
    var homeShelf:HomeShelf? {
        guard rails.indices.contains(row) else{return nil}
        let start=visibleStart
        return HomeShelf(name:rails[row].name,
                         columns:start..<min(start+HomeShelf.count,rails[row].titles.count),
                         next:rails.indices.contains(row+1) ? rails[row+1].name:nil)
    }
    mutating func set(_ new:[Rail],restore:String?=nil){
        let id=restore ?? selected?.id,former=rails.indices.contains(row) ? rails[row].name:""
        let selectedBeforeChange=selected != nil
        rails=new.filter{!$0.titles.isEmpty}
        let matching=rails.indices.filter{rails[$0].name==former}
        if let id {
            // Once a tile disappears, keep the same shelf and select its neighbour.
            // A repeated poster lower on Home is not the same browsing position.
            let candidates = !former.isEmpty && selectedBeforeChange ? matching : matching+Array(rails.indices)
            for r in candidates {
                if let c=rails[r].titles.firstIndex(where:{$0.id==id}){row=r;column=c;preferred=c;return}
            }
        }
        row=min(row,max(rails.count-1,0))
        column=rails.isEmpty ? 0:min(column,rails[row].titles.count-1);preferred=column
    }
    mutating func applyProgress(_ t:Title,finished:Bool) {
        if isGrid {
            var complete=catalog
            guard let n=complete.firstIndex(where:{$0.id==t.id}) else{return}
            complete[n].offset=t.offset;complete[n].watched=t.watched
            complete[n].info.completed=t.info.completed;complete[n].info.total=t.info.total
            grid(complete)
            return
        }
        var updated=rails
        for i in updated.indices {
            if finished && updated[i].name=="Continue Watching" {
                updated[i].titles.removeAll{$0.id==t.id}
            }else{
                for j in updated[i].titles.indices where updated[i].titles[j].id==t.id {
                    updated[i].titles[j].offset=t.offset
                    updated[i].titles[j].watched=t.watched
                    updated[i].titles[j].info.completed=t.info.completed
                    updated[i].titles[j].info.total=t.info.total
                }
            }
        }
        set(updated)
    }
    var alphabetic=false
    private(set) var alphabet=[(label:String,row:Int,column:Int)]()
    static func fileName(_ t:Title)->String {
        var value=t.display.trimmingCharacters(in:.whitespacesAndNewlines)
            .folding(options:[.diacriticInsensitive,.caseInsensitive],locale:Locale(identifier:"en_AU")).uppercased()
        for article in ["THE ","A ","AN "] where value.hasPrefix(article) {
            value=String(value.dropFirst(article.count));break
        }
        return value
    }
    static func initial(_ t:Title)->String {
        guard let ch=fileName(t).first,ch.isLetter else{return "#"}
        return String(ch)
    }
    var selectedLetter:String? {selected.map(Self.initial)}
    var jumps:[(label:String,row:Int,column:Int)] {
        guard isGrid else{return []}
        var seen=Set<String>(),result=[(String,Int,Int)]()
        for (r,rail) in rails.enumerated() {
            for (c,t) in rail.titles.enumerated() {
                let letter=Self.initial(t)
                if seen.insert(letter).inserted {result.append((letter,r,c))}
            }
        }
        return result.sorted{$0.0<$1.0}
    }
    mutating func jump(row r:Int,column c:Int) {
        guard rails.indices.contains(r),rails[r].titles.indices.contains(c) else{return}
        row=r;column=c;preferred=c
    }
    mutating func grid(_ list:[Title],restore:String?=nil){
        isGrid=true;catalog=list
        var all=list
        if filter==1 {all=all.filter{!$0.watched}}
        if filter==2 {all=all.filter{$0.watched}}
        if filter==3 {all=all.filter{$0.offset>0 || ($0.info.completed>0 && !$0.watched)}}
        if alphabetic && sort != 1 {
            // Group the displayed titles by the same rule used for jumps.
            all=all.map{(Self.fileName($0),$0)}.sorted{a,b in
                let l=a.0.first?.isLetter==true,r=b.0.first?.isLetter==true
                if l != r {return !l}
                return a.0.localizedStandardCompare(b.0) == .orderedAscending
            }.map{$0.1}
        }
        if sort==1 {all.sort{$0.year>$1.year}}
        if sort==2 {all.reverse()}
        set(stride(from:0,to:all.count,by:columns).map{Rail("",Array(all[$0..<min($0+columns,all.count)]))},restore:restore)
        alphabet=alphabetic && sort != 1 ? jumps:[]
    }
    enum Edge {case sidebar,toolbar,none}
    mutating func move(_ d:Direction)->Edge {
        guard !rails.isEmpty else{return d == .left ? .sidebar:.toolbar}
        switch d {
        case .left:
            if column==0{return .sidebar}
            column-=1;preferred=column
        case .right:
            column=min(rails[row].titles.count-1,column+1);preferred=column
        case .up,.down:
            if d == .up && row==0{return .toolbar}
            row=min(rails.count-1,max(0,row+(d == .down ? 1:-1)))
            column=min(preferred,rails[row].titles.count-1)
        }
        return .none
    }
}
struct Choice {
    var name:String,icon:String
    var value:String?
    var act:()->Void
    init(_ title:String,_ symbol:String="chevron.right",_ perform:@escaping ()->Void){
        name=title;icon=symbol;act=perform
    }
    init(_ title:String,_ symbol:String,value:String,_ perform:@escaping ()->Void){
        self.init(title,symbol,perform)
        self.value=value
    }
}

struct SettingsGroup {
    let name:String
    let icon:String
    let rows:Range<Int>
}

struct SheetMenu {
    // Rows keep their normal order. The group list is a shortcut, not another menu.
    var settingsBuild:String?
    var groups=[SettingsGroup]()
    var onGroups=false
    var groupIndex:Int? {groups.firstIndex{$0.rows.contains(cursor)}}
    var currentGroup:SettingsGroup? {groupIndex.map{groups[$0]}}
    mutating func addGroup(_ name:String,_ icon:String,_ choices:[Choice]) {
        guard !choices.isEmpty else{return}
        let first=items.count
        items+=choices
        groups.append(SettingsGroup(name:name,icon:icon,rows:first..<items.count))
    }
    var replacesTrail=false
    let title:String
    var items:[Choice]
    var note:String?
    var advisorPrompt:String?
    var cursor=0
    var indexTitles=[String]()
    // Matches shown as posters with a synopsis, one title for each choice.
    var titles=[Title]()
    var isPosters:Bool {!titles.isEmpty && items.count==titles.count}
    func facts(_ t:Title)->String {
        // "Also Drama" repeats the genre beside it. Keep a shared actor or director.
        let reason=t.pickReason.hasPrefix("Also ") ? "":t.pickReason
        return [t.year,t.badge,t.genres.prefix(2).joined(separator:", "),reason].filter{!$0.isEmpty}.joined(separator:"  ·  ")
    }
    static let width=7
    var isIndex:Bool {!indexTitles.isEmpty && items.count==indexTitles.count}
    mutating func move(_ d:Direction){
        if let active=groupIndex {
            if d == .left {onGroups=true;return}
            if d == .right {onGroups=false;return}
            if onGroups {
                let next=active+(d == .up ? -1:1)
                if groups.indices.contains(next) {cursor=groups[next].rows.lowerBound}
                return
            }
        }
        if isPosters {
            if d == .left {cursor=max(0,cursor-1)}
            if d == .right {cursor=min(items.count-1,cursor+1)}
            return
        }
        if isIndex {
            let width=Self.width
            switch d {
            case .left: if cursor%width>0 {cursor-=1}
            case .right: if cursor%width<width-1 && cursor+1<items.count {cursor+=1}
            case .up: if cursor>=width {cursor-=width}
            case .down: if (cursor/width+1)*width<items.count {cursor=min(items.count-1,cursor+width)}
            }
            return
        }
        if d == .up {cursor=max(0,cursor-1)}
        if d == .down {cursor=min(items.count-1,cursor+1)}
    }
}
struct SceneDetail {
    var title:Title
    var seasons=[Title](),episodes=[Title]()
    var season=0,episode=0,line=0,action=0,edition=0,setting=0
    var audio:Track?,subtitle:Track?
    var automaticSubtitles=false
    var pickedAudio=false
    var episodeAction=0
    mutating func updateEpisode(_ item:Title) {
        guard title.type=="show",item.type=="episode",item.seriesID==title.id,
              let i=episodes.firstIndex(where:{$0.id==item.id && $0.parent==item.parent}) else{return}
        if item.watched && !episodes[i].watched {
            func increment(_ t:inout Title) {
                guard t.info.total>0 else{return}
                t.info.completed=min(t.info.completed+1,t.info.total)
                t.watched=t.info.completed==t.info.total
            }
            increment(&title)
            if let n=seasons.firstIndex(where:{$0.id==item.parent}) {increment(&seasons[n])}
        }
        episodes[i]=item;episode=i;line=2;episodeAction=0
    }
    var highlightingEpisode:Bool {title.type=="show" && line>=2 && focusedEpisode != nil}
    func episodeTools(inList:Bool) -> [(String,String)] {
        guard let e=focusedEpisode else{return []}
        return [(e.watched ? "Mark unwatched":"Mark watched",e.watched ? "checkmark.circle.fill":"checkmark.circle"),
                (inList ? "In My List":"My List",inList ? "bookmark.fill":"plus"),
                ("Playback options","slider.horizontal.3"),("About episode","info.circle")]
    }
    var file:Edition? {title.editions.indices.contains(edition) ? title.editions[edition]:nil}
    var focusedEpisode:Title? {episodes.indices.contains(episode) ? episodes[episode]:nil}
    mutating func move(_ d:Direction,count:Int) {
        if title.type != "show" {
            switch d {
            case .up:line=0
            case .down:line=3
            case .left,.right:
                let step=d == .right ? 1:-1
                if line==3 {setting=max(0,min(2,setting+step))}
                else {action=max(0,min(count-1,action+step))}
            }
            return
        }
        switch d {
        case .up:line=max(0,line-1)
        case .down:
            line=min(episodes.isEmpty ? (seasons.isEmpty ? 0:1):3,line+1)
        case .left,.right:
            let change=d == .right ? 1:-1
            switch line {
            case 0:action=min(max(0,count-1),max(0,action+change))
            case 1:season=min(max(0,seasons.count-1),max(0,season+change))
            case 2:
                let next=min(max(0,episodes.count-1),max(0,episode+change))
                if next != episode {episodeAction=0;episode=next}
            default:episodeAction=max(0,min(episodeTools(inList:false).count-1,episodeAction+change))
            }
        }
    }
}
enum DisplayTime {
    static func format(_ value:Double)->String{
        let n=Int(max(0,min(value.isFinite ? value:0,315360000)))
        return n>=3600 ? String(format:"%d:%02d:%02d",n/3600,n%3600/60,n%60):String(format:"%d:%02d",n/60,n%60)
    }
}

struct FolderTab {
    let key:String,label:String
    static func group(_ type:String)->String {"library."+type}
    static func title(_ type:String)->String {type=="movie" ? "Movies":"TV Shows"}
    static func tabs(_ type:String,in sections:[Section])->[FolderTab] {
        let heading=title(type)
        let sources=sections.filter{$0.type==type}
        guard !sources.isEmpty else{return []}
        let names=sources.map{section -> String in
            let title=section.title.trimmingCharacters(in:.whitespacesAndNewlines)
            if title.caseInsensitiveCompare(heading) == .orderedSame {return "Main"}
            if title.lowercased().hasPrefix(heading.lowercased()+" ") {
                let short=title.dropFirst(heading.count).trimmingCharacters(in:CharacterSet(charactersIn:" -–—·:"))
                if !short.isEmpty{return short}
            }
            return title.isEmpty ? "Library "+section.id:title
        }
        var tabs=[FolderTab(key:group(type),label:"All")]
        for (section,name) in zip(sources,names) {
            let ambiguous=names.filter{$0.caseInsensitiveCompare(name) == .orderedSame}.count>1 || ["all","recommended"].contains(name.lowercased())
            tabs.append(FolderTab(key:section.id,label:ambiguous ? name+" · "+section.id:name))
        }
        return tabs
    }
}


// Store identifiers only. The live catalogue remains the source of available
// pages, including the restricted profile's smaller set of destinations.
typealias SidebarItem = (id:String,label:String,icon:String)
struct SidebarLayout:Codable,Equatable {
    var order=[String]()
    var hidden=Set<String>()

    func arranged(_ available:[SidebarItem], includeHidden:Bool=false)->[SidebarItem] {
        var seen=Set<String>()
        let byID=Dictionary(uniqueKeysWithValues:available.map{($0.id,$0)})
        return (order+available.map(\.id)).compactMap { id in
            guard seen.insert(id).inserted,includeHidden || id=="home" || !hidden.contains(id) else{return nil}
            return byID[id]
        }
    }
}

struct SidebarEditor {
    let defaults:[SidebarItem]
    let origin:String
    private(set) var rows:[SidebarItem]
    private(set) var cursor:Int
    private(set) var hidden:Set<String>
    private(set) var pickup:Int?
    private(set) var confirming=false
    private var original:SidebarLayout
    private var reset=false
    var selected:SidebarItem? {rows.indices.contains(cursor) ? rows[cursor]:nil}
    var moving:Bool {pickup != nil}
    var canHide:Bool {selected != nil && selected?.id != "home"}
    var selectionHidden:Bool {selected.map{hidden.contains($0.id)} ?? false}

    init(_ layout:SidebarLayout,available:[SidebarItem],focus:String) {
        original=layout;defaults=available;origin=focus
        rows=layout.arranged(available,includeHidden:true)
        cursor=rows.firstIndex{$0.id==focus} ?? 0
        hidden=layout.hidden.subtracting(["home","settings"])
    }
    var result:SidebarLayout {
        let ids=rows.map(\.id)
        if reset && ids==defaults.map(\.id) && hidden.isEmpty {return SidebarLayout()}
        // A temporarily unavailable library should keep its place.
        let current=Set(ids)
        var ordered=ids.makeIterator(), seen=Set<String>()
        var result=[String]()
        for id in (reset ? []:original.order) where seen.insert(id).inserted {
            if current.contains(id) {
                if let next=ordered.next() {result.append(next)}
            } else {result.append(id)}
        }
        result.append(contentsOf:ordered)
        return SidebarLayout(order:result,hidden:hidden)
    }
    mutating func move(_ direction:Direction) {
        guard direction == .up || direction == .down else{return}
        confirming=false
        let next=min(max(0,cursor+(direction == .up ? -1:1)),moving ? rows.count-1:rows.count)
        if moving {rows.swapAt(cursor,next)}
        cursor=next
    }
    mutating func press(quick:Bool) {
        if quick {
            guard !moving,canHide,let item=selected else{return}
            if !hidden.insert(item.id).inserted {hidden.remove(item.id)}
        } else if selected != nil {
            pickup=moving ? nil:cursor
        } else if !confirming {
            confirming=true
        } else {
            confirming=false;reset=true;hidden=[];rows=defaults;cursor=0
        }
    }
    mutating func finish()->Bool {
        if let from=pickup {
            let item=rows.remove(at:cursor)
            rows.insert(item,at:from);cursor=from;pickup=nil
            return false
        }
        if confirming {confirming=false;return false}
        return true
    }
    var announcement:String {
        guard let item=selected else{return confirming ? "Select to confirm reset. Back to cancel.":"Restore defaults"}
        if moving {return "Moving \(item.label), position \(cursor+1) of \(rows.count). Up or down to move. Select to place. Back to cancel."}
        let action=canHide ? (selectionHidden ? "Hidden. Play Pause to show.":"Visible. Play Pause to hide."):"Always visible."
        return "\(item.label). \(action) Select to move. Back to save."
    }
}
