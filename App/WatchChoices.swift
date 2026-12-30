import Foundation

struct WatchChoices {
    let title:Title
    let copies:[Title]
    let offers:[Offer]
    let notice:String
    var cursor=0
    var fallback:Offer?
    var openManually:URL?
    var storeUnavailable=false
    var storeLink:URL? {storeUnavailable || openManually != nil ? nil:fallback?.service.catchUpStore}
    var catchUpHint:String? {
        guard let index=sourceIndex(cursor),offers.indices.contains(index-copies.count) else{return nil}
        let service=offers[index-copies.count].service
        guard service.isCatchUp else{return nil}
        return "Opens in "+service.label+" on this Apple TV. Sign in there if asked."
    }
    // Keep the first source selected. Insert Trailers immediately below it.
    var trailerIndex:Int {min(1,copies.count+offers.count)}
    var listIndex:Int? {title.online ? trailerIndex+1:nil}
    var count:Int {copies.count+offers.count+(title.online ? 2:1)}
    func sourceIndex(_ row:Int)->Int? {
        guard (0..<count).contains(row),row != trailerIndex,row != listIndex else{return nil}
        return row>trailerIndex ? row-(title.online ? 2:1):row
    }
    var selection:String {
        if let fallback,openManually != nil {return "Open "+fallback.service.label+" to search. Back to sources"}
        if let service=fallback?.service,service.isCatchUp {
            return storeLink == nil ? "Back to sources":"View "+service.label+" in the App Store. Back to sources"
        }
        if let fallback {return "Scan for "+fallback.service.label+". Back to sources"}
        if cursor==listIndex {return "My List"}
        guard let cursor=sourceIndex(cursor) else{return "Trailers"}
        if copies.indices.contains(cursor){return "Open in Luma"}
        if offers.indices.contains(cursor-copies.count){return offers[cursor-copies.count].service.label}
        return "Back"
    }
    mutating func move(_ dir:Direction) {
        guard fallback==nil else{return}
        if dir == .up {cursor=max(0,cursor-1)}
        if dir == .down {cursor=min(max(0,count-1),cursor+1)}
    }
}
