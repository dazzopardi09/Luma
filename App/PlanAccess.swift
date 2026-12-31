import Foundation
import CryptoKit
import Security

// Sign in with ChatGPT for locally hosted tools. Only a PKCE challenge and a
// single-use callback cross the paired Xcode link. No key, token or user login.
enum PlanError: Error {
    case notRenewable, cancelled, identity, denied, expired, offline, limit, storage, answer, unavailable, busy, timeout
    var message:String {
        switch self {
        case .notRenewable: return "ChatGPT didn’t grant renewable access. Reconnect and approve plan use."
        case .cancelled: return "Sign-in cancelled. Your existing account is unchanged."
        case .identity: return "Couldn’t verify this sign-in. Start again with the same account."
        case .denied: return "ChatGPT plan use isn’t available for this account or workspace."
        case .expired: return "Please reconnect this ChatGPT account."
        case .offline: return "Can’t reach ChatGPT. Your local picks are still available."
        case .limit: return "ChatGPT usage limit reached. Check Usage in ChatGPT settings or try later."
        case .storage: return "Couldn’t save this connection on Apple TV. Check Keychain and try again."
        case .answer: return "ChatGPT didn’t pick a title from this list. Your picks are unchanged."
        case .unavailable: return "ChatGPT is unavailable for this request. Try again later."
        case .busy: return "A request is still finishing. Please try again shortly."
        case .timeout: return "Sign-in timed out. Start again on Apple TV and reopen the Mac helper."
        }
    }
}

private extension Data {
    var plan64:String {
        base64EncodedString().replacingOccurrences(of:"+",with:"-")
            .replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:"=",with:"")
    }
    init?(plan64:String) {
        var s=plan64.replacingOccurrences(of:"-",with:"+").replacingOccurrences(of:"_",with:"/")
        while s.count%4 != 0 {s+="="}
        self.init(base64Encoded:s)
    }
}

// Use the platform's signature verifier with the issuer's RSA public keys.
// SecKey expects a DER RSAPublicKey containing the modulus and exponent.
enum PlanIdentity {
    struct Key:Decodable {let kty,kid:String; let n,e,alg,use:String?}
    struct Keys:Decodable {let keys:[Key]}
    struct Header:Decodable {let alg,kid:String}
    struct Claims:Decodable {
        let iss,sub:String
        let exp:Double
        let aud:Audience
        let nonce,email,azp:String?
        let nbf:Double?
    }
    struct Audience:Decodable {
        let values:[String]
        init(from decoder:Decoder)throws{
            let box=try decoder.singleValueContainer()
            if let s=try? box.decode(String.self){values=[s]}
            else{values=try box.decode([String].self)}
        }
    }
    static func der(_ tag:UInt8,_ value:Data)->Data {
        let n=value.count
        let length:[UInt8] = n<128 ? [UInt8(n)] : n<256 ? [129,UInt8(n)] : [130,UInt8(n>>8),UInt8(n&255)]
        return Data([tag]+length)+value
    }
    static func integer(_ bytes:Data)->Data {
        der(2,(bytes.first ?? 0)>=128 ? Data([0])+bytes:bytes)
    }
    static func verify(_ jwt:String,keys:Data,client:String,nonce:String?,now:Double=Date().timeIntervalSince1970)throws->Claims {
        let parts=jwt.split(separator:".",omittingEmptySubsequences:false).map(String.init)
        let decoder=JSONDecoder()
        guard parts.count==3,let head=Data(plan64:parts[0]),let payload=Data(plan64:parts[1]),
              let sig=Data(plan64:parts[2]), let h=try? decoder.decode(Header.self,from:head),
              h.alg=="RS256",!h.kid.isEmpty,let jwks=try? decoder.decode(Keys.self,from:keys),
              let key=jwks.keys.first(where:{$0.kid==h.kid && $0.kty=="RSA"}),
              key.use==nil || key.use=="sig",key.alg==nil || key.alg=="RS256",
              let n=Data(plan64:key.n ?? ""),(256...1024).contains(n.count),
              let e=Data(plan64:key.e ?? ""),(1...8).contains(e.count) else {throw PlanError.identity}
        let attrs:[CFString:Any]=[kSecAttrKeyType:kSecAttrKeyTypeRSA,kSecAttrKeyClass:kSecAttrKeyClassPublic]
        let publicBytes=der(48,integer(n)+integer(e))
        guard let pub=SecKeyCreateWithData(publicBytes as CFData,attrs as CFDictionary,nil),
              SecKeyVerifySignature(pub,.rsaSignatureMessagePKCS1v15SHA256,
                  Data((parts[0]+"."+parts[1]).utf8) as CFData,sig as CFData,nil),
              let c=try? decoder.decode(Claims.self,from:payload),c.iss=="https://auth.openai.com",
              c.aud.values.contains(client), (c.aud.values.count==1 && c.azp==nil) || c.azp==client,
              c.exp>now,(c.nbf ?? 0)<=now,!c.sub.isEmpty,nonce==nil || c.nonce==nonce
        else{throw PlanError.identity}
        return c
    }
}

struct PlanAccount:Codable {
    var client,subject,label:String
    var access="",refresh="",idToken=""
    var expires:Double=0
    var scopes=[String]()
    var welcomed=false
    var linked:Bool {!access.isEmpty && !refresh.isEmpty && scopes.contains("chatgpt.tokens.use.direct") && scopes.contains("resource.invoke")}
    mutating func clear(){access="";refresh="";idToken="";expires=0;scopes=[]}
}

