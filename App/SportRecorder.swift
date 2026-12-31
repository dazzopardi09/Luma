import Foundation

// Plex owns the recording. The Apple TV never needs to start a stream or
// keep a timer alive. Recording uses only the signed-in local Plex connection.
enum RecordingIssue: Error, LocalizedError {
    case access, changed, unsupported, destination, duplicate, conflict, uncertain, failed
    var errorDescription: String? {
        switch self {
        case .access: return "Recording needs a Plex Pass, a configured DVR and permission to record on this server."
        case .changed: return "The channel or programme has changed. Refresh the guide and choose it again."
        case .unsupported: return "Plex didn’t offer a one-off recording for this broadcast. Check the guide in Plex."
        case .destination: return "Plex needs a matching library with a recording folder. Check Live TV & DVR in Plex."
        case .duplicate: return "Plex already has a recording for this programme. Check the recording schedule in Plex."
        case .conflict: return "Plex reported a recording conflict. Check the recording schedule and tuner availability in Plex."
        case .uncertain: return "Plex hasn’t confirmed this broadcast. Check its recording schedule before trying again."
        case .failed: return "Couldn’t read the Plex DVR. Check your server and try again."
        }
    }
}

struct RecordingLibrary: Equatable {
    let id: String, location: String, name: String
}

struct SportAiring: Equatable {
    let channel: SportChannel
    let show: SportShow

    init?(_ station: SportChannel, _ programme: SportShow, at now: Int) {
        guard station.shows.contains(programme), !programme.offAir,
              !programme.title.isEmpty, programme.start > 0, programme.end > programme.start,
              programme.end > now, programme.end - programme.start <= 172800,
              programme.dvrID.numericKey, programme.device.numericKey, programme.channelKey.numericKey,
              ["movie","episode"].contains(programme.kind),
              !programme.guid.isEmpty, programme.guid.utf8.count <= 1024,
              !programme.guid.contains(where: { $0.isWhitespace || $0.isNewline }) else { return nil }
        channel = station
        show = programme
    }
    static func == (a: Self, b: Self) -> Bool {
        a.channel.id == b.channel.id && a.show == b.show
    }
    var kind: String { show.kind == "movie" ? "1" : "4" }
    var libraryType: String { show.kind == "movie" ? "movie" : "show" }
    var dateLabel: String {
        Date(timeIntervalSince1970: Double(show.start)).formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }
}

