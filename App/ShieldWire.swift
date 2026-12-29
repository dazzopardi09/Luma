import Foundation

// Bounded subset of the Android TV Remote v2 protobuf protocol.
// The remote connection only sends protocol replies, WAKEUP and Plex's app URL.
enum ShieldProblem:Error {case invalid,unpaired,timeout,unavailable,otherApp}
enum ShieldWire {
    static let plex="com.plexapp.android"
    static let ambient="com.google.android.backdrop"
    static let home:Set<String>=["com.google.android.tvlauncher","com.google.android.apps.tv.launcherx","com.google.android.leanbacklauncher"]
    static func varint(_ value:Int)->[UInt8] {
        precondition(value>=0)
        var v=value,b=[UInt8]()
        while v>=128 {b.append(UInt8(v&127)|128);v >>= 7}
        b.append(UInt8(v));return b
    }
    static func num(_ key:Int,_ n:Int)->[UInt8]{varint(key*8)+varint(n)}
    static func data(_ key:Int,_ bytes:[UInt8])->[UInt8]{varint(key*8+2)+varint(bytes.count)+bytes}
    static func text(_ key:Int,_ string:String)->[UInt8]{data(key,Array(string.utf8))}
    static func frame(_ bytes:[UInt8])->Data{Data(varint(bytes.count)+bytes)}
    static let wake=data(10,num(1,224)+num(2,3))
    static let launch=data(90,text(1,"plex://"))
    static let supported=1|2|4|32|512
    static func configuration(_ capabilities:Int)->[UInt8] {
        let device=num(3,1)+text(4,"1")+text(5,"Luma")+text(6,"1.0")
        return data(1,num(1,capabilities)+data(2,device))
    }
    struct Reader {
        let b:[UInt8]
        var index=0
        mutating func integer()throws->Int? {
            var v=0
            for shift in stride(from:0,through:56,by:7) {
                guard index<b.count else{return nil}
                let c=b[index];index+=1
                v |= Int(c&127)<<shift
                if c&128==0 {return v}
            }
            throw ShieldProblem.invalid
        }
        mutating func field(_ wanted:Int)throws->(Int,[UInt8])? {
            while index<b.count {
                guard let tag=try integer(),tag/8>0 else{throw ShieldProblem.invalid}
                if tag%8==0 {
                    guard let value=try integer() else{throw ShieldProblem.invalid}
                    if tag/8==wanted{return (value,[])}
                } else {
                    let n:Int
                    switch tag%8 {
                    case 1:n=8
                    case 5:n=4
                    case 2:guard let len=try integer() else{throw ShieldProblem.invalid};n=len
                    default:throw ShieldProblem.invalid
                    }
                    guard n<=b.count-index else{throw ShieldProblem.invalid}
                    let begin=index;index+=n
                    if tag/8==wanted{return (0,Array(b[begin..<index]))}
                }
            }
            return nil
        }
    }
    static func field(_ bytes:[UInt8],_ number:Int)throws->(Int,[UInt8])? {
        var r=Reader(b:bytes);return try r.field(number)
    }
    static func next(_ buffer:inout [UInt8])throws->[UInt8]? {
        var reader=Reader(b:buffer)
        guard let length=try reader.integer() else{return nil}
        guard (1...65536).contains(length) else{throw ShieldProblem.invalid}
        let end=reader.index+length
        guard end<=buffer.count else{return nil}
        let payload=Array(buffer[reader.index..<end]);buffer.removeFirst(end);return payload
    }
    struct State {
        var capabilities=0, app="", awake:Bool?
        var activated=false, didWake=false,didLaunch=false
        // Some Shields omit a second foreground event if Home stayed in front
        // during standby. A new pinned session gets a fresh foreground snapshot.
        var refreshed=false
        enum Action:Equatable {case wait, wake, refresh, launch, ready}
        mutating func accept(_ payload:[UInt8])throws->[UInt8]? {
            if let hello=try field(payload,1)?.1 {
                capabilities=(try field(hello,1)?.0 ?? 0) & supported
                guard capabilities & 550 == 550 else{throw ShieldProblem.unavailable}
                return configuration(capabilities)
            }
            if try field(payload,2) != nil {
                guard capabilities != 0 else {throw ShieldProblem.invalid}
                activated=true
                return data(2,num(1,capabilities))
            }
            if let ping=try field(payload,8)?.1 {
                return data(9,num(1,try field(ping,1)?.0 ?? 0))
            }
            if let foreground=try field(payload,20)?.1,let info=try field(foreground,1)?.1,
               let bytes=try field(info,12)?.1,!bytes.isEmpty,bytes.count<256 {
                app=String(decoding:bytes,as:UTF8.self)
            }
            if let power=try field(payload,40)?.1 {
                awake=(try field(power,1)?.0 ?? 0) != 0
            }
            return nil
        }
        mutating func decide() throws -> Action {
            guard activated,let awake else{return .wait}
            // Android TV reports awake even while its system screensaver is
            // covering the previous app. WAKEUP dismisses that overlay.
            if !awake || app==ambient {
                if didWake || didLaunch {return .wait}
                didWake=true;app="";return .wake
            }
            if app==plex {return .ready}
            if app.isEmpty {
                if didWake && !didLaunch && !refreshed {return .refresh}
                return .wait
            }
            if !home.contains(app){throw ShieldProblem.otherApp}
            guard !didLaunch else{return .wait}
            didLaunch=true;return .launch
        }
    }
}
