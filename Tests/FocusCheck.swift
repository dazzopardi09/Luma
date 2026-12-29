import Foundation
import AVFoundation

@main enum FocusCheck {
    static func main() throws {
        let wave = FocusFeedback.wave
        precondition(wave.count == 5804)
        let reader = try AVAudioPlayer(data:wave, fileTypeHint:AVFileType.wav.rawValue)
        precondition(reader.numberOfChannels == 1 && abs(reader.duration-0.060) < 0.0001)
        precondition(reader.format.sampleRate == 48000)
        var samples = [Double]()
        for i in stride(from:44,to:wave.count,by:2) {
            let value=Int16(bitPattern:UInt16(wave[i]) | (UInt16(wave[i+1]) << 8))
            samples.append(Double(value) / 32768)
        }
        let peak = samples.map { abs($0) }.max()!
        let rms = sqrt(samples.reduce(0) { $0 + $1 * $1 } / Double(samples.count))
        precondition(samples.first == 0 && samples.last == 0 && peak > 0.09 && peak < 0.16)
        precondition(rms > 0.025 && rms < 0.065)
        print(String(format:"PCM decode OK, 48 kHz mono, 60 ms, peak %.1f dBFS, RMS %.1f dBFS",20*log10(peak),20*log10(rms)))
        var sounds = FocusFeedback()
        func step(_ a:LibraryFocus,_ b:LibraryFocus,_ t:Double,_ on:Bool=true,_ active:Bool=true)->Bool {
            sounds.shouldPlay(from:a,to:b,enabled:on,active:active,now:t)
        }
        precondition(!step(.sidebar(0),.sidebar(0),0))
        precondition(!step(.toolbar,.tile(0,0),0,false))
        precondition(!step(.toolbar,.tile(0,0),0,true,false))
        precondition(step(.toolbar,.tile(0,0),0))
        precondition(!step(.tile(0,0),.tile(0,1),0.04))
        precondition(step(.tile(0,1),.tile(1,1),0.1))
        let path:[LibraryFocus] = [.tile(1,1),.sidebar(0),.sidebar(1),.menu(0),.menu(1),.source(0),.source(1),.action(0),.action(1),.season(0),.season(1),.episode(0),.episode(1)]
        var time = 1.0
        for (a,b) in zip(path,path.dropFirst()) {
            precondition(!step(a,a,time))
            precondition(step(a,b,time))
            time += 0.125
        }
        for n in 0..<240 {
            precondition(step(.tile(0,n),.tile(0,n+1),time))
            time += n < 4 ? 0.160 : 0.125
        }
        print("Gate OK, inactive, muted, edges, burst suppression, 12 transitions, 240 hold steps")
    }
}
