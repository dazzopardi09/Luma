import Foundation

enum LibraryActionError:Error,LocalizedError {
    case forbidden, changed, ambiguous, shared, unconfirmed, unknownDeletion, notAllowed
    var errorDescription:String? {
        switch self {
        case .forbidden:return "Plex doesn’t allow deletion here. Check the server owner’s permissions and Allow media deletion in Plex."
        case .changed:return "The item changed in Plex. Reopen it to check the current file."
        case .ambiguous:return "Luma can’t identify a single file for this version. Check the files in Plex."
        case .shared:return "This file contains more than one episode. Luma won’t delete it."
        case .unconfirmed:return "Plex didn’t confirm removal. Refresh Continue Watching to check."
        case .unknownDeletion:return "Plex didn’t confirm the deletion. Check your library before trying again."
        case .notAllowed:return "This action isn’t available for this profile or title."
        }
    }
}

// A file path is never a command or a URL. Only the Plex server can delete
// media. Pin the selected version, part and exact file across confirmation.
struct DiskVersion:Equatable {
    let media:String,part:String,file:String,size:String,key:String,quality:String
    // Never expose a server directory on screen, including Windows drives.
    var name:String {
        let leaf=String(file.split(whereSeparator:{$0=="/" || $0=="\\"}).last ?? "")
        return leaf.count>48 ? String(leaf.prefix(21))+"…"+leaf.suffix(24):leaf
    }
    var summary:String {
        let bytes=ByteCountFormatter.string(fromByteCount:Int64(size) ?? 0,countStyle:.file)
        return [String(quality.prefix(45)),bytes].filter{!$0.isEmpty}.joined(separator:"  ·  ")
    }
    var label:String {summary+"  ·  "+name}
    var canonicalLabel:String {
        label.folding(options:[.caseInsensitive,.diacriticInsensitive,.widthInsensitive],locale:Locale(identifier:"en_AU"))
            .split(whereSeparator:{$0.isWhitespace}).joined(separator:" ")
    }
    init(_ row:Object)throws{
        let parts=row.many("Part")
        guard parts.count==1,let p=parts.first,let e=Edition(row),
              Self.valid(e.id),Self.valid(e.part),
              !p.s("file").isEmpty,!p.s("file").hasSuffix("/"),!p.s("file").hasSuffix("\\"),
              p.s("file").rangeOfCharacter(from:.controlCharacters)==nil,
              !p.s("file").contains("://"),p.i("size")>0,
              p.s("exists") != "0",p.s("accessible") != "0",p.s("deletedAt").isEmpty
        else{throw LibraryActionError.ambiguous}
        media=e.id;part=e.part;file=p.s("file");size=p.s("size");key=e.path;quality=e.quality
    }
    static func valid(_ value:String)->Bool {
        value.numericKey && !value.hasPrefix("0") && Int64(value) != nil
    }
}

struct DiskSelection {
    let title:Title,versions:[DiskVersion],scope:String
    static func eligible(_ t:Title)->Bool {
        t.playable && DiskVersion.valid(t.id) && !t.guid.isEmpty && !t.online &&
        (t.type=="movie" || (DiskVersion.valid(t.parent) && DiskVersion.valid(t.seriesID)))
    }
    static func matches(_ t:Title,_ fresh:Title)->Bool {
        eligible(t) && t.id==fresh.id && t.guid==fresh.guid && t.type==fresh.type &&
        (t.library.isEmpty || t.library==fresh.library) &&
        (t.serverAddedAt.isEmpty || t.serverAddedAt==fresh.serverAddedAt) &&
        (t.type=="movie" || (t.parent==fresh.parent && t.seriesID==fresh.seriesID &&
          t.seasonNumber==fresh.seasonNumber && t.number==fresh.number))
    }
    init(_ expected:Title,row:Object,scope:String)throws {
        guard let actual=Title(row),Self.matches(expected,actual),
              row.s("key")=="/library/metadata/"+expected.id,
              row.s("deletedAt").isEmpty,actual.name==expected.name,
              expected.mediaCount==0 || (expected.mediaCount==actual.mediaCount &&
                expected.editions.map(\.part).sorted()==actual.editions.map(\.part).sorted())
        else{throw LibraryActionError.changed}
        let options=try row.many("Media").map(DiskVersion.init)
        guard !options.isEmpty,Set(options.map(\.media)).count==options.count,
              Set(options.map(\.canonicalLabel)).count==options.count,
              Set(options.map(\.part)).count==options.count,Set(options.map(\.file)).count==options.count
        else{throw LibraryActionError.ambiguous}
        self.scope=scope;title=actual;versions=options
    }
}

extension PlexAPI {
    private func actionServer(_ target:Title,deleting:Bool) async throws {
        guard server.viewer==nil,!server.token.isEmpty,!server.id.isEmpty,DiskSelection.eligible(target)
        else{throw LibraryActionError.notAllowed}
        let root=try await container("/",headers:["Cache-Control":"no-store"])
        guard root.s("machineIdentifier")==server.id else{throw LibraryActionError.changed}
        if deleting && root.i("allowMediaDeletion") != 1 {throw LibraryActionError.forbidden}
    }

