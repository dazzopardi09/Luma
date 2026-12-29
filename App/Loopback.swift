import Foundation
import Network

/// AVPlayer requires an HTTP origin for HLS. This listener is confined to the device.
final class Loopback {
    private let listener: NWListener
    private let folder: URL
    private let queue = DispatchQueue(label: "app.luma.loopback")
    private let key = UUID().uuidString
    private let consumed: (Int32) -> Void
    private let audioConsumed: (Int32) -> Void
    private var videoReceipts = Rendition.Receipts()
    private var audioReceipts = Rendition.Receipts()
    private var clients: [ObjectIdentifier: NWConnection] = [:]

    init(folder: URL, audioConsumed: @escaping (Int32) -> Void = {_ in},
         consumed: @escaping (Int32) -> Void) throws {
        self.audioConsumed = audioConsumed
        self.folder = folder
        self.consumed = consumed
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        params.requiredInterfaceType = .loopback
        listener = try NWListener(using: params)
    }
    func start() {
        listener.newConnectionHandler = { [weak self] connection in
            guard let self, self.clients.count < 16 else {connection.cancel(); return}
            let id = ObjectIdentifier(connection)
            self.clients[id] = connection
            connection.stateUpdateHandler = { [weak self] state in
                switch state {
                case .cancelled, .failed: self?.clients.removeValue(forKey:id)
                default: break
                }
            }
            connection.start(queue:self.queue)
            self.receive(connection,Data())
            self.queue.asyncAfter(deadline:.now()+40) { [weak connection] in connection?.cancel() }
        }
        listener.start(queue:queue)
    }
    func stop() {
        listener.cancel()
        queue.async { [weak self] in
            self?.clients.values.forEach { $0.cancel() }
            self?.clients.removeAll()
        }
    }
    deinit { listener.cancel() }
    var url: URL? {
        guard let port=listener.port, port.rawValue != 0 else {return nil}
        return URL(string:"http://127.0.0.1:\(port.rawValue)/\(key)/play.m3u8")
    }
    private func receive(_ c:NWConnection, _ first:Data) {
        c.receive(minimumIncompleteLength:1,maximumLength:8192) { [weak self] packet,_,done,error in
            guard let self,let packet,error==nil,first.count+packet.count<=16384 else {c.cancel();return}
            let request = first + packet
            if request.range(of:Data("\r\n\r\n".utf8)) == nil {
                if done {c.cancel()} else {self.receive(c,request)}
                return
            }
            self.reply(c,String(decoding:request,as:UTF8.self))
        }
    }
    private func reply(_ c:NWConnection,_ request:String) {
        let lines=request.components(separatedBy:"\r\n")
        let fields=lines[0].split(separator:" ")
        let prefix="/"+key+"/"
        guard fields.count==3,["GET","HEAD"].contains(String(fields[0])),fields[1].hasPrefix(prefix) else {c.cancel();return}
        let name=String(fields[1].dropFirst(prefix.count))
        let part=Rendition.segment(name)
        let playlist=Rendition.playlist(name)
        guard playlist || Rendition.initialization(name) || part != nil else {c.cancel();return}
        let file=folder.appendingPathComponent(name)
        let head=fields[0]=="HEAD"
        do {
            if playlist {
                var manifest=try String(contentsOf:file,encoding:.utf8)
                if name=="track0.m3u8" || name=="track1.m3u8" {
                    manifest=try Rendition.normalized(manifest)
                }
                if manifest.contains("#EXT-X-MEDIA-SEQUENCE:0\n") {
                    manifest=manifest.replacingOccurrences(of:"#EXTM3U\n",with:"#EXTM3U\n#EXT-X-START:TIME-OFFSET=0.0,PRECISE=YES\n")
                }
                let bytes=Data(manifest.utf8)
                var response=header("200 OK","application/vnd.apple.mpegurl",UInt64(bytes.count))
                if !head {response.append(bytes)}
                send(c,response)
                return
            }
            let handle=try FileHandle(forReadingFrom:file)
            let count=try handle.seekToEnd()
            var start:UInt64=0,end=count
            var status="200 OK",extra="Accept-Ranges: bytes\r\n"
            if let r=lines.first(where:{$0.lowercased().hasPrefix("range:")}) {
                let range=r.lowercased().components(separatedBy:"bytes=").last?.split(separator:"-",omittingEmptySubsequences:false) ?? []
                guard range.count==2,let low=UInt64(range[0]),low<count else {send(c,header("416 Range Not Satisfiable","text/plain",0));return}
                start=low
                if let hi=UInt64(range[1]),hi<count {end=hi+1}
                guard end>start else {c.cancel();return}
                status="206 Partial Content";extra+="Content-Range: bytes \(start)-\(end-1)/\(count)\r\n"
            }
            try handle.seek(toOffset:start)
            let length=end-start
            let audio = name=="init_1.mp4" || part?.audio==true
            let data=header(status,audio ? "audio/mp4" : "video/mp4",length,extra)
            if head {send(c,data);return}
            let range = start..<end
            c.send(content:data,completion:.contentProcessed { [weak self] error in
                guard error==nil,let self else {c.cancel();return}
                self.pump(c,handle,length){ [weak self] in
                    // HEAD, a cancelled transfer or a partial probe must not
                    // advance eviction of a combined audio/video segment.
                    guard let self,let part else {return}
                    if part.audio {
                        if self.audioReceipts.note(part.number,range:range,size:count) {self.audioConsumed(part.number)}
                    } else if self.videoReceipts.note(part.number,range:range,size:count) {
                        self.consumed(part.number)
                    }
                }
            })
        } catch { send(c,header("404 Not Found","text/plain",0)) }
    }
    private func header(_ status:String,_ type:String,_ length:UInt64,_ extra:String="")->Data {
        Data("HTTP/1.1 \(status)\r\nConnection: close\r\nContent-Type: \(type)\r\nContent-Length: \(length)\r\nCache-Control: no-store\r\n\(extra)\r\n".utf8)
    }
    private func pump(_ c:NWConnection,_ file:FileHandle,_ remaining:UInt64,_ sent:@escaping ()->Void) {
        if remaining==0 {sent();c.cancel();return}
        guard remaining>0, let data=try? file.read(upToCount:Int(min(remaining,262144))),!data.isEmpty else {c.cancel();return}
        c.send(content:data,completion:.contentProcessed { [weak self] error in
            guard error==nil,let self else {c.cancel();return}
            self.pump(c,file,remaining-UInt64(data.count),sent)
        })
    }
    private func send(_ c:NWConnection,_ content:Data){
        c.send(content:content,completion:.contentProcessed {_ in c.cancel()})
    }
}
