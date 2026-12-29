import Foundation

extension EpisodeCheck {
    static func listChecks() throws {
        func item(_ id:Int)->Title {Title(EpisodeServer.row(id))!}
        func entry(_ id:Int)->SharedBookmark {SharedBookmark(ListReference(item(id)),cards:[])}
        var list=PersonalList(nil)
        list.toggle(item(24))
        var client=ListJournal()
        let initial=client.prepare("server",list:list,cards:[])
        precondition(initial.seed.map(\.ref.key)==["24"] && initial.batch==nil)
        let initialReply=ListReply(server:"server",items:[entry(80),entry(24)],revision:2,accepted:0)
        let merge=try client.accept(initialReply,server:"server")
        precondition(merge.map(\.ref.key)==["80","24"])
        client.change(item(24),add:false)
        let a=client.prepare("server",list:list,cards:[])
        precondition(a.seed.isEmpty && a.batch?.changes.first?.add==false)
        client.change(item(26),add:true)
        var retry=try JSONDecoder().decode(ListJournal.self,from:JSONEncoder().encode(client))
        let b=retry.prepare("server",list:list,cards:[])
        precondition(a.batch?.device==b.batch?.device && a.batch?.serial==b.batch?.serial && b.batch?.changes.map(\.key)==["24"])
        let reply=ListReply(server:"server",items:[entry(80)],revision:3,accepted:1)
        do { _=try retry.accept(reply,server:"different");fatalError("invalid server accepted") }catch{}
        precondition(retry.dirty)
        let next=try retry.accept(reply,server:"server")
        precondition(next.map(\.ref.key)==["26","80"] && retry.dirty)
        let c=retry.prepare("server",list:list,cards:[])
        precondition(c.batch?.serial==2 && c.batch?.changes.first?.entry?.ref.key=="26")
        let answer=ListReply(server:"server",items:[entry(26)],revision:5,accepted:2)
        let current=try retry.accept(answer,server:"server")
        precondition(!retry.dirty && current.map(\.ref.key)==["26"])
        let k=String(repeating:"a",count:24)
        let online=Title.fromListing(["ratingKey":k,"type":"show","title":"Stream","guid":"plex://show/"+k])!
        let card=SharedBookmark(ListReference(online),cards:[ListingCard(online)])
        precondition(card.valid && card.card?.title?.id==online.id)
        let restored=try JSONDecoder().decode(SharedBookmark.self,from:JSONEncoder().encode(card))
        precondition(restored.valid && restored.ref.isOnlineItem)
        print("PASS initial list union, queued offline edits, durable lost-reply retry, server separation, independent edits and streaming bookmark")
    }
}
