import Foundation

// Every network request terminates here, including OAuth. The fixture has
// no real Trakt credentials and cannot reach another host.
final class MockTrakt:URLProtocol {
    static let clientID=String(repeating:"a",count:39)+"Z9-_"
    static let lock=NSLock()
    static var polls=[Int](),pages=[String]()
    static func plan(_ codes:[Int]) {lock.lock();defer{lock.unlock()};polls=codes;pages=[]}
    override class func canInit(with request:URLRequest)->Bool {true}
    override class func canonicalRequest(for request:URLRequest)->URLRequest {request}
    override func stopLoading(){}
    override func startLoading(){
        Self.lock.lock();defer{Self.lock.unlock()}
        let u=request.url!,path=u.path
        var result:Any=[:],status=200,headers=[String:String]()
        precondition(u.scheme=="https" && request.value(forHTTPHeaderField:"X-Plex-Token")==nil)
        Self.pages.append(path)
        if u.host=="auth.trakt.tv" {
            precondition(request.httpMethod=="POST" && request.value(forHTTPHeaderField:"Authorization")==nil)
            var body=request.httpBody ?? Data()
            if body.isEmpty,let stream=request.httpBodyStream {
                stream.open();defer{stream.close()}
                var buffer=[UInt8](repeating:0,count:1024)
                while true {
                    let count=stream.read(&buffer,maxLength:1024)
                    precondition(count>=0)
                    if count==0 {break}
                    body.append(contentsOf:buffer.prefix(count))
                }
            }
            let sent=try! JSONDecoder().decode([String:String].self,from:body)
            var expected=["client_id":MockTrakt.clientID]
            if path=="/oauth/device/token" {expected["code"]="sample"}
            if path=="/oauth/token" {
                expected["grant_type"]="refresh_token"
                expected["refresh_token"]="fake"
                expected["redirect_uri"]="urn:ietf:wg:oauth:2.0:oob"
            }
            precondition(sent==expected && request.value(forHTTPHeaderField:"Content-Type")=="application/json")
            switch path {
            case "/oauth/device/code":result=["device_code":"sample","user_code":"ABCD1234","verification_url":"https://auth.trakt.tv/activate","interval":5,"expires_in":60] as Object
            case "/oauth/device/token","/oauth/token":
                if path.hasSuffix("device/token") {status=Self.polls.removeFirst()}
                result=["access_token":"fixture","refresh_token":"fake","expires_in":3600] as Object
            default:fatalError()
            }
        }else{
            precondition(u.host=="api.trakt.tv" && request.httpMethod=="GET")
            precondition(request.value(forHTTPHeaderField:"Authorization")=="Bearer fixture" && request.value(forHTTPHeaderField:"trakt-api-version")=="2")
            precondition(request.value(forHTTPHeaderField:"trakt-api-key")==MockTrakt.clientID)
            let movie:Object=["ids":["tmdb":321],"genres":["drama"]]
            let child:Object=["ids":["tmdb":567],"genres":["animation"]]
            let series:Object=["ids":["tmdb":321],"genres":["mystery"]]
            let current:Object=["ids":["tmdb":456],"genres":["history"]]
            switch path {
            case "/sync/watched/movies":result=[["movie":movie,"plays":2],["movie":child,"plays":1]] as [Object]
            case "/sync/watched/shows":result=[["show":series,"plays":52]] as [Object]
            case "/sync/playback":
                headers["X-Pagination-Page-Count"]="2"
                result=u.query!.hasSuffix("page=1") ? [["movie":movie]]:[["movie":current]]
            default:fatalError()
            }
        }
        let data=try! JSONSerialization.data(withJSONObject:result)
        client!.urlProtocol(self,didReceive:HTTPURLResponse(url:u,statusCode:status,httpVersion:nil,headerFields:headers)!,cacheStoragePolicy:.notAllowed)
        client!.urlProtocol(self,didLoad:data);client!.urlProtocolDidFinishLoading(self)
    }
}
enum TraktCheck {
    static func run() async throws {
        let config=URLSessionConfiguration.ephemeral
        config.protocolClasses=[MockTrakt.self]
        let session=URLSession(configuration:config,delegate:NoRedirect(),delegateQueue:nil)
        defer {session.invalidateAndCancel()}
        let service=Trakt(client:MockTrakt.clientID,session:session)
        precondition(service.configured && Trakt(client:String(repeating:"aB09",count:16)).configured)
        for bad in ["","missing",String(MockTrakt.clientID.dropLast()),MockTrakt.clientID+"a",
                    String(repeating:"b",count:42)+"+",String(repeating:"f",count:41)+"é",
                    String(repeating:"g",count:64),String(repeating:"a",count:63)+" "] {
            precondition(!Trakt(client:bad).configured)
        }
        MockTrakt.plan([400,429,200])
        let code=try await service.begin()
        precondition(code.user=="ABCD1234" && code.interval==5)
        var delays=[Int]()
        let login=try await service.poll(code){delays.append($0)}
        precondition(delays==[5,5,10])
        let renewed=try await service.renew(login)
        let data=try await service.history(renewed)
        precondition(data.entries.count==3 && data.entries[0].strength>1 && data.entries[0].finished)
        precondition(data.entries[1].kind=="show" && data.entries[1].strength<1 && !data.entries[1].finished)
        precondition(data.entries[2].strength==0 && !data.entries[2].finished)
        precondition(MockTrakt.pages.filter{$0=="/sync/playback"}.count==2)
        for status in [404,409,410,418,503] {
            MockTrakt.plan([status])
            do {_=try await service.poll(code){_ in};fatalError("error accepted")}
            catch let e as TraktProblem {
                precondition(e==(status==503 ? .unavailable:status==418 ? .denied:.expired))
            }
        }
        MockTrakt.plan([200])
        do {_=try await service.poll(code){_ in throw CancellationError()};fatalError("cancel ignored")}
        catch is CancellationError {precondition(MockTrakt.pages.isEmpty)}
        let invalid=try? Trakt.Code(["device_code":"x","user_code":"ABCD","verification_url":"https://auth.trakt.tv.example.org/activate","interval":5,"expires_in":60])
        precondition(invalid==nil)
        print("PASS Trakt exact OAuth request bodies, device approval, pending, slow down, denial, invalid/expired codes, cancellation, refresh, ID matching, family, pagination, read-only history")
    }
}
