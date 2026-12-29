import Foundation

// Persist only display metadata and IDs. Fresh viewing offers are resolved on selection.
struct ListingCard:Codable {
    var key:String,kind:String,name:String,year:String,poster:String,art:String,summary:String
    init(_ t:Title){
        key=t.discoverID ?? "";kind=t.type;name=t.name;year=t.year;summary=String(t.summary.prefix(700))
        poster=Discover.artwork(t.poster,wide:false)==nil ? "":t.poster
        art=Discover.artwork(t.art,wide:true)==nil ? "":t.art
    }
    var title:Title? {
        Title.fromListing(["type":kind,"title":name,"year":year,"ratingKey":key,"guid":"plex://"+kind+"/"+key,"thumb":poster,"art":art,"summary":summary])
    }
}
struct ShelfGroup:Codable,Identifiable {
    var id=UUID().uuidString
    var name:String
    var items=[ListReference]()
    var chronological=false
    func contains(_ item:Title)->Bool {items.contains{$0.matches(item)}}
    mutating func toggle(_ item:Title) {
        if contains(item){items.removeAll{$0.matches(item)}}
        else if ListReference(item).isLocalItem {items.append(ListReference(item))}
    }
    mutating func shift(_ item:Title,_ delta:Int){
        guard let i=items.firstIndex(where:{$0.matches(item)}),items.indices.contains(i+delta) else{return}
        items.swapAt(i,i+delta);chronological=false
    }
    func arranged(_ values:[Title])->[Title] {
        let rows=items.compactMap{ref in values.first(where:ref.matches)}
        guard chronological else{return rows}
        func date(_ item:Title)->String{!item.release.isEmpty ? item.release:item.year.isEmpty ? "9999":item.year}
        return rows.sorted{date($0)<date($1)}
    }
}
struct LibraryShelves {
    static func sorted(_ rows:[Rail],layout:HomeLayout)->[Rail]{
        layout.sorted(rows.map(\.name)).filter{!layout.hidden.contains($0)}.compactMap{n in rows.first{$0.name==n}}
    }
    static func clean(_ t:Title,_ protect:Bool)->Title {
        guard protect,t.type=="episode",!t.watched else{return t}
        var hidden=t
        hidden.name="Episode "+String(max(1,t.number))
        hidden.summary="Episode details are hidden until you watch it."
        if hidden.poster==hidden.still {hidden.poster=""}
        hidden.still="";hidden.art=""
        hidden.chapters=t.chapters.enumerated().map{n,c in
            Chapter(title:"Chapter "+String(n+1),seconds:c.seconds,thumb:"")
        }
        return hidden
    }
    static func visible(_ d:SceneDetail,_ protect:Bool) ->SceneDetail{
        if !protect{return d}
        var view=d;view.title=clean(d.title,true);view.episodes=d.episodes.map{clean($0,true)}
        return view
    }
    static func nextPosters(_ screen:Browse)->[Title]{
        guard screen.rails.indices.contains(screen.row) else{return []}
        if screen.isGrid{
            let next=screen.row+1
            return screen.rails.indices.contains(next) ? Array(screen.rails[next].titles.prefix(6)):[]
        }
        let after=screen.visibleStart+6
        return Array(screen.rails[screen.row].titles.dropFirst(after).prefix(4))
    }
}
extension PlexAPI {
    func suggestions(_ title:Title) async throws->[Title]{
        guard server.viewer==nil,title.id.numericKey else{return []}
        let box=try await container("/library/metadata/"+title.id+"/related",["count":"14"])
        let rows=box.many("Hub").filter{$0.s("hubIdentifier").hasSuffix(".similar")}.flatMap{$0.many("Metadata")}
        return decoded(box,rows:rows).filter{!$0.watched && ["movie","show"].contains($0.type) && $0.id != title.id}
    }
}
