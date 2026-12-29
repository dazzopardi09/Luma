import Foundation

// One instance per Catalog. The service slug, rather than a tab index, survives
// edits to the selected providers. The Watchlist has its own explicit tab.
struct StreamingTabs {
    static let all="all", watchlist="watchlist", results="results"
    private(set) var services=[Service]()
    private(set) var active=all
    private(set) var loading=Set<String>()
    private(set) var failed=Set<String>()
    private(set) var generation=UUID()
    private var items=[String:[Title]]()
    private var selected=[String:String]()
    private var labels=[String:String]()
    private(set) var ready=false
    var tabs:[FolderTab] {
        var tabs=services.isEmpty ? []:[FolderTab(key:Self.all,label:"All")]
        tabs += services.map{FolderTab(key:$0.rawValue,label:$0.label)}
        tabs.append(FolderTab(key:Self.watchlist,label:"Watchlist"))
        return tabs
    }
    var index:Int {tabs.firstIndex{$0.key==active} ?? 0}
    var inFlight:Bool {
        active==Self.all ? services.contains{loading.contains($0.rawValue)}:loading.contains(active)
    }
    var notice:String {
        if active==Self.all {
            if inFlight{return "Loading services…"}
            let missing=services.filter{failed.contains($0.rawValue)}
            if missing.isEmpty{return ""}
            return missing.count==1 ? missing[0].label+" unavailable":"\(missing.count) services unavailable"
        }
        if inFlight{return "Loading…"}
        if failed.contains(active){return active==Self.watchlist ? "Watchlist unavailable":"Service unavailable"}
        return ""
    }
    var emptyMessage:String {
        if inFlight{return "Loading titles…"}
        if !notice.isEmpty{return notice+". Press Select to retry."}
        if active==Self.watchlist{return "Your Plex Watchlist is empty."}
        return "No trending titles available. Press Select for services."
    }
    func subtitle(_ t:Title)->String? {active==Self.all ? labels[t.id]:nil}
    mutating func begin(_ choices:[Service],restore:String?) {
        let retained=Set(choices.map(\.rawValue)+[Self.watchlist])
        services=choices
        generation=UUID()
        ready=true
        loading=retained
        failed=[]
        items=items.filter{retained.contains($0.key)}
        selected=selected.filter{retained.contains($0.key) || $0.key==Self.all}
        active=tabs.first{$0.key==restore}?.key ?? tabs[0].key
        combine(keepOrder:false)
    }
    mutating func remember(_ id:String?) {
        if let id {selected[active]=id}
    }
    mutating func switchTo(_ index:Int) {
        guard tabs.indices.contains(index) else{return}
        active=tabs[index].key
    }
    mutating func accept(_ titles:[Title]?,for source:Service?,keepOrder:Bool) {
        let key=source?.rawValue ?? Self.watchlist
        guard loading.remove(key) != nil else{return}
        if let titles {
            var seen=Set<String>()
            items[key]=titles.filter{seen.insert($0.id).inserted}
        }else{failed.insert(key)} // Keep a previous good response on refresh.
        if source != nil {combine(keepOrder:keepOrder || selected[Self.all] != nil)}
    }
    private mutating func combine(keepOrder:Bool) {
        let lists=services.map{items[$0.rawValue] ?? []}
        var fresh=[Title](),seen=Set<String>()
        labels=[:]
        for i in 0..<(lists.map(\.count).max() ?? 0) {
            for (n,list) in lists.enumerated() where i<list.count {
                let title=list[i]
                if seen.insert(title.id).inserted {
                    fresh.append(title);labels[title.id]=services[n].label
                }else if let first=labels[title.id],!first.contains(" +") {
                    labels[title.id]=first+" + more"
                }
            }
        }
        // Never reorder the cards under the remote when another provider replies.
        if keepOrder,let previous=items[Self.all] {
            var remaining=Dictionary(uniqueKeysWithValues:fresh.map{($0.id,$0)})
            let kept=previous.compactMap{remaining.removeValue(forKey:$0.id)}
            fresh=kept+fresh.filter{remaining[$0.id] != nil}
        }
        items[Self.all]=fresh
    }
    func page()->Browse {
        var b=Browse(key:"streaming",heading:"Streaming")
        b.grid(items[active] ?? [],restore:selected[active])
        b.streamNotice=notice
        return b
    }
}
