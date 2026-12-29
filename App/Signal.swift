import Foundation

/// Test build for two single-track, FFmpeg-generated fMP4 init files.
/// Only the tested Main 10 PQ and single-substream JOC layouts are accepted.
enum Signal {
    enum Invalid: Error { case format }
    typealias Bytes = ArraySlice<UInt8>
    static func fields(_ body: Bytes) throws -> [String:Bytes] {
        var boxes = [String:Bytes]()
        var data = body
        while !data.isEmpty {
            guard data.count >= 8, boxes.count < 64 else { throw Invalid.format }
            let size = data.prefix(4).reduce(0) { ($0 << 8) | Int($1) }
            let tag = String(decoding: data.dropFirst(4).prefix(4), as: UTF8.self)
            // Extended lengths, duplicate children and size-zero boxes are out of scope.
            guard size >= 8, size <= data.count, boxes[tag] == nil else { throw Invalid.format }
            boxes[tag] = data.prefix(size).dropFirst(8)
            data = data.dropFirst(size)
        }
        return boxes
    }
    static func sample(_ data: Data, entry: String, skip: Int) throws -> [String:Bytes] {
        guard data.count <= 1_048_576 else { throw Invalid.format }
        var body = Array(data)[...]
        for tag in ["moov","trak","mdia","minf","stbl","stsd"] {
            guard let next = try fields(body)[tag] else { throw Invalid.format }
            body = next
        }
        guard body.prefix(8).elementsEqual([0,0,0,0,0,0,0,1]) else { throw Invalid.format }
        let entries = try fields(body.dropFirst(8))
        guard entries.count == 1, let payload = entries[entry], payload.count > skip else { throw Invalid.format }
        return try fields(payload.dropFirst(skip))
    }
    static func channels(_ data: Data) throws -> String {
        let audio = try sample(data,entry:"ec-3",skip:28)
        guard let dec3 = audio["dec3"], dec3.count == 7 else { throw Invalid.format }
        let b = Array(dec3)
        // One 48 kHz independent 5.1 substream, no dependent substreams.
        guard b[1]&7 == 0, b[2] == 0x20, b[3]&15 == 15, b[4] == 0,
              b[5] == 1, b[6] > 0 else { throw Invalid.format }
        return "\(b[6])/JOC"
    }
    static func videoTags(_ data: Data, requireDV: Bool) throws -> String {
        let v = try sample(data,entry:"hvc1",skip:78)
        guard let hv = v["hvcC"], hv.count >= 23,
              let colr = v["colr"], colr.count == 11,
              colr.prefix(10).elementsEqual([110,99,108,120,0,9,0,16,0,9]),
              v["dvcC"] == nil, v["dvwC"] == nil else { throw Invalid.format }
        let h = Array(hv)
        guard h[0] == 1, h[1]&0xdf == 2, h[12] > 0,
              h[17]&7 == 2, h[18]&7 == 2 else { throw Invalid.format }
        let tier = h[1]&32 == 0 ? "L" : "H"
        let flags = h[2..<6].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        var compat: UInt32 = 0
        for i in 0..<32 { compat = (compat << 1) | ((flags >> i) & 1) }
        var constraint = Array(h[6..<12])
        while constraint.last == 0 { constraint.removeLast() }
        let suffix = constraint.map { String(format:".%02x",Int($0)) }.joined()
        let base = "hvc1.2.\(String(compat,radix:16,uppercase:true)).\(tier)\(h[12])\(suffix)"
        var tags = "CODECS=\"\(base),ec-3\",VIDEO-RANGE=PQ"
        if let config = v["dvvC"] {
            guard requireDV, config.count == 24 else { throw Invalid.format }
            let d = Array(config)
            let level = (Int(d[2]&1) << 5) | Int(d[3] >> 3)
            guard d[0] == 1, d[1] == 0, d[2]>>1 == 8, d[3]&7 == 5,
                  d[4]>>4 == 1, (1...13).contains(level) else { throw Invalid.format }
            tags += String(format:",SUPPLEMENTAL-CODECS=\"dvh1.08.%02d/db1p\"",level)
        } else if requireDV { throw Invalid.format }
        return tags
    }
}