struct PlanProfiles:Codable {
    // Optional fields preserve existing profiles in the device-only Keychain.
    var home:HomeService?
    var secondary:HomeService?
    var claude:ClaudeConnection?
    var accounts=[PlanAccount]()
    var active:String?
    var current:PlanAccount? {accounts.first{$0.client==active}}
    mutating func save(_ item:PlanAccount) {
        if let i=accounts.firstIndex(where:{$0.client==item.client}) {accounts[i]=item}
        else{accounts.append(item)}
    }
}
struct PlanVault {
    let scope:String
    private func query(_ label:String)->[String:Any] {
        [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"Luma.ChatGPT.v1",kSecAttrAccount as String:label]
    }
    #if LOCAL_COMPANION_TEST
    private static var mock=[String:Data]()
    private func get(_ label:String)throws->Data? {Self.mock[label]}
    private func set(_ data:Data,_ label:String)throws {Self.mock[label]=data}
    #else
    private func get(_ label:String)throws->Data? {
        var q=query(label);q[kSecReturnData as String]=true
        var object:CFTypeRef?
        let result=SecItemCopyMatching(q as CFDictionary,&object)
        if result==errSecItemNotFound{return nil}
        guard result==errSecSuccess,let data=object as? Data else {throw PlanError.storage}
        return data
    }
    private func set(_ data:Data,_ label:String)throws {
        let q=query(label)
        let fields:[String:Any]=[kSecValueData as String:data,kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status=SecItemUpdate(q as CFDictionary,fields as CFDictionary)
        if status==errSecItemNotFound{status=SecItemAdd(q.merging(fields){$1} as CFDictionary,nil)}
        guard status==errSecSuccess else{throw PlanError.storage}
    }
    #endif
    func host()throws->String {
        if let data=try get("installation"),let str=String(data:data,encoding:.utf8){return str}
        let uuid="urn:uuid:"+UUID().uuidString.lowercased()
        try set(Data(uuid.utf8),"installation")
        return uuid
    }
    func read()throws->PlanProfiles {
        guard let data=try get("profile."+scope) else{return PlanProfiles(home:.local)}
        guard var profiles=try? JSONDecoder().decode(PlanProfiles.self,from:data) else {throw PlanError.storage}
        if profiles.home==nil {profiles.home=profiles.current?.linked==true ? .chatGPT:.local}
        return profiles
    }
    func write(_ profiles:PlanProfiles)throws{try set(JSONEncoder().encode(profiles),"profile."+scope)}
    func forget()throws{
        #if LOCAL_COMPANION_TEST
        Self.mock.removeValue(forKey:"profile."+scope)
        #else
        let status=SecItemDelete(query("profile."+scope) as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {throw PlanError.storage}
        #endif
    }
}

struct PlanLink {
    struct Request:Codable {
        let host,state,nonce,challenge,client:String
        let created:Double
        let consent:Bool
    }
    struct Callback:Codable {
        let state:String
        let code,client,error:String?
        let port:Int
    }
    let verifier:String
    let request:Request
    init(host:String,previous:PlanAccount?) {
        func random()->String {SymmetricKey(size:.bits256).withUnsafeBytes{Data($0).plan64}}
        verifier=random()
        request=Request(host:host,state:random(),nonce:random(),
                        challenge:Data(SHA256.hash(data:Data(verifier.utf8))).plan64,
                        client:previous?.client ?? "dynamic_agent_client",created:Date().timeIntervalSince1970,
                        consent:previous != nil && previous?.linked==false)
    }
    func exchange(_ reply:Callback)throws->[String:String] {
        guard reply.state==request.state,(1024...65535).contains(reply.port),
              Date().timeIntervalSince1970-request.created<300 else {throw PlanError.identity}
        if reply.error != nil {throw PlanError.cancelled}
        let isNew=request.client=="dynamic_agent_client"
        let client=reply.client ?? request.client
        guard !client.isEmpty,client != "dynamic_agent_client",isNew || client==request.client,
              let code=reply.code,!code.isEmpty else {throw PlanError.identity}
        return ["grant_type":"authorization_code","code":code,"code_verifier":verifier,
                "redirect_uri":"http://127.0.0.1:\(reply.port)/auth/callback",
                "resource":PlanAPI.resource,"client_id":client]
    }
    // The controller keeps this request open only while explicitly linking.
    // Files contain no bearer tokens. Eliminate stale callbacks on timeout/Back.
    func callback(in directory:URL=FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0])async throws->Callback {
        let fm=FileManager.default
        let url=directory.appendingPathComponent("LumaPlan.json")
        let response=directory.appendingPathComponent("LumaReply-"+request.state+".json")
        try fm.createDirectory(at:directory,withIntermediateDirectories:true)
        for old in (try? fm.contentsOfDirectory(at:directory,includingPropertiesForKeys:nil)) ?? []
            where old.lastPathComponent.hasPrefix("LumaReply-") && old.pathExtension=="json" {try? fm.removeItem(at:old)}
        let bytes=try JSONEncoder().encode(request)
        try bytes.write(to:url,options:.atomic)
        defer {
            if (try? Data(contentsOf:url))==bytes{try? fm.removeItem(at:url)}
            try? fm.removeItem(at:response)
        }
        for _ in 0..<600 {
            try Task.checkCancellation()
            if let data=try? Data(contentsOf:response),data.count<16384,
               let reply=try? JSONDecoder().decode(Callback.self,from:data) {return reply}
            try await Task.sleep(nanoseconds:500_000_000)
        }
        throw PlanError.timeout
    }
}
