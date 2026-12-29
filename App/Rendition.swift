import Foundation

/// Restricted to Luma's own fMP4 playlists and private per-stream directory.
/// Raw file metadata must never be interpolated as a path or playlist attribute.
enum Rendition {
    // Updated only on the loopback queue, after Network has processed a
    // response body. Partial probes and HEAD requests cannot release a track.
    struct Receipts {
        private var pending:[Int32:[Range<UInt64>]]=[:]
        private var latest:Int32 = -1
        mutating func note(_ id:Int32,range:Range<UInt64>,size:UInt64)->Bool {
            guard id>latest, !range.isEmpty, range.upperBound<=size else {return false}
            var merged=[Range<UInt64>]()
            for span in ((pending[id] ?? [])+[range]).sorted(by:{$0.lowerBound<$1.lowerBound}){
                if let last=merged.last,span.lowerBound<=last.upperBound {
                    merged[merged.count-1]=last.lowerBound..<max(last.upperBound,span.upperBound)
                } else {merged.append(span)}
            }
            if merged.count==1 && merged[0]==0..<size {
                latest=id
                pending=pending.filter{$0.key>id}
                return true
            }
            if merged.count<=128 && (pending[id] != nil || pending.count<24) {pending[id]=merged}
            return false
        }
    }
    enum State: Equatable { case waiting, ready, retryCombined }
    static func segment(_ name: String) -> (audio: Bool, number: Int32)? {
        for prefix in ["play","part0_","part1_"] where name.hasPrefix(prefix) && name.hasSuffix(".m4s") {
            guard let index = Int32(name.dropFirst(prefix.count).dropLast(4)), index >= 0,
                  name == "\(prefix)\(index).m4s" else { return nil }
            return (prefix == "part1_",index)
        }
        return nil
    }
    static func playlist(_ name: String) -> Bool {
        ["play.m3u8","index.m3u8","track0.m3u8","track1.m3u8"].contains(name)
    }
    static func initialization(_ name: String) -> Bool {
        ["init.mp4","init_0.mp4","init_1.mp4"].contains(name)
    }
    static func language(_ raw: String) -> String {
        (2...3).contains(raw.utf8.count) && raw.utf8.allSatisfy { (97...122).contains($0) } ? raw : "und"
    }

    // The audio and video muxers round their segment lengths independently.
    // Use one immutable target for both playlists across window changes.
    static let target = 6
    static func normalized(_ list:String) throws -> String {
        var lines = list.components(separatedBy:"\n")
        var found = false
        for (i,line) in lines.enumerated() {
            if line.hasPrefix("#EXT-X-TARGETDURATION:") {
                guard !found else { throw Signal.Invalid.format }
                lines[i] = "#EXT-X-TARGETDURATION:\(target)"
                found = true
            } else if line.hasPrefix("#EXTINF:") {
                guard let seconds=Double(line.dropFirst(8).prefix{$0 != ","}),
                      seconds.isFinite, seconds>0, seconds.rounded()<=Double(target)
                    else { throw Signal.Invalid.format }
            }
        }
        guard found else {throw Signal.Invalid.format}
        return lines.joined(separator:"\n")
    }

    // Estimate only from complete segments available at startup. The local
    // server uses one variant, so this isn't an adaptive bitrate ladder.
    static func peak(_ folder: URL, _ playlist: String, audio: Bool) throws -> Int {
        var duration: Double?
        var maximum = 0.0
        for line in playlist.split(separator:"\n") {
            if line.hasPrefix("#EXTINF:") {
                guard duration == nil, let value = Double(line.dropFirst(8).prefix { $0 != "," }),
                      value.isFinite, value > 0, value <= 600 else { throw Signal.Invalid.format }
                duration = value
            } else if !line.hasPrefix("#") {
                let name = String(line)
                guard let seconds = duration, name.hasPrefix(audio ? "part1_" : "part0_"),
                      segment(name) != nil else { throw Signal.Invalid.format }
                let attrs = try FileManager.default.attributesOfItem(atPath:folder.appendingPathComponent(name).path)
                guard let size = attrs[.size] as? NSNumber, size.doubleValue > 0 else { throw Signal.Invalid.format }
                maximum = max(maximum, 8 * size.doubleValue / seconds)
                duration = nil
            }
        }
        guard duration == nil, maximum > 0, maximum < 2_000_000_000 else { throw Signal.Invalid.format }
        return Int(ceil(maximum))
    }
    static func load(_ folder: URL, name: String, limit: Int) throws -> Data {
        let handle = try FileHandle(forReadingFrom: folder.appendingPathComponent(name))
        defer { try? handle.close() }
        guard let data = try handle.read(upToCount:limit+1), data.count <= limit else { throw Signal.Invalid.format }
        return data
    }
    static func prepare(folder: URL, split: Bool, picture: Int32, language code: String,
                        width: Int32, height: Int32, fps: Double) -> State {
        let names = split ? ["track0.m3u8","track1.m3u8"] : ["play.m3u8"]
        var lists = [String]()
        for name in names {
            guard let bytes = try? load(folder,name:name,limit:65536),
                  let list = String(data:bytes,encoding:.utf8),
                  list.hasPrefix("#EXTM3U\n"),
                  list.components(separatedBy:"#EXTINF:").count >= (split ? 7 : 5) || list.contains("#EXT-X-ENDLIST")
                  else { return .waiting }
            lists.append(list)
        }
        guard split else { return .ready }
        do {
            guard [10,81].contains(picture), (1...8192).contains(width), (1...4320).contains(height),
                  fps.isFinite, fps>0, fps<=60.1 else { return .retryCombined }
            for list in lists { _ = try normalized(list) }
            let tags = try Signal.videoTags(load(folder,name:"init_0.mp4",limit:1048576),requireDV:picture==81)
            let channels = try Signal.channels(load(folder,name:"init_1.mp4",limit:1048576))
            let rate = try peak(folder,lists[0],audio:false) + peak(folder,lists[1],audio:true)
            let frame = String(format:"%.3f",locale:Locale(identifier:"en_US_POSIX"),fps)
            let manifest = """
            #EXTM3U
            #EXT-X-VERSION:7
            #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",NAME="Soundtrack",LANGUAGE="\(language(code))",AUTOSELECT=YES,DEFAULT=YES,CHANNELS="\(channels)",URI="track1.m3u8"
            #EXT-X-STREAM-INF:BANDWIDTH=\(rate),RESOLUTION=\(width)x\(height),FRAME-RATE=\(frame),\(tags),AUDIO="audio"
            track0.m3u8

            """
            try Data(manifest.utf8).write(to:folder.appendingPathComponent("index.m3u8"),options:.atomic)
            return .ready
        } catch { return .retryCombined }
    }
}
