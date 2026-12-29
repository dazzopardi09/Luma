import Foundation

private final class Delivered:@unchecked Sendable {
    private let lock=NSLock()
    private var segments=[Int32]()
    func note(_ id:Int32){lock.lock();segments.append(id);lock.unlock()}
    var ids:[Int32]{lock.lock();defer{lock.unlock()};return segments}
}
@main struct MediaClockCheck {
    struct Cue {let start:Double,end:Double,text:String}
    static func main() async throws {
        var policy=StallRecovery()
        func step(_ now:Double,_ t:Double,_ waiting:Bool=false,enabled:Bool=true,loaded:Bool=true)->Bool {
            policy.sample(at:t,uptime:now,playing:!waiting,eligible:enabled,stalled:waiting){loaded}
        }
        precondition(!step(0,0,true) && !step(4,0.05)) // slow initial load
        precondition(!step(5,1,true) && !step(5.3,1.04)) // no correction for a brief wait
        precondition(!step(6,2) && !step(7,3,true) && !step(11,3.03,enabled:false))
        precondition(!step(12,3.08)) // pause, sheet, seek or item change cancelled it
        precondition(!step(13,4,true) && !step(17,4.01) && !step(17.1,4.07,loaded:false))
        precondition(step(17.25,4.2) && !step(17.5,4.45))
        precondition(!step(18,5,true) && !step(24,5.1)) // no second correction loop
        precondition(policy.attempts==1 && !step(78,59) && !step(80,61,true) && !step(83,31))
        precondition(!step(84,32) && !step(87,35,true))
        policy.cancel()
        precondition(!step(89,35.1) && !step(90,36,true) && step(93,36.03))
        precondition(policy.attempts==2)
        print("PASS startup, short wait, pause, buffer, cooldown, rewind, cancellation and a later independent stall")
        var c=CaptionTimeline(\Cue.start,\Cue.end)
        c.append(Cue(start:14,end:16,text:"next"))
        c.append(Cue(start:10,end:12,text:"prior"))
        c.append(Cue(start:12,end:14,text:"stall"))
        precondition(c.current(9.9)==nil && c.current(10)?.text=="prior" && c.current(12)?.text=="stall")
        for _ in 0..<120 {precondition(c.current(13.95)?.text=="stall")}
        precondition(c.current(14.001)?.text=="next" && c.current(10.01)?.text=="prior")
        precondition(c.current(16)==nil && c.current(Double.nan)==nil)
        c.append(Cue(start:14.5,end:15,text:""))
        precondition(c.current(14.6)?.text=="" && c.current(15.1)==nil)
        c.clear();precondition(c.current(13)==nil)
        c.load((0..<7000).map{Cue(start:Double($0),end:Double($0)+0.9,text:String($0))})
        precondition(c.current(6012.3)?.text=="6012" && c.current(100.8)?.text=="100" && c.current(6100.95)==nil)
        print("PASS caption edges, reverse seek, delayed input, bitmap clears, held frames, 7000 sidecar cues")
        let folder=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        let delivery=Delivered()
        let server=try Loopback(folder:folder){delivery.note($0)}
        server.start();defer{server.stop()}
        for _ in 0..<80 where server.url==nil {try await Task.sleep(for:.milliseconds(25))}
        guard let url=server.url?.deletingLastPathComponent().appendingPathComponent("play1.m4s") else{fatalError()}
        let cfg=URLSessionConfiguration.ephemeral
        cfg.urlCache=nil;cfg.httpCookieStorage=nil;cfg.urlCredentialStorage=nil
        let session=URLSession(configuration:cfg);defer{session.invalidateAndCancel()}
        func get(_ method:String,_ span:String?,_ code:Int) async throws{
            var req=URLRequest(url:url);req.httpMethod=method
            if let span {req.setValue("bytes="+span,forHTTPHeaderField:"Range")}
            let (_,resp)=try await session.data(for:req)
            precondition((resp as? HTTPURLResponse)?.statusCode==code)
            try await Task.sleep(for:.milliseconds(35))
        }
        try await get("HEAD",nil,200);precondition(delivery.ids.isEmpty)
        try await get("GET","0-3",206);precondition(delivery.ids.isEmpty)
        try await get("GET","10-",206);precondition(delivery.ids.isEmpty)
        try await get("GET","4-9",206);precondition(delivery.ids==[1])
        try await get("GET",nil,200);precondition(delivery.ids==[1])
        print("PASS loopback segment not released on HEAD or partial range, released once after full coverage")
    }
}
