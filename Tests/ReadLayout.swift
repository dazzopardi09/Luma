import AVFoundation
import AudioToolbox

@main struct ReadLayout {
    static func main() async throws {
        let asset = AVURLAsset(url:URL(fileURLWithPath:CommandLine.arguments[1]),options:[AVURLAssetPreferPreciseDurationAndTimingKey:true])
        let tracks = try await asset.loadTracks(withMediaType:.audio)
        guard let track=tracks.first, let fmt=try await track.load(.formatDescriptions).first,
              let asbd=CMAudioFormatDescriptionGetStreamBasicDescription(fmt)?.pointee else {exit(2)}
        var n=0
        let layout=CMAudioFormatDescriptionGetChannelLayout(fmt,sizeOut:&n)
        let tag=layout?.pointee.mChannelLayoutTag ?? 0
        print("Apple audio format",asbd.mFormatID, "channels",asbd.mChannelsPerFrame,"sampleRate",asbd.mSampleRate,"bits",asbd.mBitsPerChannel,"tag",tag, "Atmos_7_1_4",kAudioChannelLayoutTag_Atmos_7_1_4,"match",tag == kAudioChannelLayoutTag_Atmos_7_1_4)
        if asbd.mChannelsPerFrame==12 {
            guard asbd.mFormatID==kAudioFormatLinearPCM, asbd.mBitsPerChannel==24, asbd.mSampleRate==48000, tag == kAudioChannelLayoutTag_Atmos_7_1_4 else {exit(3)}
        }
        let reader=try AVAssetReader(asset:asset)
        let out=AVAssetReaderTrackOutput(track:track,outputSettings:nil)
        reader.add(out)
        reader.timeRange=CMTimeRange(start:.zero,duration:CMTime(seconds:120,preferredTimescale:48000))
        guard reader.startReading() else {exit(4)}
        var samples=0, gaps=0
        let expected = CommandLine.arguments.count==3 ? try FileHandle(forReadingFrom:URL(fileURLWithPath:CommandLine.arguments[2])):nil
        defer { try? expected?.close() }
        var matched=0
        var end:CMTime?
        while let b=out.copyNextSampleBuffer(){
            if b.numSamples==0 {continue}
            if let end, abs(CMTimeGetSeconds(end-b.presentationTimeStamp)) > 0.000011 { gaps += 1 }
            if let expected {
                guard let block=b.dataBuffer else {exit(6)}
                let count=CMBlockBufferGetDataLength(block)
                var data=Data(count:count)
                let status=data.withUnsafeMutableBytes {CMBlockBufferCopyDataBytes(block,atOffset:0,dataLength:count,destination:$0.baseAddress!)}
                guard status==0, data == (try expected.read(upToCount:count)) else {exit(7)}
                matched += count
            }
            samples += b.numSamples
            end=b.presentationTimeStamp+b.duration
        }
        print("Apple reader samples",samples,"matched bytes",matched,"gaps",gaps,"complete",reader.status == .completed)
        guard samples>0, reader.status == .completed, gaps==0 else {exit(5)}
    }
}