struct RecordingPlan {
    let airing: SportAiring, libraries: [RecordingLibrary]
    let fields: [String:String]
    // Use only a movie or individual episode template. A default series
    // template, even one with the same title, must never become a recording.
    init(_ airing: SportAiring, template: Object, sections: Object) throws {
        let show = airing.show
        let choices = template.many("SubscriptionTemplate").flatMap { $0.many("MediaSubscription") }
            .filter { $0.s("type") == airing.kind && ($0["Video"] as? Object)?.s("guid") == show.guid }
        guard choices.count == 1, let option = choices.first else { throw RecordingIssue.unsupported }
        let settings = option.many("Setting")
        func permits(_ id: String, _ value: String) -> Bool {
            guard let setting = settings.first(where: { $0.s("id") == id }) else { return false }
            return setting.s("enumValues").split(separator: "|").contains { $0.hasPrefix(value + ":") }
        }
        guard settings.contains(where: { $0.s("id") == "oneShot" && ["true","1"].contains($0.s("value")) }),
              settings.contains(where: { $0.s("id") == "endOffsetMinutes" }),
              permits("lineupChannel", show.channelKey), permits("startTimeslot", String(show.start))
        else { throw RecordingIssue.unsupported }
        var params = [String:String]()
        let allowed: Set<String> = ["params[airingChannels]", "params[airingTimes]", "params[libraryType]", "params[mediaProviderID]"]
        let raw = option.s("parameters")
        guard raw.utf8.count <= 24576 else { throw RecordingIssue.unsupported }
        for part in raw.split(separator: "&") {
            let pair = part.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard pair.count == 2, let key = pair[0].removingPercentEncoding,
                  let value = pair[1].replacingOccurrences(of: "+", with: " ").removingPercentEncoding
            else { throw RecordingIssue.unsupported }
            guard allowed.contains(key) || (key.hasPrefix("hints[") && key.hasSuffix("]") &&
                key.dropFirst(6).dropLast().allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) })) else { continue }
            guard params[key] == nil else { throw RecordingIssue.unsupported }
            params[key] = value
        }
        guard params["hints[guid]"] == show.guid, params["hints[type]"] == airing.kind,
              params["params[mediaProviderID]"]?.numericKey == true,
              params["params[airingTimes]"]?.removingPercentEncoding?.split(separator: ",").contains(Substring(String(show.start))) == true,
              params["params[airingChannels]"]?.removingPercentEncoding?.split(separator: ",").contains(where: { $0.hasPrefix(show.channelKey + "=") }) == true
        else { throw RecordingIssue.unsupported }
        params["type"] = airing.kind
        params["prefs[oneShot]"] = "1"
        params["prefs[replaceLowerQuality]"] = "0"
        params["prefs[recordPartials]"] = "1"
        params["prefs[lineupChannel]"] = show.channelKey
        params["prefs[startTimeslot]"] = String(show.start)
        params["prefs[startOffsetMinutes]"] = "0"
        fields = params
        self.airing = airing
        var targets = [RecordingLibrary]()
        for section in sections.many("Directory") where section.s("type") == airing.libraryType {
            let id = section.s("key"), name = section.s("title")
            guard id.numericKey, !name.isEmpty else { continue }
            let folders = section.many("Location")
            for (index, folder) in folders.enumerated() where folder.s("id").numericKey {
                let label = folders.count > 1 ? name + " · Folder \(index+1)" : name
                targets.append(RecordingLibrary(id: id, location: folder.s("id"), name: label))
            }
        }
        guard !targets.isEmpty else { throw RecordingIssue.destination }
        if let index = targets.firstIndex(where: { $0.id == option.s("targetLibrarySectionID") }) {
            targets.insert(targets.remove(at: index), at: 0)
        }
        libraries = targets
    }

    static let extraMinutes = [0, 15, 30, 60]
    func parameters(_ library: RecordingLibrary, extra: Int) throws -> [String:String] {
        guard libraries.contains(library), Self.extraMinutes.contains(extra) else { throw RecordingIssue.destination }
        var values = fields
        values["targetLibrarySectionID"] = library.id
        values["targetSectionLocationID"] = library.location
        values["prefs[endOffsetMinutes]"] = String(extra)
        return values
    }
}

struct SportBooking {
    let id: String, guid: String, title: String, number: String, station: String, key: String
    let start: Int, end: Int, status: String
    var conflict: Bool { ["conflict","conflicted","error","failed"].contains(status) }
    var confirmed: Bool { ["scheduled","recording","inprogress","in_progress"].contains(status) }
    var label: String {
        if conflict { return "Conflict" }
        if status == "scheduled" { return "Scheduled" }
        return confirmed ? "Recording" : "Check Plex"
    }
    init?(_ row: Object) {
        guard let item = row["Metadata"] as? Object ?? row["Video"] as? Object else { return nil }
        let media = item.many("Media")
        let index = Int(row.s("mediaIndex")) ?? (media.count == 1 ? 0 : -1)
        guard media.indices.contains(index), row.s("mediaSubscriptionID").numericKey else { return nil }
        let slot = media[index]
        id = row.s("mediaSubscriptionID")
        guid = item.s("guid")
        title = item.s("title")
        number = slot.s("channelIdentifier")
        station = SportsDVR.normal(slot.s("channelCallSign"))
        key = slot.s("channelID")
        start = slot.i("beginsAt")
        end = slot.i("endsAt")
        status = row.s("status").lowercased()
        guard !guid.isEmpty, start > 0, end > start, number.numericKey, key.numericKey else { return nil }
    }
    func matches(_ airing: SportAiring) -> Bool {
        guid == airing.show.guid && key == airing.show.channelKey && number == airing.channel.number &&
        station == airing.channel.name && start == airing.show.start && end == airing.show.end
    }
}

