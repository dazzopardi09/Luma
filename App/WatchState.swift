import Foundation

enum WatchUpdateError: Error,LocalizedError {
    case stale,unconfirmed
    var errorDescription:String? {
        switch self {
        case .stale:return "This title changed in Plex. Reopen it to check the current watch status."
        case .unconfirmed:return "Plex hasn’t confirmed this change. Reopen the title before trying again."
        }
    }
}
struct WatchUpdate {
    let target:Title
    let watched:Bool
    var group:Bool {target.type=="show" || target.type=="season"}
    var label:String {
        switch target.type {
        case "episode":return target.badge+"  ·  "+target.name
        case "season":return target.name+"  ·  "+String(target.info.total)+" episodes"
        case "show":return target.name+"  ·  Entire series"
        default:return target.name
        }
    }
    func matches(_ item:Title)->Bool {
        target.id==item.id && target.type==item.type && !target.guid.isEmpty && target.guid==item.guid &&
        (target.parent.isEmpty || target.parent==item.parent) &&
        (!group || (item.info.total>0 && item.info.total==target.info.total))
    }
    func confirmed(_ item:Title)->Bool {
        guard matches(item) else{return false}
        return group ? item.info.completed==(watched ? item.info.total:0) : item.watched==watched
    }
    func includes(_ t:Title)->Bool {
        if t.id==target.id {return matches(t)}
        switch target.type {
        case "season":return t.type=="episode" && t.parent==target.id
        case "show":return (t.type=="episode" && t.seriesID==target.id) || (t.type=="season" && t.parent==target.id)
        default:return false
        }
    }
    // Preserve the selected file, tracks and fetched artwork. Apply the progress
    // actually read from the server whenever we have a refreshed item.
    func applying(_ item:Title,verified:[String:Title]) -> Title {
        var copy=item
        if let fresh=verified[item.id],fresh.type==item.type,fresh.guid==item.guid {
            copy.watched=fresh.watched
            copy.offset=fresh.offset
            copy.info.completed=fresh.info.completed
            copy.info.total=fresh.info.total
        }else if includes(item){
            copy.watched=watched;copy.offset=0
            copy.info.completed=watched ? item.info.total:0
        }
        return copy
    }
}
extension PlexAPI {
    func setWatched(_ change:WatchUpdate) async throws -> Title {
        let t=change.target
        guard t.id.numericKey,!t.guid.isEmpty,["movie","episode","show","season"].contains(t.type) else{throw PlexProblem.invalid}
        let current=try await detail(t.id)
        guard change.matches(current) else{throw WatchUpdateError.stale}
        if change.confirmed(current) {return current}
        guard current.watched==t.watched,current.info.completed==t.info.completed,
              current.offset==t.offset else{throw WatchUpdateError.stale}
        if server.viewer != nil {
            var entries=[current]
            if t.type=="season" { entries=try await children(t.id) }
            if t.type=="show" {
                entries=[]
                for season in try await children(t.id) where season.parent==t.id && season.type=="season" {
                    entries+=try await children(season.id)
                }
            }
            guard entries.count==(change.group ? current.info.total:1),
                  entries.allSatisfy({change.includes($0) && $0.playable && !$0.guid.isEmpty}) else{throw WatchUpdateError.stale}
            try Task.checkCancellation()
            var local=history
            for var e in entries {e.watched=change.watched;e.offset=0;local.save(e)}
            guard let data=local.data else{throw PlexProblem.invalid}
            UserDefaults.standard.set(data,forKey:viewerKey)
            let stored=history.apply(current)
            guard change.confirmed(stored) else{throw WatchUpdateError.unconfirmed}
            return stored
        }
        let path=change.watched ? "/:/scrobble":"/:/unscrobble"
        let url=try server.url(path,["key":t.id,"identifier":"com.plexapp.plugins.library"])
        try Task.checkCancellation()
        // One explicit update. Re-read before updating the library, never retry a write.
        do {
            _=try await Self.fetch(url,client:server.client,token:server.token,method:"PUT",timeout:7,
                                   headers:["Cache-Control":"no-store"],connection:local)
            for delay:UInt64 in [0,350_000_000,750_000_000] {
                if delay>0 {try await Task.sleep(nanoseconds:delay)}
                let updated=try await detail(t.id)
                if change.confirmed(updated) {return updated}
            }
        }catch is CancellationError {throw CancellationError()}
        catch {throw WatchUpdateError.unconfirmed}
        throw WatchUpdateError.unconfirmed
    }
}
extension Browse {
    mutating func applyWatch(_ change:WatchUpdate, verified:[String:Title], continuing:[Title]?) {
        if isGrid {
            grid(catalog.map{change.applying($0,verified:verified)})
            return
        }
        var next=rails
        for n in next.indices {
            next[n].titles=next[n].titles.map{change.applying($0,verified:verified)}
            if next[n].name=="Continue Watching" && key=="home" {
                if let continuing {next[n].titles=continuing}
                else {next[n].titles.removeAll(where:change.includes)}
            }
        }
        if key=="home",let continuing,!continuing.isEmpty,!next.contains(where:{$0.name=="Continue Watching"}) {
            next.insert(Rail("Continue Watching",continuing),at:0)
        }
        set(next)
    }
}

// A resume offset describes the current viewing. It doesn't undo an earlier finish.
enum WatchMarker:Equatable {
    case empty, complete, partial(Int,Int)

    init(_ item:Title) {
        if item.type=="show" || item.type=="season" {
            let done=item.info.completed,total=item.info.total
            guard total>0,done>0 else{self = .empty;return}
            self=done>=total ? .complete:.partial(done,total)
        }else{
            self=item.watched ? .complete:.empty
        }
    }
    func announced(_ name:String)->String {
        switch self {
        case .empty:return name
        case .complete:return name+", watched"
        case let .partial(done,total):return name+", \(done) of \(total) episodes watched"
        }
    }

    // Multiple library copies can have separate histories. Use one actual
    // copy with the most progress, never add duplicate episode counts.
    static func matches(_ copies:[Title],requested:Set<String>)->[String:WatchMarker] {
        var result=[String:WatchMarker]()
        for item in copies where item.id.numericKey && item.discoverID != nil && requested.contains(item.guid) {
            let value=WatchMarker(item)
            if value == .empty || result[item.guid] == .complete {continue}
            if case let .partial(a,b)=value,case let .partial(c,d)?=result[item.guid],
               Double(a)/Double(b)<=Double(c)/Double(d){continue}
            result[item.guid]=value
        }
        return result
    }
}
