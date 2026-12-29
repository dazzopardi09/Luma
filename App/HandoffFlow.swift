import Foundation

enum TransferIssue: Error { case unavailable, invalid, busy, preflight, sourceChanged }
enum TransferEnd: Equatable {
    case local, stopped, uncertain, manual, lost, wrongProfile
}
protocol HandoffIO {
    var room: HandoffRoom { get }
    func openPlex() async throws -> Bool
    func discover() async throws -> CompanionTarget
    func sessions() async throws -> [Object]
    func source() async throws -> String
    func change(_ input: String) async throws
    func queue(_ plan: HandoffPlan) async throws -> String
    func send(_ plan: HandoffPlan, queue: String, target: String) async throws
    func rest(_ milliseconds: Int) async throws
}

struct HandoffFlow {
    let io: HandoffIO
    let target: String

    enum State: Equatable { case idle, conflict, wrongProfile, active(String, Int, Bool) }
    func state(_ entries: [Object], _ plan: HandoffPlan) -> State {
        let matching = entries.filter { entry in
            guard let p = entry["Player"] as? Object else { return true }
            return p.s("machineIdentifier") == target || p.s("address") == io.room.address
        }
        guard !matching.isEmpty else { return .idle }
        guard matching.count == 1, let item = matching.first,
              let player = item["Player"] as? Object,
              player.s("machineIdentifier") == target, player.s("address") == io.room.address,
              player.i("local") == 1, ["playing","paused"].contains(player.s("state")),
              item.s("ratingKey")==plan.key,
              let account=(item["User"] as? Object)?.s("id"), account.numericKey
        else { return .conflict }
        guard account==io.room.account else {return .wrongProfile}
        guard plan.matches(item), let offset = Int(item.s("viewOffset")), offset >= 0
        else { return .conflict }
        let id = player.s("playbackSessionId").isEmpty ? item.s("sessionKey") : player.s("playbackSessionId")
        return id.isEmpty ? .conflict : .active(id,offset,player.s("state") == "playing")
    }

    @discardableResult
    func ready(_ plan: HandoffPlan, onPlayer:Bool=false, allowWake:Bool=false) async throws -> Bool {
        guard !target.isEmpty, try await io.discover().id == target,
              state(try await io.sessions(),plan) == .idle else { throw TransferIssue.busy }
        let actual=try await io.source()
        guard actual == (onPlayer ? io.room.player : io.room.home) || (allowWake && actual==io.room.player)
        else {throw TransferIssue.sourceChanged}
        try Task.checkCancellation()
        return actual==io.room.player
    }

    // An AVR can change input while its HTTP reply is delayed or lost.
    // Send once, then read back. Never fight a different input selection.
    func switchOnce(from old:String, to desired:String, settling:Int) async throws -> Bool {
        try Task.checkCancellation()
        do { try await io.change(desired) }
        catch { try Task.checkCancellation() }
        for delay in [settling,700,1200,1600] {
            try await io.rest(delay)
            try Task.checkCancellation()
            do {
                let observed=try await io.source()
                if observed == desired {return true}
                if observed != old {return false}
            } catch { try Task.checkCancellation() }
        }
        return false
    }

    // An authenticated receiver can wake the display and select its own
    // HDMI input through CEC. Accept that transition only after a wake key.
    func prepare(_ plan:HandoffPlan,update:@MainActor (String)->Void) async throws -> (woke:Bool,selected:Bool) {
        guard io.room.remoteLink != nil else {return (false,false)}
        guard io.room.valid,io.room.playerID==target else{throw TransferIssue.invalid}
        await update("Opening Plex on the Shield…")
        guard state(try await io.sessions(),plan) == .idle, try await io.source()==io.room.home
        else{throw TransferIssue.busy}
        try Task.checkCancellation()
        let woke=try await io.openPlex()
        let deadline=ProcessInfo.processInfo.systemUptime+16
        for _ in 0..<16 {
            try Task.checkCancellation()
            let actual=try await io.source()
            guard actual==io.room.home || (woke && actual==io.room.player) else{throw TransferIssue.sourceChanged}
            do {
                guard try await io.discover().id==target else{throw TransferIssue.invalid}
                return (woke,actual==io.room.player)
            } catch TransferIssue.invalid {throw TransferIssue.invalid}
              catch TransferIssue.busy {throw TransferIssue.busy}
              catch {
                try Task.checkCancellation()
                if ProcessInfo.processInfo.systemUptime>deadline {break}
                try await io.rest(650)
            }
        }
        throw TransferIssue.unavailable
    }