    // Continue Watching is a Plex account action. It must never issue a
    // scrobble, adjust progress, remove a bookmark or call a deletion endpoint.
    func removeFromContinueWatching(_ target:Title) async throws ->[Title] {
        try await actionServer(target,deleting:false)
        let rows=try await checkedContinue()
        guard let current=rows.first(where:{$0.id==target.id}),DiskSelection.matches(target,current),
              current.offset==target.offset else{throw LibraryActionError.changed}
        let url=try server.url("/actions/removeFromContinueWatching",["ratingKey":target.id])
        try Task.checkCancellation()
        do {
            _=try await Self.fetch(url,client:server.client,token:server.token,method:"PUT",timeout:8,
                                   headers:["Cache-Control":"no-store"],connection:local)
            for delay:UInt64 in [0,350_000_000,800_000_000] {
                if delay>0 {try await Task.sleep(nanoseconds:delay)}
                let refreshed=try await checkedContinue()
                if !refreshed.contains(where:{$0.id==target.id}) {return refreshed}
            }
        }catch is CancellationError {throw CancellationError()}
        catch {throw LibraryActionError.unconfirmed}
        throw LibraryActionError.unconfirmed
    }
    private func checkedContinue() async throws ->[Title] {
        let c=try await container("/hubs/continueWatching",["count":"25"],headers:["Cache-Control":"no-store"])
        let hubs=c.many("Hub")
        guard c["Metadata"] is [Object] || c["Hub"] is [Object] || c.s("size")=="0",
              hubs.allSatisfy({$0["Metadata"] is [Object] || $0.s("size")=="0"})
        else{throw LibraryActionError.unconfirmed}
        let rows=hubs.flatMap{$0.many("Metadata")}+c.many("Metadata")
        guard rows.allSatisfy({$0.s("ratingKey").numericKey}) else{throw LibraryActionError.unconfirmed}
        let titles=rows.compactMap(Title.init)
        guard titles.count==rows.count else{throw LibraryActionError.unconfirmed}
        return titles.filter(\.playable)
    }
    private func diskRow(_ target:Title) async throws ->Object {
        let c=try await container("/library/metadata/"+target.id,headers:["Cache-Control":"no-store"])
        guard c.many("Metadata").count==1,let row=c.many("Metadata").first else{throw LibraryActionError.changed}
        return row
    }
    func diskSelection(_ target:Title) async throws ->DiskSelection {
        do {
            try await actionServer(target,deleting:true)
            return try DiskSelection(target,row:try await diskRow(target),scope:server.scope)
        }catch PlexProblem.login {throw LibraryActionError.forbidden}
    }
    // Plex may index one video as two episodes. Never remove the shared
    // file when the user has selected only one of them.
    private func checkSiblings(_ episode:Title,_ file:DiskVersion) async throws {
        guard episode.type=="episode" else{return}
        let c=try await container("/library/metadata/"+episode.parent+"/children",["includeMedia":"1"],
            headers:["Cache-Control":"no-store","X-Plex-Container-Start":"0","X-Plex-Container-Size":"1000"])
        let rows=c.many("Metadata")
        guard rows.count<1000,c.i("totalSize")<=rows.count,c.i("size")<=rows.count,
              rows.filter({$0.s("ratingKey")==episode.id}).count==1 else{throw LibraryActionError.ambiguous}
        for row in rows {
            let media=row.many("Media")
            guard row.s("type")=="episode",row.s("parentRatingKey")==episode.parent,
                  DiskVersion.valid(row.s("ratingKey")),!media.isEmpty else{throw LibraryActionError.ambiguous}
            if row.s("ratingKey")==episode.id {continue}
            for item in media {
                guard !item.many("Part").isEmpty else{throw LibraryActionError.ambiguous}
                for p in item.many("Part") {
                    guard !p.s("file").isEmpty else{throw LibraryActionError.ambiguous}
                    if p.s("file")==file.file || p.s("id")==file.part || item.s("id")==file.media {
                        throw LibraryActionError.shared
                    }
                }
            }
        }
    }
    // Return the remaining movie/episode if another version still exists.
    // A lost reply never causes another DELETE.
    func deleteVersion(_ file:DiskVersion,from selection:DiskSelection) async throws ->Title? {
        let t=selection.title
        guard server.viewer==nil,server.scope==selection.scope,selection.versions.contains(file),
              DiskSelection.eligible(t) else{throw LibraryActionError.notAllowed}
        try await checkSiblings(t,file)
        let fresh=try await diskSelection(t)
        guard fresh.versions==selection.versions else{throw LibraryActionError.changed}
        let url=try server.url("/library/metadata/"+t.id+"/media/"+file.media)
        try Task.checkCancellation()
        do {
            _=try await Self.fetch(url,client:server.client,token:server.token,method:"DELETE",timeout:12,
                                   headers:["Cache-Control":"no-store"],connection:local)
        }catch PlexProblem.login {throw LibraryActionError.forbidden}
        catch {throw LibraryActionError.unknownDeletion}
        let expected=selection.versions.filter{$0 != file}
        for delay:UInt64 in [0,400_000_000,900_000_000] {
            if delay>0 {try await Task.sleep(nanoseconds:delay)}
            do {
                let row=try await diskRow(t)
                guard let item=Title(row),DiskSelection.matches(t,item) else{throw LibraryActionError.unknownDeletion}
                let versions=try row.many("Media").map(DiskVersion.init)
                if versions==expected,row["Media"] is [Object] {return expected.isEmpty ? nil:item}
            }catch PlexProblem.failed(404) where expected.isEmpty {return nil}
            catch {throw LibraryActionError.unknownDeletion}
        }
        throw LibraryActionError.unknownDeletion
    }
}
