import Foundation
import Security

// Only provider IDs and coarse progress are retained. A TV series with some
// watched episodes is in progress, never inferred to be complete.
struct ViewingHistory:Codable {
    struct Event:Codable {
        var keys:[String]
        var kind:String
        var genres:[String]
        var finished:Bool
        var strength:Double
    }
    var entries=[Event]()
    var updated=0.0
    static func keys(_ t:Title)->[String] {
        (t.providerIDs+[t.guid]).filter{!$0.isEmpty}.map{t.type+"|"+$0}
    }
    static func event(_ record:Object,paused:Bool)->Event? {
        let movie=record["movie"] as? Object
        guard let t=movie ?? record["show"] as? Object,let ids=t["ids"] as? Object else{return nil}
        let kind=movie==nil ? "show":"movie"
        let keys=["tmdb","imdb","tvdb"].compactMap{provider->String? in
            let id=ids.s(provider)
            guard !id.isEmpty,id.count<=24,id.allSatisfy({$0.isLetter || $0.isNumber}) else{return nil}
            return kind+"|"+provider+":"+id
        }
        guard !keys.isEmpty else{return nil}
        let genres=(t["genres"] as? [String] ?? []).prefix(6).map{$0.replacingOccurrences(of:"-",with:" ")}
        guard !Picks.family(genres) else{return nil}
        let weight=paused ? 0:(movie==nil ? 0.45:record.i("plays")>1 ? 1.45:1)
        return Event(keys:keys,kind:kind,genres:genres,finished:!paused && movie != nil,strength:weight)
    }
    func matches(_ t:Title)->Event? {
        let ids=Set(Self.keys(t))
        return entries.first{!ids.isDisjoint(with:$0.keys)}
    }
}

