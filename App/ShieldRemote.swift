import Foundation
import Network
import Security
import CryptoKit

struct ShieldCredential:Codable {
    let archive:Data, passphrase:String, peer:Data
    static func query(_ id:String)->[String:Any] {
        [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"Luma.Local.Shield",
         kSecAttrAccount as String:id]
    }
    static func decode(_ data:Data,matching id:String)throws->Self {
        guard data.count<=65536,SHA256.hash(data:data).map({String(format:"%02x",$0)}).joined()==id
        else{throw ShieldProblem.unpaired}
        return try PropertyListDecoder().decode(Self.self,from:data)
    }
    static func stored(_ id:String)throws->Self {
        var q=query(id);q[kSecReturnData as String]=true
        var result:CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&result)==errSecSuccess,let data=result as? Data
        else{throw ShieldProblem.unpaired}
        return try decode(data,matching:id)
    }
    #if LUMA_PAIR_SETUP
    // One-time import via the paired developer connection. The normal app
    // has no importer, no bundled identity and no network pairing endpoint.
    static func provision(_ id:String)throws {
        let url=FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0].appendingPathComponent("LumaSetup.bin")
        if FileManager.default.fileExists(atPath:url.path) {
            defer {try? FileManager.default.removeItem(at:url)}
            let data=try Data(contentsOf:url)
            let credential=try decode(data,matching:id)
            _=try credential.identity()
            let q=query(id)
            let fields:[String:Any]=[kSecValueData as String:data,kSecAttrAccessible as String:kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
            var status=SecItemAdd(q.merging(fields){$1} as CFDictionary,nil)
            if status==errSecDuplicateItem {status=SecItemUpdate(q as CFDictionary,fields as CFDictionary)}
            guard status==errSecSuccess else {throw ShieldProblem.unpaired}
        }
        _=try stored(id)
    }
    #endif
    func identity()throws->sec_identity_t {
        var result:CFArray?
        let q:[String:Any]=[kSecImportExportPassphrase as String:passphrase,kSecImportToMemoryOnly as String:true]
        guard SecPKCS12Import(archive as CFData,q as CFDictionary,&result)==errSecSuccess,
              let first=(result as? [[String:Any]])?.first,let value=first[kSecImportItemIdentity as String],
              CFGetTypeID(value as CFTypeRef)==SecIdentityGetTypeID(),
              let identity=sec_identity_create(value as! SecIdentity) else{throw ShieldProblem.unpaired}
        return identity
    }
}

// All callbacks and state changes are confined to this connection's serial queue.
final class ShieldRemote:@unchecked Sendable {
    let queue=DispatchQueue(label:"Luma.Shield.session")
    let link:NWConnection
    private let host:String,credential:ShieldCredential
    private var pending:CheckedContinuation<ShieldWire.State,Error>?
    private var state=ShieldWire.State(),buffer=[UInt8]()
    private var done=false
    private var allowCommands=false
    init(host:String,credential:ShieldCredential)throws {
        self.host=host;self.credential=credential
        let identity=try credential.identity(),peer=credential.peer
        let tls=NWProtocolTLS.Options()
        sec_protocol_options_set_local_identity(tls.securityProtocolOptions,identity)
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions,.TLSv12)
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions,{_,trust,reply in
            let value=sec_trust_copy_ref(trust).takeRetainedValue()
            guard let cert=(SecTrustCopyCertificateChain(value) as? [SecCertificate])?.first else{reply(false);return}
            reply((SecCertificateCopyData(cert) as Data)==peer)
        },queue)
        link=NWConnection(host:NWEndpoint.Host(host),port:6466,using:NWParameters(tls:tls,tcp:NWProtocolTCP.Options()))
    }
    func connect(launch:Bool)async throws->ShieldWire.State {
        let snapshot=try await session(launch:launch)
        guard launch,snapshot.didWake,snapshot.awake==true,snapshot.app.isEmpty,!snapshot.didLaunch else{return snapshot}
        try Task.checkCancellation()
        let fresh=try ShieldRemote(host:host,credential:credential)
        return try await fresh.session(launch:true,refreshed:true)
    }
    private func session(launch:Bool,refreshed:Bool=false)async throws->ShieldWire.State {
        try Task.checkCancellation()
        return try await withTaskCancellationHandler(operation:{
            try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    guard !self.done else {continuation.resume(throwing:CancellationError());return}
                    self.pending=continuation;self.allowCommands=launch
                    // Carry only the wake attempt, never the cached app or power state.
                    self.state.didWake=refreshed;self.state.refreshed=refreshed
                    self.link.stateUpdateHandler={[weak self] progress in
                        guard let self,!self.done else{return}
                        switch progress {
                        case .ready:self.receive()
                        case .failed,.cancelled:self.finish(.failure(ShieldProblem.unavailable))
                        default:break
                        }
                    }
                    self.queue.asyncAfter(deadline:.now()+18){[weak self] in self?.finish(.failure(ShieldProblem.timeout))}
                    self.link.start(queue:self.queue)
                }
            }
        },onCancel:{self.queue.async{self.finish(.failure(CancellationError()))}})
    }
    func issuedWake() async -> Bool {
        await withCheckedContinuation { continuation in
            queue.async {continuation.resume(returning:self.state.didWake)}
        }
    }
    private func finish(_ result:Result<ShieldWire.State,Error>) {
        guard !done else{return}
        done=true;link.stateUpdateHandler=nil;link.cancel()
        pending?.resume(with:result);pending=nil
    }
    private func send(_ message:[UInt8]) {
        guard !done else{return}
        link.send(content:ShieldWire.frame(message),completion:.contentProcessed{[weak self] e in
            if e != nil {self?.finish(.failure(ShieldProblem.unavailable))}
        })
    }
    private var settled=false,canAct=false
    private func advance(){
        guard !done else{return}
        #if LINK_TRACE
        print("State",state.capabilities,state.awake==true,state.app==ShieldWire.plex,ShieldWire.home.contains(state.app),state.didWake,state.didLaunch)
        #endif
        if !allowCommands {finish(.success(state));return}
        do {
            let leavingSaver=state.app==ShieldWire.ambient
            switch try state.decide() {
            case .ready,.refresh:finish(.success(state))
            case .wake:
                send(ShieldWire.wake)
                canAct=false
                // Backdrop may expose Home briefly before restoring the previous
                // app. Let it settle before deciding whether to open Plex.
                queue.asyncAfter(deadline:.now()+(leavingSaver ? 4.5 : 1.5)) {self.canAct=true;self.advance()}
            case .launch:send(ShieldWire.launch)
            case .wait:break
            }
        } catch {finish(.failure(error))}
    }
    private func receive() {
        link.receive(minimumIncompleteLength:1,maximumLength:16384){[weak self] data,_,complete,error in
            guard let self,!self.done else{return}
            do {
                if let data {self.buffer.append(contentsOf:data)}
                while let frame=try ShieldWire.next(&self.buffer) {
                    if let answer=try self.state.accept(frame){self.send(answer)}
                }
                if complete || error != nil {throw ShieldProblem.unavailable}
                if self.state.activated && self.state.awake != nil {
                    if !self.settled {
                        self.settled=true
                        self.queue.asyncAfter(deadline:.now()+0.85) {self.canAct=true;self.advance()}
                    } else if self.canAct {self.advance()}
                }
                if self.done {return}
                self.receive()
            } catch {self.finish(.failure(error))}
        }
    }
}
