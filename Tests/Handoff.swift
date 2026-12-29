import Foundation

private let roomConfig = HandoffRoom(host:"10.0.0.5",home:"MPLAY",player:"BD",address:"10.0.0.6",account:"1")
private let receiverID = "test-remote"
func audio(_ codec: String, _ profile: String, language:String="eng", selected:Bool=true, id:Int=5) -> Object {
    ["streamType":2,"index":1,"id":id,"codec":codec,"profile":profile,"selected":selected,
     "default":selected,"original":selected,"languageCode":language]
}
func item(_ sounds: [Object], state:String="playing", acct:String="1", ms:Int=4000,
          client:String=receiverID, addr:String=roomConfig.address, session:String="session-a") -> Object {
    let part:Object=["id":4,"key":"/library/parts/4/video","decision":"directplay","Stream":sounds]
    let media:Object=["Part":[part],"id":3]
    let player:Object=["machineIdentifier":client,"address":addr,"state":state,"local":true,"playbackSessionId":session]
    return ["ratingKey":"2","title":"Movie","type":"movie","duration":640000,"viewOffset":ms,
            "Media":[media],"Player":player,"User":["id":acct]]
}
func plan(_ sounds:[Object]) -> HandoffPlan? {
    HandoffPlan(SceneDetail(title:Title(item(sounds))!),at:4)
}
let first=audio("truehd","dolby truehd + dolby atmos")
let next=audio("dca","ma + dts:x imax")
let current=item([first]), progress=item([first],ms:5000)
let ad:Object=["address":roomConfig.address,"port":32500,"machineIdentifier":receiverID,
               "protocol":"plex","protocolCapabilities":"timeline,playback"]
