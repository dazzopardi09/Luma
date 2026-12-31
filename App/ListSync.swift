import Foundation
import Security

struct SharedBookmark:Codable {
    let ref:ListReference
    let card:ListingCard?
    init(_ ref:ListReference,cards:[ListingCard]) {
        self.ref=ref
        card=ref.isOnlineItem ? cards.first{"discover."+$0.key==ref.key && $0.kind==ref.kind}:nil
    }
    var valid:Bool {
        if ref.isLocalItem {return card==nil}
        guard ref.isOnlineItem,let t=card?.title else{return false}
        return ref.matches(t)
    }
}
struct ListEdit:Codable {
    let key:String,add:Bool
    let entry:SharedBookmark?
}
struct ListBatch:Codable {
    let device:String,serial:Int,changes:[ListEdit]
}
struct ListUpload:Codable {
    let server:String
    let seed:[SharedBookmark]
    let batch:ListBatch?
}
struct ListReply:Codable {
    let server:String,items:[SharedBookmark],revision:Int,accepted:Int
}

// Persist the exact request until acknowledged. Later edits go behind it, so
// retrying after a lost reply never repeats a previously applied change.
struct ListJournal:Codable {
    var device=UUID().uuidString
    var serial=0
    var imported=false
    var waiting:ListBatch?
    var queued=[ListEdit]()
    var dirty:Bool {waiting != nil || !queued.isEmpty}
    mutating func change(_ item:Title,add:Bool){
        let ref=ListReference(item)
        queued.removeAll{$0.key==ref.key}
        queued.append(ListEdit(key:ref.key,add:add,entry:add ? SharedBookmark(ref,cards:item.online ? [ListingCard(item)]:[]):nil))
    }
    mutating func prepare(_ server:String,list:PersonalList,cards:[ListingCard]) ->ListUpload{
        if waiting==nil && !queued.isEmpty {
            serial+=1
            waiting=ListBatch(device:device,serial:serial,changes:Array(queued.prefix(200)))
            queued.removeFirst(waiting!.changes.count)
        }
        let seed=imported ? []:list.refs.map{SharedBookmark($0,cards:cards)}.filter{$0.valid}
        return ListUpload(server:server,seed:seed,batch:waiting)
    }
    mutating func accept(_ reply:ListReply,server:String)throws->[SharedBookmark] {
        guard reply.server==server,reply.revision>=0,reply.accepted==(waiting?.serial ?? 0),
              reply.items.allSatisfy(\.valid),Set(reply.items.map{$0.ref.key}).count==reply.items.count else{throw PlexProblem.invalid}
        var entries=reply.items
        for edit in queued {
            entries.removeAll{$0.ref.key==edit.key}
            if let entry=edit.entry {entries.insert(entry,at:0)}
        }
        waiting=nil;imported=true
        return entries
    }
}

// A private build can carry the public certificate from its trusted Luma Web
// installation. Never send a Plex token to an unpinned endpoint or a redirect.
final class ListConnection:NSObject,URLSessionDelegate,URLSessionTaskDelegate,@unchecked Sendable {
    let certificate:Data,host:String
    static let bundled:Data? = Bundle.main.url(forResource:"LumaList",withExtension:"cer").flatMap{try? Data(contentsOf:$0)}
    static func certificate(for server:PlexServer)->Data? {
        guard server.viewer==nil else{return nil}
        return UserDefaults.standard.data(forKey:"plex."+server.scope+".listCertificate") ?? bundled
    }
    init(certificate:Data,host:String){self.certificate=certificate;self.host=host}
    func urlSession(_ session:URLSession,didReceive challenge:URLAuthenticationChallenge,
                    completionHandler:@escaping(URLSession.AuthChallengeDisposition,URLCredential?)->Void){
        let space=challenge.protectionSpace
        guard space.authenticationMethod==NSURLAuthenticationMethodServerTrust,space.host==host,space.port==8850,
              let trust=space.serverTrust,let anchor=SecCertificateCreateWithData(nil,certificate as CFData),
              let chain=SecTrustCopyCertificateChain(trust) as? [SecCertificate],let leaf=chain.first,
              SecCertificateCopyData(leaf) as Data==certificate,
              SecTrustSetAnchorCertificates(trust,[anchor] as CFArray)==errSecSuccess,
              SecTrustSetAnchorCertificatesOnly(trust,true)==errSecSuccess,
              SecTrustSetPolicies(trust,SecPolicyCreateSSL(true,host as CFString))==errSecSuccess,
              SecTrustEvaluateWithError(trust,nil) else{completionHandler(.cancelAuthenticationChallenge,nil);return}
        completionHandler(.useCredential,URLCredential(trust:trust))
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest,completionHandler:@escaping(URLRequest?)->Void){completionHandler(nil)}
    static func exchange(_ packet:ListUpload,via server:PlexServer,certificate:Data)async throws->ListReply{
        guard server.viewer==nil,server.address.privateV4,!server.token.isEmpty,packet.server==server.id,
              let url=URL(string:"https://"+server.address+":8850/sync/v1/list") else{throw PlexProblem.invalid}
        let settings=URLSessionConfiguration.ephemeral
        settings.urlCache=nil;settings.httpCookieStorage=nil;settings.urlCredentialStorage=nil
        settings.timeoutIntervalForRequest=8;settings.timeoutIntervalForResource=18
        let session=URLSession(configuration:settings,delegate:ListConnection(certificate:certificate,host:server.address),delegateQueue:nil)
        defer{session.finishTasksAndInvalidate()}
        var r=URLRequest(url:url)
        r.httpMethod="POST";r.httpBody=try JSONEncoder().encode(packet)
        r.setValue("application/json",forHTTPHeaderField:"Content-Type")
        r.setValue(server.client,forHTTPHeaderField:"X-Plex-Client-Identifier")
        r.setValue(server.token,forHTTPHeaderField:"X-Plex-Token")
        let (bytes,res)=try await session.data(for:r)
        guard (res as? HTTPURLResponse)?.statusCode==200,res.url==url,bytes.count<16_777_216 else{throw PlexProblem.unavailable}
        return try JSONDecoder().decode(ListReply.self,from:bytes)
    }
}
