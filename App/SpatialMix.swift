import Foundation
import TrueHD

// Only Luma's remux thread calls this instance. No speaker I/O. A new instance
// owns each source, including seeks. The original TrueHD stream stays on Plex.
typealias PCMWrite = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<UInt8>?, Int32, Int64) -> Int32

private final class SpatialMix {
    let decoder: TrueHDObjectAudioDecoder
    let layout = SpatialSpeakerLayout.l714
    let planes: [UnsafeMutablePointer<Float>]
    var limiter = PeakLimiter(sampleRate: 48000)
    var renderer: ObjectAudioRenderer?
    var generation = -1
    var firstPTS: Int64?
    var expected: Int64?
    var start: Int64 = 0
    var frames = 0
    var updates = 0
    var objects = 0
    var noOutput = 0
    var raw = [UInt8](repeating:0, count: 1024 * 36)
    enum Fault: Error { case malformed, sync, output, unsupported }

    init() throws {
        guard truehd_atmos_api_version() == 2 else { throw Fault.unsupported }
        decoder = try TrueHDObjectAudioDecoder()
        planes = (0..<12).map { _ in UnsafeMutablePointer<Float>.allocate(capacity:1024) }
    }
    deinit { for p in planes { p.deallocate() } }

    func flush(_ context: UnsafeMutableRawPointer, _ send: PCMWrite) throws {
        guard frames > 0 else { return }
        limiter.process(planes,frameCount:frames)
        try raw.withUnsafeMutableBufferPointer { buf in
            var n = 0
            for i in 0..<frames {
                for channel in planes {
                    let x = channel[i]
                    guard x.isFinite, x >= -1, x < 1 else { throw Fault.malformed }
                    let v = Int32((x * 8388608).rounded())
                    guard v <= 8388607 else { throw Fault.malformed }
                    buf[n] = UInt8(truncatingIfNeeded:v)
                    buf[n+1] = UInt8(truncatingIfNeeded:v >> 8)
                    buf[n+2] = UInt8(truncatingIfNeeded:v >> 16)
                    n += 3
                }
            }
            guard send(context,buf.baseAddress,Int32(frames),start) == 0 else { throw Fault.output }
        }
        frames = 0
    }

    func feed(_ data: UnsafePointer<UInt8>?, _ size: Int32, _ pts: Int64,
              _ context: UnsafeMutableRawPointer, _ send: PCMWrite) throws {
        if let data {
            guard size > 0, size <= 1048576 else { throw Fault.malformed }
            if firstPTS == nil {
                guard pts >= 0, pts <= Int64(Int32.max)*48000 else { throw Fault.sync }
                firstPTS = pts
            }
            if let n = expected, let firstPTS, pts >= 0, abs(pts - firstPTS - n) > 4800 {
                throw Fault.sync
            }
            try decoder.push(UnsafeRawBufferPointer(start:data,count:Int(size)))
            noOutput += 1
        } else { decoder.releaseHeldBlocks() }
        while let b = try decoder.nextBlock() {
            guard b.sampleRate == 48000, (1...1024).contains(b.frameCount),
                  !b.roles.isEmpty, b.roles.count == b.planes.count,
                  let firstPTS, b.inputFrameOffset >= 0, b.inputFrameOffset < Int64(Int32.max)*48000
                  else { throw Fault.malformed }
            if let n = expected, n != b.inputFrameOffset { throw Fault.sync }
            if renderer == nil || generation != b.configurationGeneration {
                renderer = ObjectAudioRenderer(layout:layout, roles:b.roles)
                generation = b.configurationGeneration
                objects = max(objects,b.roles.filter{$0 == .object}.count)
            } else if b.isDiscontinuity { renderer?.markDiscontinuity() }
            guard let renderer else { throw Fault.malformed }
            if frames + b.frameCount > 1024 { try flush(context,send) }
            if frames == 0 { start = firstPTS + b.inputFrameOffset }
            renderer.render(inputs:b.planes,frameCount:b.frameCount,updates:b.updates,outputs:planes.map{$0+frames})
            frames += b.frameCount
            updates += b.updates.count
            noOutput = 0
            expected = b.inputFrameOffset + Int64(b.frameCount)
        }
        guard noOutput <= 1200 else { throw Fault.sync }
        if data == nil {
            guard expected != nil, updates > 0 else { throw Fault.unsupported }
            try flush(context,send)
            // AVAssetReader can stop before the very last audio packet of
            // fragmented MP4. End with a single silent frame so even a reader
            // that omits this packet has every rendered source sample.
            guard let anchor=firstPTS, let total=expected else {throw Fault.sync}
            let tail=[UInt8](repeating:0,count:36)
            guard tail.withUnsafeBufferPointer({send(context,$0.baseAddress,1,anchor+total)}) == 0 else {throw Fault.output}
            #if LUMA_FIXTURE
            print("object_slots=\(objects) metadata_updates=\(updates) limited_frames=\(limiter.takeLimitedFrames().frames)")
            #endif
        }
    }
}
@_cdecl("luma_spatial_new")
func makeMix() -> UnsafeMutableRawPointer? {
    guard let mix = try? SpatialMix() else { return nil }
    return Unmanaged.passRetained(mix).toOpaque()
}
@_cdecl("luma_spatial_drop")
func freeMix(_ opaque: UnsafeMutableRawPointer) {
    Unmanaged<SpatialMix>.fromOpaque(opaque).release()
}
@_cdecl("luma_spatial_feed")
func pushMix(_ opaque:UnsafeMutableRawPointer,_ data:UnsafePointer<UInt8>?,_ count:Int32,_ pts:Int64,
             _ context:UnsafeMutableRawPointer,_ send:PCMWrite) -> Int32 {
    do {
        try Unmanaged<SpatialMix>.fromOpaque(opaque).takeUnretainedValue().feed(data,count,pts,context,send)
        return 0
    } catch {
        #if LUMA_FIXTURE
        print("Spatial decode stopped",error)
        #endif
        return -1
    }
}