final class Fake: HandoffIO {
    var room=roomConfig
    var steps:[[Object]], received=[String](), selected="MPLAY"
    var count=0, changeOnRead=0, failPreflight=false
    var delayedHomeReads=0,homeReadFailures=0,missedHomeReply=false,manualAfterStop=false
    var during=false, offline=false, loss=false, timeout=false, stuck=false
    init(_ steps:[[Object]]) { self.steps=steps }
    var lateCEC=0
    var wakeInput:String?=nil, woke=false, wakeFailed=false
    func openPlex() async throws -> Bool {
        received.append("open")
        if let wakeInput {selected=wakeInput}
        if wakeFailed {throw TransferIssue.unavailable}
        return woke
    }
    func discover() async throws -> CompanionTarget {
        if offline {throw TransferIssue.unavailable}
        return CompanionTarget(["Server":[ad]],room:room)!
    }
    func rest(_ milliseconds:Int) async throws {}
    func sessions() async throws -> [Object] {
        count+=1
        if lateCEC==count {selected="BD"}
        if changeOnRead==count {selected="GAME"}
        if steps.isEmpty && loss { throw TransferIssue.unavailable }
        if steps.isEmpty && during { selected="GAME" }
        return steps.isEmpty ? [] : steps.removeFirst()
    }
    func source() async throws -> String {
        if received.last=="MPLAY" {
            if homeReadFailures>0 {homeReadFailures-=1;throw TransferIssue.unavailable}
            if delayedHomeReads>0 {delayedHomeReads-=1;return "BD"}
            if manualAfterStop {return "GAME"}
        }
        return selected
    }
    func change(_ input:String) async throws {
        received.append(input)
        if !stuck {selected=input}
        if input=="MPLAY" && missedHomeReply {throw URLError(.timedOut)}
    }
    func queue(_ plan:HandoffPlan) async throws -> String { received.append("queue");return "123" }
    func send(_ plan:HandoffPlan,queue:String,target:String) async throws {
        precondition(target==receiverID && queue=="123" && plan.offset==4000)
        if failPreflight {throw TransferIssue.preflight}
        received.append("play")
        if timeout { throw TransferIssue.unavailable }
    }
}
@main struct Checks {
    static func main() async {
        if CommandLine.arguments.contains("--pairing"){try! PairingFixture.main();return}
        precondition(plan([first])?.format == .atmos && plan([next])?.format == .dtsX)
        precondition(plan([audio("dca","ma")])?.format == .master && plan([audio("truehd","")])?.format == .trueHD)
        for base in ["aac","ac3","eac3","dts","dca","flac"] { precondition(plan([audio(base,"Atmos")])==nil) }
        var unmarked=first
        unmarked.removeValue(forKey:"original")
        let unknown=SceneDetail(title:Title(item([unmarked]))!)
        precondition(plan([unmarked])==nil)
        precondition(HandoffPlan.suggestion(unknown,at:4)?.id=="5")
        var other=audio("aac","",selected:false,id:7)
        other["original"]=true
        precondition(plan([unmarked,other])==nil)
        precondition(HandoffPlan.suggestion(SceneDetail(title:Title(item([unmarked,other]))!),at:4)==nil)
        var episode=item([first]);episode["type"]="episode"
        precondition(HandoffPlan(SceneDetail(title:Title(episode)!),at:4)==nil)
        episode["grandparentRatingKey"]="25"
        precondition(HandoffPlan(SceneDetail(title:Title(episode)!),at:4)?.format == .atmos)
        episode=item([next]);episode["type"]="episode";episode["grandparentRatingKey"]="25"
        precondition(HandoffPlan(SceneDetail(title:Title(episode)!),at:4)?.format == .dtsX)
        print("PASS ambiguous tracks and incomplete episodes stay local, qualified Atmos and DTS:X episodes can transfer")
        let alt=audio("ac3","",language:"ita",selected:false,id:9)
        let mixed=[first,alt]
        precondition(plan(mixed)==nil)
        var explicit=SceneDetail(title:Title(item(mixed))!)
        explicit.audio=Track(first)
        precondition(HandoffPlan(explicit,at:1)?.sound=="5")
        explicit.audio=Track(alt)
        precondition(HandoffPlan(explicit,at:1)==nil)
        let sub:Object=["streamType":3,"selected":true,"id":8,"codec":"srt","index":3]
        precondition(plan([first,sub])==nil)
        var subs=SceneDetail(title:Title(item([first,sub]))!)
        subs.subtitle=Track(sub)
        precondition(HandoffPlan(subs,at:0)?.captions=="8")
        var multi=item([first])
        multi["Media"]=multi.many("Media")+multi.many("Media")
        precondition(HandoffPlan(SceneDetail(title:Title(multi)!),at:0)==nil)
        precondition(CompanionTarget(["Server":[ad,ad]],room:roomConfig)==nil)
        precondition(CompanionTarget(["Server":[]],room:roomConfig)==nil)
        print("PASS audio formats, original language, explicit selections, subtitles, multiple versions, discovery")
        let up:[[Object]]=[[],[],[current],[progress]]
        func verify(_ io:Fake,_ result:TransferEnd,_ requests:[String],_ why:String,_ track:Object=first) async {
            let outcome=await HandoffFlow(io:io,target:receiverID).run(plan([track])!){_ in}
            precondition(outcome==result && io.received==requests,why+" \(outcome) \(io.received)")
            print("PASS",why)
        }
        let sent=["queue","play"], both=sent+["BD","MPLAY"]
        await verify(Fake(up+[[item([first],state:"paused")],[],[progress]]),.stopped,both,"pause and transient empty session")
        await verify(Fake([[],[],[item([next])],[item([next],ms:5500)]]),.stopped,both,"DTS:X handoff and return",next)
        let stuck=Fake(up);stuck.stuck=true
        await verify(stuck,.lost,sent+["BD"],"receiver did not change input")
        await verify(Fake([[],[],[item([first],ms:12000)],[item([first],ms:12500)]]),.uncertain,sent,"resume eight seconds ahead")
        await verify(Fake([[],[],[item([first],ms:0)]]),.uncertain,sent,"resume reset to zero")
        let cancelled=Fake(up)
        let outcome=await Task {
            await HandoffFlow(io:cancelled,target:receiverID).run(plan([first])!){_ in
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }.value
        precondition(outcome == .local && cancelled.received==["queue"])
        print("PASS cancel before dispatch")
        let off=Fake([]);off.offline=true
        await verify(off,.local,[],"offline")
        let changed=Fake([]);changed.selected="TV"
        await verify(changed,.local,[],"TV already in use")
        await verify(Fake([[current]]),.local,[],"player busy")
        await verify(Fake([[],[current]]),.local,["queue"],"busy after queue creation")
        await verify(Fake([]),.uncertain,sent,"no player acknowledgement")
        let delayed=Fake([]);delayed.timeout=true
        await verify(delayed,.uncertain,sent,"lost command reply without duplicate")
        let wrong=item([first],acct:"8")
        await verify(Fake([[],[],[wrong]]),.wrongProfile,sent,"identify wrong profile after Play without retrying")
        await verify(Fake(up+[[wrong]]),.wrongProfile,sent+["BD"],"profile changed on player, leave it alone")
        var transcoded=current
        transcoded["TranscodeSession"]=["audioDecision":"transcode"]
        var mismatch=current;mismatch["ratingKey"]="27"
        for (label,x) in [("transcode",transcoded),("wrong track",item([next])),("wrong title",mismatch),
                          ("missing profile",item([first],acct:"")),("wrong offset",item([first],ms:61000)),
                          ("unknown player",item([first],client:"absent")),("wrong subtitles",item([first,sub]))] {
            await verify(Fake([[],[],[x]]),.uncertain,sent,label)
        }
        await verify(Fake(up+[[item([first],session:"changed")]]),.manual,sent+["BD"],"session replaced")
        let tv=Fake(up);tv.during=true
        await verify(tv,.manual,sent+["BD"],"manual input change")
        let lost=Fake(up);lost.loss=true
        await verify(lost,.lost,sent+["BD"],"network loss")
        let bad=Data("<rx><cmd><zone1>ON</zone1><zone2>ON</zone2></cmd><cmd><zone1><source>BD</source></zone1></cmd><cmd></cmd><cmd></cmd></rx>".utf8)
        precondition((try? HandoffNetwork.parse(bad))==nil)
        print("PASS reject second zone on")
        func hdmi(_ events:[[Object]]) -> Fake {
            let io=Fake(events)
            io.room.playerID=receiverID
            io.room.serverID="source"
            io.room.selectBeforePlay=true
            return io
        }
        let early=["queue","BD","play"]
        let live:[[Object]]=[[],[],[],[current],[progress]]
        await verify(hdmi(live),.stopped,early+["MPLAY"],"select HDMI before playback and return")
        let timeout=hdmi(live); timeout.timeout=true
        await verify(timeout,.stopped,early+["MPLAY"],"one request and acknowledged playback despite timeout")
        let silent=hdmi([]);silent.timeout=true
        await verify(silent,.uncertain,early,"no duplicate when dispatch ambiguous")
        await verify(hdmi([[current]]),.local,[],"busy before selecting HDMI")
        await verify(hdmi([[],[],[current],[current]]),.lost,["queue","BD"],"new session while selecting HDMI")
        await verify(hdmi([[],[],[current],[]]),.local,["queue","BD","MPLAY"],"verified idle recovery before dispatch")
        await verify(hdmi([[],[],[],[transcoded]]),.uncertain,early,"transcoded stream never confirmed")
        await verify(hdmi([[],[],[],[mismatch]]),.uncertain,early,"changed film never confirmed")
        let stuckEarly=hdmi([]);stuckEarly.stuck=true
        await verify(stuckEarly,.manual,["queue","BD"],"no playback when HDMI switch ignored")
        let manual=hdmi(live);manual.during=true
        await verify(manual,.manual,early,"respect subsequent input choice")
        let replaced=hdmi([[],[],[],[current],[],[item([first],session:"b")],[item([first],ms:5000,session:"b")]])
        await verify(replaced,.uncertain,early,"reject new session before confirmation")
        let blocked=hdmi(live);blocked.changeOnRead=2
        await verify(blocked,.local,["queue"],"input changed during pre-switch session check")
        let duringUpdate=hdmi(live)
        let explicitChange=await HandoffFlow(io:duringUpdate,target:receiverID).run(plan([first])!){_ in duringUpdate.selected="TV"}
        precondition(explicitChange == .manual && duringUpdate.received==["queue"])
        print("PASS no switch after manual change during UI update")
        let probeFailed=hdmi([]); probeFailed.failPreflight=true
        await verify(probeFailed,.local,["queue","BD","MPLAY"],"idle preflight failure rolls back")
        let keepGame=hdmi([]);keepGame.failPreflight=true;keepGame.changeOnRead=4
        await verify(keepGame,.lost,["queue","BD"],"no rollback after manual change")
        let delayedHome=hdmi(live);delayedHome.delayedHomeReads=2
        await verify(delayedHome,.stopped,early+["MPLAY"],"return acknowledged after stale input reads")
        let lostReply=hdmi(live);lostReply.missedHomeReply=true;lostReply.homeReadFailures=1
        await verify(lostReply,.stopped,early+["MPLAY"],"return despite lost command and read replies")
        let failedRead=hdmi(live);failedRead.homeReadFailures=4
        await verify(failedRead,.lost,early+["MPLAY"],"unverified return never reported as successful")
        let changedAgain=hdmi(live);changedAgain.manualAfterStop=true
        await verify(changedAgain,.lost,early+["MPLAY"],"manual input after stop never overridden")
        func paired(_ events:[[Object]]) -> Fake {
            let f=hdmi(events)
            f.room.remoteLink=String(repeating:"a",count:64)
            return f
        }
        let cec=paired(live);cec.woke=true;cec.wakeInput="BD"
        await verify(cec,.stopped,["open","queue","play","MPLAY"],"wake using CEC, no duplicate input change")
        let delayedCEC=paired(live);delayedCEC.woke=true;delayedCEC.lateCEC=3
        await verify(delayedCEC,.stopped,["open","queue","play","MPLAY"],"late CEC accepted only after authenticated wake")
        let lateManual=paired(live);lateManual.woke=true;lateManual.changeOnRead=3
        await verify(lateManual,.manual,["open","queue"],"late unrelated switch cancels wake")
        let ordinary=paired([[]]+live);ordinary.woke=true
        await verify(ordinary,.stopped,["open"]+early+["MPLAY"],"wake without CEC switches first")
        let already=paired([[]]+live)
        await verify(already,.stopped,["open"]+early+["MPLAY"],"already awake without toggle")
        let unrelated=paired([]);unrelated.woke=true;unrelated.wakeInput="TV"
        await verify(unrelated,.manual,["open"],"manual TV selection during wake")
        let otherSource=paired([]);otherSource.wakeInput="BD"
        await verify(otherSource,.manual,["open"],"do not adopt unsolicited input")
        let failedCEC=paired([]);failedCEC.wakeInput="BD";failedCEC.wakeFailed=true
        await verify(failedCEC,.manual,["open"],"failed wake after CEC never offers local on wrong input")
        let failed=paired([]);failed.wakeFailed=true
        await verify(failed,.local,["open"],"wake unavailable")
        await verify(paired([[current]]),.local,[],"do not wake during active session")
        let offSource=paired([]);offSource.selected="TV"
        await verify(offSource,.manual,[],"do not wake from tuner")
        var wire=ShieldWire.State()
        wire.activated=true;wire.awake=false;wire.app=ShieldWire.plex
        precondition((try? wire.decide()) == .wake && (try? wire.decide()) == .wait)
        wire.awake=true;wire.app="com.google.android.tvlauncher"
        precondition((try? wire.decide()) == .launch && (try? wire.decide()) == .wait)
        wire.app=ShieldWire.plex
        precondition((try? wire.decide()) == .ready)
        wire.app="other"
        precondition((try? wire.decide()) == nil)
        precondition(ShieldWire.wake==[82,5,8,224,1,16,3])
        print("PASS one wake, one Plex launch, no power toggle, refuse unrelated app")
        var cold=ShieldWire.State()
        cold.activated=true;cold.awake=false;cold.app="com.google.android.tvlauncher"
        precondition((try? cold.decide()) == .wake && cold.app.isEmpty)
        cold.awake=true
        precondition((try? cold.decide()) == .refresh)
        cold.refreshed=true
        precondition((try? cold.decide()) == .wait)
        cold.awake=false
        precondition((try? cold.decide()) == .wait)
        cold.awake=true;cold.app="other"
        precondition((try? cold.decide()) == nil)
        cold.app="com.google.android.tvlauncher"
        precondition((try? cold.decide()) == .launch && (try? cold.decide()) == .wait)
        cold.app=""
        precondition((try? cold.decide()) == .wait)
        cold.app=ShieldWire.plex
        precondition((try? cold.decide()) == .ready)
        precondition(ShieldWire.launch==[210,5,9,10,7,112,108,101,120,58,47,47])
        print("PASS refresh missing foreground after wake once, require fresh Home, no repeated commands")
        var saver=ShieldWire.State()
        saver.activated=true;saver.awake=true;saver.app="com.google.android.backdrop"
        precondition((try? saver.decide()) == .wake && saver.app=="")
        saver.app=ShieldWire.ambient
        precondition((try? saver.decide()) == .wait)
        saver.app="another.app"
        precondition((try? saver.decide()) == nil)
        saver.app=ShieldWire.plex
        precondition((try? saver.decide()) == .ready && !saver.didLaunch)
        print("PASS dismiss system screensaver once, protect other foreground apps")
        var fragment:[UInt8]=[4,1,2]
        let incomplete=try? ShieldWire.next(&fragment)
        precondition(incomplete==nil && fragment.count==3)
        fragment+=[3,4,1,5]
        precondition((try? ShieldWire.next(&fragment))==[1,2,3,4] && (try? ShieldWire.next(&fragment))==[5])
        var excessive=ShieldWire.varint(65537)
        do {_=try ShieldWire.next(&excessive);preconditionFailure("oversized frame")} catch {}
        print("PASS fragmented, coalesced and oversized messages")
        await directChecks()
    }
}