struct TraktLogin:Codable {
    let access:String,refresh:String
    let expires:Double
    init(_ row:Object,now:Double=Date().timeIntervalSince1970)throws {
        access=row.s("access_token");refresh=row.s("refresh_token")
        guard !access.isEmpty,!refresh.isEmpty,row.i("expires_in")>0 else{throw TraktProblem.invalid}
        expires=now+Double(row.i("expires_in"))
    }
}
enum TraktProblem:Error,Equatable {case invalid,expired,denied,signIn,unavailable,storage}
struct TraktStore {
    let account:String
    private var query:[String:Any] {
        [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"Luma.Trakt.v1",kSecAttrAccount as String:account]
    }
    func read()throws->TraktLogin? {
        var q=query;q[kSecReturnData as String]=true
        var obj:CFTypeRef?
        let status=SecItemCopyMatching(q as CFDictionary,&obj)
        if status==errSecItemNotFound {return nil}
        guard status==errSecSuccess,let data=obj as? Data else{throw TraktProblem.storage}
        return try JSONDecoder().decode(TraktLogin.self,from:data)
    }
    func save(_ login:TraktLogin)throws {
        let fields:[String:Any]=[kSecValueData as String:try JSONEncoder().encode(login),kSecAttrAccessible as String:kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status=SecItemUpdate(query as CFDictionary,fields as CFDictionary)
        if status==errSecItemNotFound {status=SecItemAdd(query.merging(fields){$1} as CFDictionary,nil)}
        guard status==errSecSuccess else{throw TraktProblem.storage}
    }
    func clear()->Bool {[errSecSuccess,errSecItemNotFound].contains(SecItemDelete(query as CFDictionary))}
}

struct Trakt {
    static var clientID:String {
        let configured=Bundle.main.object(forInfoDictionaryKey:"LumaTraktClientID") as? String ?? ""
        return configured.isEmpty ? (UserDefaults.standard.string(forKey:"Luma.traktClientID") ?? "") : configured
    }
    var client=Self.clientID
    var session:URLSession=PlexAPI.session
    var configured:Bool {
        // Trakt Developer issues base64url identifiers. Keep legacy hex registrations valid.
        switch client.utf8.count {
        case 43:
            return client.utf8.allSatisfy {
                (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0==45 || $0==95
            }
        case 64:
            return client.utf8.allSatisfy { $0<128 } && client.allSatisfy(\.isHexDigit)
        default:return false
        }
    }
    struct Code {
        let device:String,user:String,link:String,interval:Int
        let expires:Date
        init(_ d:Object)throws {
            device=d.s("device_code");user=d.s("user_code");link=d.s("verification_url")
            interval=max(1,d.i("interval"));expires=Date().addingTimeInterval(Double(d.i("expires_in")))
            guard (1...1800).contains(d.i("expires_in")),(1...120).contains(interval),!device.isEmpty,
                  (4...16).contains(user.count),user.allSatisfy({$0.isLetter || $0.isNumber || $0=="-"}),
                  let u=URLComponents(string:link),u.scheme=="https",u.user==nil,u.password==nil,u.port==nil,
                  ["auth.trakt.tv","trakt.tv","app.trakt.tv"].contains(u.host ?? ""),u.path=="/activate",
                  u.fragment==nil,u.query==nil else{throw TraktProblem.invalid}
        }
    }
    private func call(_ path:String,_ fields:[String:String]?=nil,bearer:String?=nil)async throws->(Int,Data,HTTPURLResponse){
        try Task.checkCancellation()
        let auth=fields != nil
        guard configured,let url=URL(string:(auth ? "https://auth.trakt.tv":"https://api.trakt.tv")+path) else{throw TraktProblem.invalid}
        var request=URLRequest(url:url,timeoutInterval:18)
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        request.setValue("application/json",forHTTPHeaderField:"Accept")
        if var fields {
            fields["client_id"]=client
            request.httpMethod="POST";request.httpBody=try JSONEncoder().encode(fields)
        }else if let bearer {
            request.setValue("Bearer "+bearer,forHTTPHeaderField:"Authorization")
            request.setValue(client,forHTTPHeaderField:"trakt-api-key")
            request.setValue("2",forHTTPHeaderField:"trakt-api-version")
        }else{throw TraktProblem.invalid}
        let (data,response)=try await session.data(for:request)
        try Task.checkCancellation()
        guard response.url==url,let http=response as? HTTPURLResponse,data.count<=32*1024*1024 else{throw TraktProblem.invalid}
        if http.statusCode==401 {throw TraktProblem.signIn}
        return (http.statusCode,data,http)
    }
    func begin()async throws->Code {
        let (status,data,_)=try await call("/oauth/device/code",[:])
        guard status==200 else{throw TraktProblem.unavailable}
        return try Code(JSONDecoder().decode(DeviceReply.self,from:data).object)
    }
    private struct DeviceReply:Decodable {
        let device_code:String,user_code:String,verification_url:String,expires_in:Int,interval:Int
        var object:Object {["device_code":device_code,"user_code":user_code,"verification_url":verification_url,"expires_in":expires_in,"interval":interval]}
    }
    func poll(_ code:Code,wait:(Int) async throws->Void = {try await Task.sleep(nanoseconds:UInt64($0)*1_000_000_000)})async throws->TraktLogin {
        var delay=code.interval
        while code.expires.timeIntervalSinceNow>Double(delay) {
            try await wait(delay)
            guard code.expires>Date() else{break}
            let (status,data,http)=try await call("/oauth/device/token",["code":code.device])
            switch status {
            case 200:return try TraktLogin(JSONSerialization.jsonObject(with:data) as? Object ?? [:])
            case 400:continue
            case 429:delay=max(delay+5,Int(http.value(forHTTPHeaderField:"Retry-After") ?? "") ?? 0)
            case 418:throw TraktProblem.denied
            case 404,409,410:throw TraktProblem.expired
            default:throw TraktProblem.unavailable
            }
        }
        throw TraktProblem.expired
    }
    func renew(_ login:TraktLogin)async throws->TraktLogin {
        let fields=["refresh_token":login.refresh,"grant_type":"refresh_token","redirect_uri":"urn:ietf:wg:oauth:2.0:oob"]
        let (status,data,_)=try await call("/oauth/token",fields)
        guard status==200 else{throw status==400 ? TraktProblem.signIn:TraktProblem.unavailable}
        return try TraktLogin(JSONSerialization.jsonObject(with:data) as? Object ?? [:])
    }
    func history(_ login:TraktLogin)async throws->ViewingHistory {
        var result=ViewingHistory(),covered=Set<String>()
        for path in ["watched/movies","watched/shows","playback"] {
            var page=1
            while true {
                let paused=path=="playback"
                let (status,data,http)=try await call("/sync/"+path+"?extended=full"+(paused ? "&limit=100&page=\(page)":""),bearer:login.access)
                guard status==200,let rows=try JSONSerialization.jsonObject(with:data) as? [Object] else{throw TraktProblem.unavailable}
                for record in rows {
                    guard let item=ViewingHistory.event(record,paused:paused),covered.isDisjoint(with:item.keys) else{continue}
                    covered.formUnion(item.keys);result.entries.append(item)
                }
                let last=Int(http.value(forHTTPHeaderField:"X-Pagination-Page-Count") ?? "") ?? 1
                if !paused || page>=last {break}
                guard page<100 else{throw TraktProblem.invalid}
                page+=1
            }
        }
        result.updated=Date().timeIntervalSince1970
        return result
    }
}
