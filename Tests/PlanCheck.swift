import Foundation
import Security

@main enum PlanCheck {
    static func main()async throws {
        var count=0
        func test(_ flag:Bool,_ text:String){precondition(flag,text);count+=1}
        let vault=PlanVault(scope:"demo")
        let host=try vault.host(), link=PlanLink(host:host,previous:nil)
        test(try vault.host()==host && host.hasPrefix("urn:uuid:"),"stable per install")
        test(link.request.client=="dynamic_agent_client","dynamic")
        let second=PlanLink(host:host,previous:nil)
        test(link.request.nonce != second.request.nonce && link.request.state != second.request.state &&
             link.request.challenge != second.request.challenge,"fresh per link")
        let encoded=String(decoding:try JSONEncoder().encode(link.request),as:UTF8.self)
        test(!encoded.contains(link.verifier),"PKCE secret remains on TV")
        func reply(_ state:String,_ client:String?,_ error:String?=nil)->PlanLink.Callback {
            .init(state:state,code:"one-off",client:client,error:error,port:41000)
        }
        let s=link.request.state
        test((try? link.exchange(reply("different","issued")))==nil,"wrong state")
        test((try? link.exchange(reply(s,nil)))==nil,"no issued client")
        test((try? link.exchange(reply(s,"issued","denied")))==nil,"cancel")
        let fields=try link.exchange(reply(s,"issued"))
        test(fields["code_verifier"]==link.verifier && fields["redirect_uri"]=="http://127.0.0.1:41000/auth/callback","identical redirect")
        let tmp=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:tmp)}
        let pending=Task{try await link.callback(in:tmp)}
        for _ in 0..<30 where !FileManager.default.fileExists(atPath:tmp.appendingPathComponent("LumaPlan.json").path) {
            try await Task.sleep(for:.milliseconds(20))
        }
        try JSONEncoder().encode(reply(s,"issued")).write(to:tmp.appendingPathComponent("LumaReply-"+s+".json"))
        let returned=try await pending.value
        test(returned.client=="issued","TV accepts fresh callback")
        test(try FileManager.default.contentsOfDirectory(atPath:tmp.path).isEmpty,"no callback residue")
        let cancel=Task{try await second.callback(in:tmp)}
        try await Task.sleep(for:.milliseconds(100));cancel.cancel()
        test((try? await cancel.value)==nil,"Back cancels link")
        test(try FileManager.default.contentsOfDirectory(atPath:tmp.path).isEmpty,"cancel cleans up")

        // Fixture-only ephemeral key. No production identity or keychain.
        let attrs:[CFString:Any]=[kSecAttrKeyType:kSecAttrKeyTypeRSA,kSecAttrKeySizeInBits:2048]
        let privateKey=SecKeyCreateRandomKey(attrs as CFDictionary,nil)!
        let der=SecKeyCopyExternalRepresentation(SecKeyCopyPublicKey(privateKey)!,nil)! as Data
        func b64(_ bytes:Data)->String {bytes.base64EncodedString().replacingOccurrences(of:"+",with:"-").replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:"=",with:"")}
        func json(_ item:Any)->Data{try! JSONSerialization.data(withJSONObject:item)}
        test(der.count==270,"RSA fixture")
        let keys=json(["keys":[["kty":"RSA","kid":"test","use":"sig","n":b64(der.subdata(in:9..<265)),"e":"AQAB"]]])
        let header=b64(json(["kid":"test","alg":"RS256"]))
        func issue(_ subject:String="viewer",issuer:String=PlanAPI.auth)->String {
            let body:[String:Any]=["exp":Date().timeIntervalSince1970+3600,"iss":issuer,"sub":subject,"aud":"issued","nonce":link.request.nonce]
            let signed=header+"."+b64(json(body))
            let signature=SecKeyCreateSignature(privateKey,.rsaSignatureMessagePKCS1v15SHA256,Data(signed.utf8) as CFData,nil)! as Data
            return signed+"."+b64(signature)
        }
        let jwt=issue()
        func valid(_ text:String,_ client:String="issued",_ nonce:String?=nil,_ now:Double=Date().timeIntervalSince1970)->Bool {
            (try? PlanIdentity.verify(text,keys:keys,client:client,nonce:nonce ?? link.request.nonce,now:now)) != nil
        }
        test(valid(jwt),"verified")
        test(!valid(jwt+"AA"),"signature")
        test(!valid(jwt,"other"),"audience")
        test(!valid(jwt,"issued","wrong"),"nonce")
        test(!valid(jwt,"issued",nil,Date().timeIntervalSince1970+3700),"expiry")
        test(!valid(issue(issuer:"wrong")),"issuer")
        func mock(_ token:String,_ scope:String="chatgpt.tokens.use.direct offline_access resource.invoke openid")->PlanAPI {
            PlanAPI(send:{req in
                if req.url?.absoluteString==PlanAPI.issuerKeys {return (keys,200)}
                precondition(req.url?.absoluteString==PlanAPI.grant)
                let body:[String:Any]=["id_token":token,"access_token":"test","scope":scope,"expires_in":3600,
                                       "token_type":"Bearer","refresh_token":"rotated"]
                return (json(body),200)
            })
        }
        let api=mock(jwt)
        var account=try await api.tokens(fields,nonce:link.request.nonce,previous:nil)
        test(account.linked,"eligible")
        var oneHour=account;oneHour.refresh=""
        test(!oneHour.linked,"no promise of renewal without a refresh token")
        let denied=try await mock(jwt,"openid").tokens(fields,nonce:link.request.nonce,previous:nil)
        test(!denied.linked,"identity alone is insufficient")
        let bad=try? await mock(issue("someone")).tokens(fields,nonce:link.request.nonce,previous:account)
        test(bad==nil,"changed identity rejected")
        let again=PlanLink(host:host,previous:account)
        test(again.request.client=="issued","reuse registration")
        test((try? again.exchange(reply(again.request.state,"other")))==nil,"wrong returning client")
        test(try again.exchange(reply(again.request.state,nil))["client_id"]=="issued","saved client")
        account.refresh="old"
        var db=PlanProfiles()
        db.save(account);db.active=account.client;try vault.write(db)
        test(try PlanVault(scope:"demo").read().current?.refresh=="old","restart")
        test(try PlanVault(scope:"other").read().accounts.isEmpty,"profiles separated")
        let rotated=try await api.refresh(account)
        test(rotated.refresh=="rotated","refresh")
        let cleared=PlanAPI(send:{req in
            precondition(req.url?.absoluteString==PlanAPI.revoke && String(decoding:req.httpBody!,as:UTF8.self).contains("token=old"))
            return (Data(),200)
        })
        test(await cleared.signOut(account),"revoke")
        try vault.forget();test(try vault.read().current==nil,"forget")
        func event(_ choice:Int)->Data {
            let message=String(decoding:json(["choice":choice,"reason":"A warm comedy."]),as:UTF8.self)
            let result:[String:Any]=["type":"response.completed","response":["status":"completed","output":[["type":"message","content":[["type":"output_text","text":message]]]]]]
            return Data(("data: "+String(decoding:json(result),as:UTF8.self)+"\n\n").utf8)
        }
        test((try? PlanSuggestion.parse(event(0),count:3))==nil,"choice zero")
        test((try? PlanSuggestion.parse(event(4),count:3))==nil,"hallucinated title")
        test((try? PlanSuggestion.parse(Data("data: {\"type\":\"response.output_text.delta\"}\n".utf8),count:3))==nil,"partial")
        test((try? PlanSuggestion.parse(event(1)+event(2),count:3))==nil,"duplicate")
        let client=PlanAPI(send:{ req in
            precondition(req.value(forHTTPHeaderField:"Authorization")=="Bearer test")
            if req.url?.absoluteString=="https://api.openai.com/v1/models" {
                return (json(["models":[["visibility":"hidden","slug":"bad"],["visibility":"list","slug":"visible"]]]),200)
            }
            precondition(req.url?.absoluteString=="https://api.openai.com/v1/responses")
            let b=try! JSONSerialization.jsonObject(with:req.httpBody!) as! [String:Any]
            precondition(b["model"] as? String=="visible" && b["store"] as? Bool==false && b["stream"] as? Bool==true)
            precondition(b["tools"]==nil && b["input"] is [[String:String]])
            return (event(2),200)
        })
        let pick=try await client.pick(account,prompt:"test",count:3)
        test(pick.index==1 && pick.reason=="A warm comedy.","mapped to known title")
        test((try? await client.pick(denied,prompt:"",count:3))==nil,"plan permission required")
        let limited=PlanAPI(send:{_ in (Data(),429)})
        do{_=try await limited.pick(account,prompt:"test",count:2);fatalError("unexpected retry")}catch PlanError.limit{count+=1}
        let revoked=PlanAPI(send:{req in
            if req.url?.absoluteString==PlanAPI.issuerKeys {return (keys,200)}
            return (json(["error":"invalid_grant"]),400)
        })
        do{_=try await revoked.refresh(account);fatalError("unexpected refresh")}catch PlanError.expired{count+=1}
        let old=try JSONDecoder().decode(PlanProfiles.self,from:json(["accounts":[]]))
        test(old.claude==nil && old.home==nil,"build 78 profiles remain readable")
        let prefix="sk-ant-api"+"03-"
        let fixture=prefix+String(repeating:"x",count:60)
        for key in ["","password","sk-ant-oat"+"01-"+String(repeating:"z",count:60),fixture+"\nX: secret","sk-ant-admin"+"01-"+String(repeating:"z",count:60)] {
            test((try? ClaudeConnection(key))==nil,"no non-developer secret or header injection")
        }
        let connection=try ClaudeConnection(" "+fixture+"\n")
        let personal=PlanVault(scope:"provider-a")
        var fresh=try personal.read()
        test(fresh.enabled.isEmpty && fresh.home == .local,"no provider on a new profile")
        let g=PickProvider.chatGPT(account.client),c=PickProvider.claude(connection.id)
        do {try fresh.assign(g,asSecondary:false);fatalError("unconnected provider")}catch PlanError.identity{count+=1}
        fresh.save(account);fresh.active=account.client;fresh.claude=connection
        test(fresh.enabled.isEmpty && fresh.connections.count==2,"connecting does not enable either service")
        do {try fresh.assign(c,asSecondary:true);fatalError("no primary")}catch PlanError.identity{count+=1}
        try fresh.assign(g,asSecondary:false)
        do {try fresh.assign(g,asSecondary:true);fatalError("same role")}catch PlanError.identity{count+=1}
        try fresh.assign(c,asSecondary:true)
        try personal.write(fresh)
        test(try personal.read().enabled==[g,c],"role order persists")
        test(try PlanVault(scope:"provider-b").read().enabled.isEmpty,"second profile cannot see either provider")
        var swap=try personal.read()
        try swap.assign(c,asSecondary:false)
        test(swap.enabled==[c,g],"swap changes both roles atomically")
        swap.removeClaude()
        test(swap.enabled.isEmpty && swap.connections==[g],"removing primary leaves local, never promotes backup")
        swap=fresh;swap.removeClaude()
        test(swap.enabled==[g] && swap.secondary==nil,"removing secondary preserves primary")
        swap=fresh;swap.unassign(.chatGPT)
        test(swap.enabled.isEmpty && swap.secondary==nil,"ChatGPT sign-out clears both roles without promoting Claude")
        try fresh.assign(nil,asSecondary:false)
        test(fresh.connections==[g,c] && fresh.enabled.isEmpty && fresh.secondary==nil,"Luma only preserves sign-ins")
        let migrated=PlanProfiles(accounts:[account],active:account.client)
        try personal.write(migrated)
        test(try personal.read().enabled==[g],"legacy ChatGPT carries over, no secondary")
        try personal.forget()
        test(try personal.read().enabled.isEmpty,"new session local after logout")
        print("PASS optional primary and secondary, first launch, migration, role changes, disconnection and profile boundaries")
        try vault.write(PlanProfiles(home:.claude,claude:connection))
        test(try vault.read().homeProvider == .claude(connection.id),"Claude selection persisted")
        test(try PlanVault(scope:"other").read().claude==nil,"per profile")
        try PlanManager.shared.reset(vault)
        test(try vault.read().claude==nil,"Plex sign-out clears saved Claude key")
        func reply79(_ n:Int=2,stop:String="end_turn",reason:String="A warm comedy.",type:String="text")->Data{
            let text=String(decoding:json(["choice":n,"reason":reason]),as:UTF8.self)
            return json(["type":"message","role":"assistant","stop_reason":stop,"content":[["type":type,"text":text]]])
        }
        let example="{\"mood\":\"Thriller\",\"genres\":[],\"titles\":[]}"
        var sends=0
        let claude=ClaudeAPI(send:{ request in
            sends+=1
            test(request.url?.absoluteString=="https://api.anthropic.com/v1/messages" && request.httpMethod=="POST","fixed route")
            test(request.value(forHTTPHeaderField:"x-api-key")==fixture && request.value(forHTTPHeaderField:"Authorization")==nil,"Claude credential isolated")
            test(request.value(forHTTPHeaderField:"anthropic-version")=="2023-06-01","API version")
            let body=try JSONSerialization.jsonObject(with:request.httpBody!) as! [String:Any]
            test(body["model"] as? String=="claude-haiku-5-5" && body["max_tokens"] as? Int==256 && body["tools"]==nil,"model and limit")
            test((body["messages"] as? [[String:String]])==[["role":"user","content":example]] && !String(decoding:request.httpBody!,as:UTF8.self).contains(fixture),"single prompt without key")
            return (reply79(),200)
        })
        let result79=try await claude.pick(connection,prompt:example,count:3)
        test(sends==1 && result79.index==1 && result79.reason=="A warm comedy.","one Claude response maps to known title")
        for n in [0,1,9] {
            test((try? await claude.pick(connection,prompt:example,count:n))==nil && sends==1,"unsupported shortlist stops locally")
        }
        for bad in [reply79(0),reply79(4),reply79(stop:"max_tokens"),reply79(stop:"refusal"),reply79(reason:"  "),reply79(reason:"https://example.org"),reply79(type:"tool_use"),Data()]{
            test((try? ClaudeAPI.parse(bad,count:3))==nil,"reject unsafe, partial or invalid response")
        }
        for (code,expected) in [(400,ClaudeError.denied),(401,.key),(402,.denied),(403,.denied),(429,.limit),(307,.offline),(503,.offline)]{
            var calls=0
            let failing=ClaudeAPI(send:{ _ in calls+=1;return (Data(),code)})
            do {_=try await failing.pick(connection,prompt:example,count:2);fatalError("unexpected Claude success")}
            catch let failure as ClaudeError {test(failure==expected && calls==1,"no redirects, retry or additional provider")}
        }
        print("PASS Claude API request, response validation, no fallback, Keychain fixtures and migration")
        print("PASS",count,"plan sign-in, verification, refresh, errors, revocation, authorised requests and constrained replies")
    }
}
