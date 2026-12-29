import Foundation

enum CinemaAudio: String {
    case trueHD = "Dolby TrueHD"
    case atmos = "TrueHD Atmos"
    case master = "DTS-HD MA"
    case dtsX = "DTS:X"

    init?(track: Track) {
        let tags = (track.profile + " " + track.extended).lowercased()
        switch track.codec {
        case "truehd":
            self = tags.contains("atmos") ? .atmos : .trueHD
        case "dca", "dts":
            if tags.contains("dts:x") || tags.contains("dts-x") { self = .dtsX }
            else if track.profile == "ma" || tags.contains("dts-hd master audio") ||
                        tags.contains("dts-hd ma") { self = .master }
            else { return nil }
        default: return nil
        }
    }
}

// Companion does not promise to honor every stream override. Only hand over
// unambiguous items that already match this Plex user's selections.
struct HandoffPlan {
    let key: String, media: String, part: String, sound: String, captions: String?
    let offset: Int, format: CinemaAudio, codec: String

    init?(_ detail: SceneDetail, at seconds: Double) {
        let title = detail.title
        guard (title.type == "movie" || (title.type=="episode" && title.seriesID.numericKey)), title.id.numericKey, title.mediaCount == 1, let file = detail.file, file.id.numericKey,
              seconds.isFinite, seconds >= 0, seconds < title.duration,
              seconds < Double(Int32.max) / 1000 else { return nil }
        let tracks = file.streams.filter { $0.type == 2 }
        let picked = tracks.filter(\.selected)
        guard picked.count == 1, let audio = picked.first, audio.usable, audio.id.numericKey,
              let format = CinemaAudio(track: audio) else { return nil }
        if let explicit = detail.audio {
            guard explicit.id == audio.id else { return nil }
        } else {
            // A default track alone says nothing about the original language.
            guard audio.original, tracks.filter(\.original).count == 1 else { return nil }
            // Defer to the full container reader for multilingual or uncertain titles.
            guard tracks.count == 1 || (audio.primary && !audio.language.isEmpty &&
                !["und","mul","zxx","mis"].contains(audio.language) &&
                tracks.allSatisfy({ $0.language == audio.language }) &&
                tracks.filter(\.primary).count == 1) else { return nil }
            let label = audio.label.lowercased()
            guard !["commentary","descriptive","audio description","dub"].contains(where: label.contains) else { return nil }
        }
        let selectedSubs = file.streams.filter { $0.type == 3 && $0.selected }.map(\.id)
        guard selectedSubs == (detail.subtitle.map { [$0.id] } ?? []),
              selectedSubs.allSatisfy(\.numericKey) else { return nil }
        key = title.id; media = file.id; part = file.part; sound = audio.id
        codec = audio.codec; captions = detail.subtitle?.id; self.format = format
        offset = Int((seconds * 1000).rounded())
    }

    static func suggestion(_ d: SceneDetail, at seconds: Double) -> Track? {
        guard d.audio == nil, let file=d.file else { return nil }
        let tracks=file.streams.filter { $0.type == 2 }
        guard let track=tracks.first(where: \.selected), !track.original,
              !tracks.contains(where: \.original), !["","und","mul","mis","zxx"].contains(track.language),
              tracks.allSatisfy({ $0.language == track.language }),
              !["commentary","descriptive","audio description","dub"].contains(where:track.label.lowercased().contains)
        else {return nil}
        var chosen=d
        chosen.audio=track
        return Self(chosen,at:seconds) == nil ? nil : track
    }

    func matches(_ item: Object) -> Bool {
        guard item.s("ratingKey") == key,
              item.many("Media").count == 1, let version = item.many("Media").first,
              version.s("id") == media, version.many("Part").count == 1,
              let file = version.many("Part").first, file.s("id") == part,
              file.s("decision").lowercased() == "directplay", item["TranscodeSession"] == nil
        else { return false }
        let streams = file.many("Stream").filter { $0.i("selected") == 1 }
        let selected = streams.filter { $0.i("streamType") == 2 }
        guard selected.count == 1, let track = selected.first, track.s("id") == sound,
              track.s("codec").lowercased() == codec,
              ["","directplay"].contains(track.s("decision").lowercased()),
              streams.filter({ $0.i("streamType") == 3 }).map({ $0.s("id") }) == (captions.map { [$0] } ?? [])
        else { return false }
        return true
    }
}

struct HandoffRoom: Codable {
    let host: String, home: String, player: String, address: String, account: String
    var playerID:String?=nil, serverID:String?=nil
    // Some players only detect HD audio after their HDMI input becomes active.
    var selectBeforePlay:Bool?=nil
    var remoteLink:String?=nil
    var valid: Bool {
        if let remoteLink {
            guard remoteLink.utf8.count==64,remoteLink.allSatisfy({$0.isHexDigit}),
                  selectBeforePlay==true else{return false}
        }
        let sources=Self.inputs
        if selectBeforePlay == true && (playerID?.isEmpty != false || serverID?.isEmpty != false) {return false}
        return account.numericKey && host.privateV4 && address.privateV4 && host != address &&
            sources.contains(home) && sources.contains(player) && home != player
    }
    static func profiles(_ response:Object)->[(id:String,name:String)] {
        var seen=Set<String>()
        return response.many("Account").compactMap {row in
            let id=row.s("id"),name=row.s("name").trimmingCharacters(in:.whitespacesAndNewlines)
            guard id.numericKey,!name.isEmpty,seen.insert(id).inserted else{return nil}
            return (id,String(name.prefix(48)))
        }
    }
    static let inputs=["BD","MPLAY","DVD","GAME","SAT/CBL","AUX1","AUX2"]
    static func key(_ server:PlexServer)->String {"plex."+server.scope+".handoff.v1"}
    static func saved(for server:PlexServer,prefs:UserDefaults = .standard)->Self? {
        guard server.viewer==nil else{return nil}
        if let data=prefs.data(forKey:key(server)) {
            guard let room=try? JSONDecoder().decode(Self.self,from:data),room.valid,room.serverID==server.id,
                  room.selectBeforePlay==true else{return nil}
            return room
        }
        // An older private installation may still carry its own room.
        guard !prefs.bool(forKey:key(server)+".removed") else{return nil}
        guard let url = Bundle.main.url(forResource: "Handoff", withExtension: "plist"),
              let room = try? PropertyListDecoder().decode(Self.self, from: Data(contentsOf: url)),
              room.valid,room.serverID==server.id else { return nil }
        return room
    }
    func save(for server:PlexServer,prefs:UserDefaults = .standard)throws {
        guard server.viewer==nil,server.id==serverID,valid,selectBeforePlay==true else{throw PlexProblem.invalid}
        prefs.set(try JSONEncoder().encode(self),forKey:Self.key(server))
    }
}

struct CompanionTarget {
    let id: String
    init?(_ clients: Object, room: HandoffRoom) {
        let players = clients.many("Server").filter { $0.s("address") == room.address }
        guard room.valid, players.count == 1, let p = players.first,
              p.s("protocol") == "plex", (1...65535).contains(p.i("port")),
              p.s("protocolCapabilities").split(separator:",").contains("playback"),
              (4...128).contains(p.s("machineIdentifier").count),
              p.s("machineIdentifier").utf8.allSatisfy({ (48...57).contains($0) ||
                (65...90).contains($0) || (97...122).contains($0) || [45,95,46].contains($0) })
        else { return nil }
        id = p.s("machineIdentifier")
    }
}