    // No retry after dispatch. A timeout may mean the remote film already started.
    func run(_ plan: HandoffPlan, update: @MainActor (String) -> Void) async -> TransferEnd {
        var sent = false
        var switched = false
        do {
            let wake=try await prepare(plan,update:update)
            switched=wake.selected
            switched=try await ready(plan,onPlayer:switched,allowWake:wake.woke)
            let queue = try await io.queue(plan)
            switched=try await ready(plan,onPlayer:switched,allowWake:wake.woke)
            if !switched && io.room.selectBeforePlay == true {
                await update("Switching to the second player…")
                let actual=try await io.source()
                try Task.checkCancellation()
                if wake.woke && actual==io.room.player {
                    switched=true
                } else {
                    guard actual==io.room.home else {return .manual}
                    switched=true
                    guard try await switchOnce(from:io.room.home,to:io.room.player,settling:3500)
                    else {return .manual}
                }
                try await ready(plan,onPlayer:true)
            }
            await update("Requesting the title on the second player…")
            try Task.checkCancellation()
            let startTime=ProcessInfo.processInfo.systemUptime
            sent = true
            do {try await io.send(plan,queue:queue,target:target)}
            catch TransferIssue.sourceChanged {return .manual}
            catch TransferIssue.preflight {
                sent=false
                throw TransferIssue.preflight
            } catch {
                // A proxy can time out after the player accepted the command.
                // Observe only. Never retry a play command.
                guard switched, !Task.isCancelled else {return .uncertain}
            }
            await update("Checking playback on the second player…")
            var prior: (String,Int)?
            var candidate: String?
            var owner: String?
            for _ in 0..<40 {
                try await io.rest(650)
                switch state(try await io.sessions(),plan) {
                case .idle: prior = nil
                case .wrongProfile: return .wrongProfile
                case .conflict: return .uncertain
                case .active(let session,let ms,let playing):
                    guard candidate == nil || candidate==session else {return .uncertain}
                    candidate=session
                    let elapsed=ProcessInfo.processInfo.systemUptime-startTime
                    guard playing, elapsed <= 35, ms >= max(0,plan.offset - 2000),
                          ms <= plan.offset + Int(elapsed * 1000) + 2000 else { return .uncertain }
                    if let (id,start) = prior, id == session, ms > start { owner = id }
                    prior = (session,ms)
                }
                if owner != nil { break }
            }
            guard let owner else { return .uncertain }
            if !switched {
                guard try await io.source() == io.room.home else { return .manual }
                try Task.checkCancellation()
                switched = true
                guard try await switchOnce(from:io.room.home,to:io.room.player,settling:1300)
                else {return .lost}
            } else if try await io.source() != io.room.player {return .manual}
            try Task.checkCancellation()
            await update("Playing on your second player\nUse its remote to pause or stop.")
            var empty = 0
            while true {
                try Task.checkCancellation()
                guard try await io.source() == io.room.player else { return .manual }
                switch state(try await io.sessions(),plan) {
                case .idle: empty += 1
                case .wrongProfile: return .wrongProfile
                case .conflict: return .manual
                case .active(let id,_,_):
                    guard id == owner else { return .manual }
                    empty = 0
                }
                if empty >= 3 {
                    guard try await io.discover().id == target,
                          state(try await io.sessions(),plan) == .idle,
                          try await io.source() == io.room.player else { return .manual }
                    try Task.checkCancellation()
                    return try await switchOnce(from:io.room.player,to:io.room.home,settling:1600) ? .stopped : .lost
                }
                try await io.rest(2500)
            }
        } catch {
            if switched && !sent && !Task.isCancelled {
                // Return only if an extra check confirms nothing else took over.
                do {
                    try await ready(plan,onPlayer:true)
                    return try await switchOnce(from:io.room.player,to:io.room.home,settling:1600) ? .local : .lost
                } catch { return .lost }
            }
            if switched { return .lost }
            if sent {return .uncertain}
            if io.room.remoteLink != nil {
                guard let input=try? await io.source() else {return .lost}
                if input != io.room.home {return .manual}
            }
            return .local
        }
    }
}
