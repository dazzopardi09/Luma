import SwiftUI
import Security
import AVKit
import CryptoKit

struct Entry: Identifiable {
    let name:String
    let folder:Bool
    var id:String {name}
}
struct Access:Codable {
    var host="",share="",path="",user="",password=""
    static let query:[String:Any]=[kSecClass as String:kSecClassGenericPassword,
        kSecAttrService as String:"Luma.SMB", kSecAttrAccount as String:"LastServer"]
    static func load()->Access {
        var q=query;q[kSecReturnData as String]=true
        var result:CFTypeRef?
        if SecItemCopyMatching(q as CFDictionary,&result)==errSecSuccess,let bytes=result as? Data,
           let value=try? JSONDecoder().decode(Access.self,from:bytes){return value}
        if let url=Bundle.main.url(forResource:"Server",withExtension:"plist"),let data=try? Data(contentsOf:url),
           let d=try? PropertyListDecoder().decode([String:String].self,from:data){
            return Access(host:d["host"] ?? "",share:d["share"] ?? "",path:d["path"] ?? "")
        }
        return Access()
    }
    func save()->Bool {
        guard let data=try? JSONEncoder().encode(self) else {return false}
        let fields:[String:Any]=[kSecValueData as String:data,kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let status=SecItemUpdate(Self.query as CFDictionary,fields as CFDictionary)
        if status==errSecItemNotFound {
            return SecItemAdd(Self.query.merging(fields){$1} as CFDictionary,nil)==errSecSuccess
        }
        return status==errSecSuccess
    }
    static func forget(){SecItemDelete(query as CFDictionary)}
    func source()->MediaSource {
        let s=MediaSource()
        s.host=host;s.share=share;s.user=user.isEmpty ? "guest":user;s.password=password
        return s
    }
}
final class Stream:Identifiable {
    let id=UUID()
    let source:MediaSource
    let folder:URL
    let server:Loopback
    let key:String
    let path:String
    var nativeURL:URL?
    var playbackURL:URL? {
        if let url=nativeURL {return url}
        guard let url=server.url else {return nil}
        return source.separateAudio ? url.deletingLastPathComponent().appendingPathComponent("index.m3u8") : url
    }
    // Read and written only on the main actor.
    var resumeSession=ResumeSession()
    init(source:MediaSource,key:String,path:String) throws {
        self.source=source;self.key=key;self.path=path
        folder=PlaybackCache.shared.directory(for:id)
        server=try Loopback(folder:folder,audioConsumed:{ [weak source] n in source?.consumedAudio(n) }){
            [weak source] n in source?.consumed(n)
        }
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    }
    func stop(){
        source.stop();server.stop()
    }
    deinit {stop();PlaybackCache.shared.discard(id)}
}
@MainActor final class Library:ObservableObject {
    @Published var access=Access.load()
    @Published var links=false
    @Published var address=""
    private var link:MediaLink?
    func openLink(){
        guard let parsed=MediaLink(address) else {
            warning="Use a direct HTTPS link ending in .mkv, .mp4, .m4v, .mov or .m3u8.";return
        }
        warning=nil
        address=""
        if parsed.repack {
            link=parsed
            open(Entry(name:parsed.name,folder:false))
        } else {
            do {
                let job=try Stream(source: MediaSource(),key:"",path:"")
                job.nativeURL=parsed.url;current=job
            } catch {warning="Could not open the player."}
        }
    }
    @Published var remember=true
    @Published var entries:[Entry]=[]
    @Published var directory:String?
    @Published var selected:Entry?
    @Published var busy:String?
    @Published var warning:String?
    @Published var current:Stream?
    @Published var progress=0.0
    @Published var offset=0
    @Published var compatible=false
    @Published var hdr=false
    @Published var audioDetails=""
    private var inspection:MediaSource?
    private var combinedOnly=false
    private var listing:MediaSource?
    private var opening:Stream?
    private var generation=UUID()
    private var path:String { [directory ?? "",selected?.name ?? ""].filter{!$0.isEmpty}.joined(separator:"/") }
    private var key:String {
        let data=Data((link.map{$0.url.absoluteString} ?? [access.host,access.share,access.user,path].joined(separator:"\n")).utf8)
        return "resume."+SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()
    }
    var canResume:Bool {progress>=ResumePolicy.minimum}
    func browse(_ newPath:String,signingIn:Bool=false) {
        let params=access
        guard !params.host.isEmpty,!params.share.isEmpty,!params.host.contains("/"),!params.host.contains("@"),
              !params.share.contains("/"),!newPath.split(separator:"/").contains("..") else {
            warning="Enter a host name or local IP, share name and optional folder.";return
        }
        listing?.stop()
        let request=params.source()
        listing=request
        let token=UUID();generation=token;busy="Opening folder";warning=nil
        Task {
            let loaded=await Task.detached(priority:.userInitiated){ ()->[Entry]? in
                guard let list=request.list(newPath) else { return nil }
                return list.compactMap { item -> Entry? in
                    guard let name=item["name"] as? String,let folder=item["folder"] as? Bool else {return nil}
                    return Entry(name:name,folder:folder)
                }.sorted { $0.folder != $1.folder ? $0.folder : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            }.value
            guard generation==token else {return}
            listing=nil;busy=nil
            guard let loaded else { warning="Couldn’t open this folder. Check the share, account and Local Network permission.";return }
            if signingIn {
                if remember {if !params.save(){warning="Connected for this session. Keychain save failed."}}
                else { Access.forget() }
            }
            selected=nil;entries=loaded;directory=newPath
        }
    }
    func open(_ entry:Entry){
        if entry.folder {
            browse([directory ?? "",entry.name].filter{!$0.isEmpty}.joined(separator:"/"))
        } else {
            selected=entry;warning=nil;audioDetails="";combinedOnly=false
            progress=ResumePolicy.restored(UserDefaults.standard.double(forKey:key))
            offset=ResumePolicy.boundedDelay(UserDefaults.standard.integer(forKey:key+".delay"))
            hdr=UserDefaults.standard.bool(forKey:key+".base")
            compatible=UserDefaults.standard.bool(forKey:key+".compat")
        }
    }
    func back(){
        warning=nil
        if busy != nil { close();return }
        if selected != nil {selected=nil;link=nil;return}
        if let d=directory,!d.isEmpty {browse(d.split(separator:"/").dropLast().joined(separator:"/"))}
        else {directory=nil;entries=[]}
    }
    func rememberTime(_ job:Stream,_ seconds:Double) {
        guard !job.key.isEmpty,current?.id==job.id,
              let pos=job.resumeSession.checkpoint(elapsed:seconds,origin:job.source.origin,
                    duration:job.source.duration) else {return}
        progress=pos
        UserDefaults.standard.set(pos,forKey:job.key)
    }
    func finished(_ job:Stream,_ seconds:Double) {
        guard !job.key.isEmpty,current?.id==job.id else {return}
        // A normal end for an unknown-length playlist cannot distinguish
        // a complete film from a truncated source. Keep the last checkpoint.
        guard job.source.duration != 0 else {return}
        guard ResumePolicy.reachedEnd(elapsed:seconds,origin:job.source.origin,
                                      duration:job.source.duration) else {
            rememberTime(job,seconds)
            if job.source.separateAudio {combinedOnly=true}
            warning="The movie ended early. Check the source and try again."
            return
        }
        UserDefaults.standard.removeObject(forKey:job.key)
        progress=0
    }
    func checkAudio(){
        guard selected != nil,busy==nil,current==nil else {return}
        let src=link==nil ? access.source():MediaSource()
        src.fileURL=link?.url
        src.preferCompatible=compatible
        src.checkBitstream=true
        let file=path,token=UUID()
        generation=token;inspection=src;busy="Checking audio without playback";warning=nil;audioDetails=""
        Task {
            let error=await Task.detached(priority:.userInitiated){
                src.play(file,folder:"",hdrOnly:false,start:0)
            }.value
            guard token==generation else{return}
            inspection=nil;busy=nil
            if error.isEmpty {audioDetails=src.audioPath} else {warning=error}
        }
    }
    // Retry packaging once, before a player is presented. Keep the same
    // soundtrack preference and bookmark. No retry after user cancellation.
    private func retryCombined(_ job:Stream,resume:Bool) -> Bool {
        guard opening?.id==job.id, job.source.separateAudio, !combinedOnly else {return false}
        combinedOnly=true
        close()
        play(resume:resume)
        return true
    }
    func playerFailed(_ job:Stream) {
        guard current?.id==job.id else {return}
        if job.source.separateAudio {
            combinedOnly=true
            warning="Playback stopped. Try again to use the same soundtrack in a single stream."
        } else {
            warning=job.nativeURL==nil ? "Playback failed. Try compatible audio or HDR10." : "The system player could not open this link."
        }
        close()
    }
    func play(resume:Bool) {
        guard let _=selected,busy==nil,current==nil else {return}
        warning=nil
        let src=link==nil ? access.source():MediaSource()
        src.fileURL=link?.url
        offset=ResumePolicy.boundedDelay(offset)
        src.offsetMS=Int32(offset);src.preferCompatible=compatible
        #if LUMA_SPLIT_JOC
        src.allowSeparateAudio = !combinedOnly
        #endif
        let job:Stream
        do {job=try Stream(source:src,key:key,path:path)}
        catch {warning="Couldn’t allocate playback cache.";return}
        UserDefaults.standard.set(offset,forKey:key+".delay")
        UserDefaults.standard.set(hdr,forKey:key+".base")
        UserDefaults.standard.set(compatible,forKey:key+".compat")
        job.resumeSession=ResumeSession(saved:resume ? progress : 0)
        opening=job;busy="Reading movie"
        let start=resume ? max(0,progress-3):0,base=hdr
        job.server.start()
        Task.detached(priority:.userInitiated){
            let reason=src.play(job.path,folder:job.folder.path,hdrOnly:base,start:start)
            await MainActor.run {
                if !reason.isEmpty && (self.opening?.id==job.id || self.current?.id==job.id){
                    if self.retryCombined(job,resume:resume) {return}
                    if job.source.separateAudio {self.combinedOnly=true}
                    self.warning=reason; self.close()
                }
            }
        }
        Task {
            for _ in 0..<240 {
                guard opening?.id==job.id else {return}
                let state = await Task.detached(priority:.userInitiated) {
                    Rendition.prepare(folder:job.folder,split:src.separateAudio,picture:src.picture,
                                      language:src.audioLanguage,width:src.videoWidth,height:src.videoHeight,
                                      fps:src.frameRate)
                }.value
                guard opening?.id==job.id else {return}
                if state == .retryCombined, retryCombined(job,resume:resume) {return}
                if state == .ready,job.playbackURL != nil {
                    audioDetails=src.audioPath;current=job; opening=nil; busy=nil;return
                }
                if src.channels>0 {busy="Buffering  ·  \(src.channels) channels"}
                try? await Task.sleep(nanoseconds:200000000)
            }
            if retryCombined(job,resume:resume) {return}
            if opening?.id==job.id {warning="Playback timed out. Check the server or try compatible audio.";close()}
        }
    }
    func close(){
        generation=UUID();listing?.stop();listing=nil
        inspection?.stop();inspection=nil
        opening?.stop();opening=nil;current?.stop();current=nil;busy=nil
    }
}