extension SportsFeed {
    func recordingGuide(from: Int, to: Int) async throws -> [SportChannel] {
        guard api.server.viewer == nil, from > 0, to > from, to-from <= 90000 else { throw RecordingIssue.access }
        let (dvr, channels, _) = try await load(time: from, guide: false)
        try Task.checkCancellation()
        let url = try api.server.url("/"+dvr.guide+"/grid", ["beginsAt<":String(to), "endsAt>":String(from)])
        let data = try await PlexAPI.fetch(url, client: api.server.client, token: api.server.token, timeout: 25, connection: api.local)
        guard let raw = try JSONSerialization.jsonObject(with: data) as? Object,
              let guide = raw["MediaContainer"] as? Object else { throw RecordingIssue.failed }
        let list: [Object] = channels.compactMap { station in
            let mapping = dvr.enabled.filter { $0.value == station.number }
            guard mapping.count == 1, let key = mapping.first?.key else { return nil }
            return ["key":key, "identifier":station.number, "name":station.name, "drm":"0"]
        }
        return dvr.stations(list, guide.many("Metadata"))
    }

    func scheduledSports() async throws -> [SportBooking] {
        guard api.server.viewer == nil else { throw RecordingIssue.access }
        let result = try await api.container("/media/subscriptions/scheduled")
        guard result["MediaGrabOperation"] is [Object] || result.s("size") == "0" else { throw RecordingIssue.failed }
        return result.many("MediaGrabOperation").compactMap(SportBooking.init).sorted { $0.start < $1.start }
    }

    func recordingPlan(for airing: SportAiring, now: Int) async throws -> RecordingPlan {
        guard api.server.viewer == nil else { throw RecordingIssue.access }
        let show = airing.show
        guard show.end > now else { throw RecordingIssue.changed }
        let guide = try await recordingGuide(from: show.start, to: show.start+1)
        guard let station = guide.first(where: { $0.id == airing.channel.id }),
              station.shows.contains(show) else { throw RecordingIssue.changed }
        try Task.checkCancellation()
        let template = try await api.container("/media/subscriptions/template", ["guid":show.guid])
        let sections = try await api.container("/library/sections")
        let plan = try RecordingPlan(airing, template: template, sections: sections)
        let scheduled = try await scheduledSports()
        if let entry = scheduled.first(where: { $0.matches(airing) }) {
            throw entry.conflict ? RecordingIssue.conflict : RecordingIssue.duplicate
        }
        return plan
    }

    // Re-read the guide, destination and one-off template after the user
    // confirms. A lost response is never a reason to repeat a write.
    func record(_ plan: RecordingPlan, library: RecordingLibrary, extra: Int) async throws -> SportBooking {
        let current = try await recordingPlan(for: plan.airing, now: Int(Date().timeIntervalSince1970))
        let fields = try current.parameters(library, extra: extra)
        guard current.fields["params[mediaProviderID]"] == plan.fields["params[mediaProviderID]"],
              current.airing.show.end > Int(Date().timeIntervalSince1970) else { throw RecordingIssue.changed }
        let target = try api.server.url("/media/subscriptions", fields)
        // PMS decodes form-style queries. Preserve a literal '+' in a programme name.
        guard let url = URL(string: target.absoluteString.replacingOccurrences(of: "+", with: "%2B")) else { throw RecordingIssue.failed }
        try Task.checkCancellation()
        let receipt: Data
        do {
            receipt = try await PlexAPI.fetch(url, client: api.server.client, token: api.server.token,
                                              method: "POST", connection: api.local)
        } catch PlexProblem.login { throw RecordingIssue.access }
          catch PlexProblem.failed(409) { throw RecordingIssue.duplicate }
          catch { throw RecordingIssue.uncertain }
        guard let root = try? JSONSerialization.jsonObject(with: receipt) as? Object,
              let container = root["MediaContainer"] as? Object,
              let rows = container["MediaSubscription"] as? [Object], rows.count == 1,
              let sub = rows.first, sub.s("key").numericKey, sub.s("type") == current.airing.kind,
              sub.s("targetLibrarySectionID") == library.id,
              sub.s("targetSectionLocationID").isEmpty || sub.s("targetSectionLocationID") == library.location
        else { throw RecordingIssue.uncertain }
        for delay in [0, 400, 1000, 2000] {
            try Task.checkCancellation()
            if delay > 0 { try await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000) }
            guard let schedule = try? await scheduledSports() else { continue }
            let matches = schedule.filter { $0.id == sub.s("key") }
            if matches.contains(where: \.conflict) { throw RecordingIssue.conflict }
            if matches.count == 1, let booking = matches.first, booking.matches(current.airing), booking.confirmed {
                return booking
            }
        }
        throw RecordingIssue.uncertain
    }
}
