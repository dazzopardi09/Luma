import Foundation

private final class Fixture: URLProtocol {
    static let start = Int(Date().timeIntervalSince1970)+86400
    static let guid = "tv.plex.xmltv://episode/game+42"
    static var postCount = 0, mode = "ok"
    static let slot: Object = ["channelIdentifier":"2","channelID":42,"channelCallSign":"AU: FOX SPORTS 1","beginsAt":start,"endsAt":start+7200]
    static let video: Object = ["guid":guid,"title":"A + B","type":"episode","Media":[slot]]
    static let libraries: Object = ["Directory":[
        ["type":"movie","key":"4","title":"Movies","Location":[["id":1]]],
        ["type":"show","key":"7","title":"TV Shows","Location":[["id":5]]],
        ["type":"show","key":"8","title":"Sport","Location":[["id":6]]]
    ] as [Object]]
    static func template(_ kind:String="4", once:Bool=true)->Object {
        var c=URLComponents()
        c.queryItems=[
            URLQueryItem(name:"hints[guid]",value:guid),URLQueryItem(name:"hints[type]",value:kind),
            URLQueryItem(name:"params[mediaProviderID]",value:"5"),URLQueryItem(name:"hints[title]",value:"A + B"),
            URLQueryItem(name:"params[airingTimes]",value:"\(start-900)%2C\(start)"),
            URLQueryItem(name:"params[airingChannels]",value:"42%3D2%2520AU"),
            URLQueryItem(name:"prefs[oneShot]",value:"0"),URLQueryItem(name:"X-Plex-Token",value:"ignore")]
        let settings:[Object]=[["id":"oneShot","value":once],["id":"endOffsetMinutes"],
            ["id":"lineupChannel","enumValues":":Any|42:2 Sports"],["id":"startTimeslot","enumValues":"-1:Any|\(start):Noon"]]
        let item:Object=["type":kind,"Video":["guid":guid],"Setting":settings,"targetLibrarySectionID":8,
                         "parameters":c.percentEncodedQuery!.replacingOccurrences(of:"+",with:"%2B")]
        return ["SubscriptionTemplate":[["MediaSubscription":[["type":2,"selected":true] as Object,item]]]]
    }
    override class func canInit(with request:URLRequest)->Bool {true}
    override class func canonicalRequest(for request:URLRequest)->URLRequest {request}
    override func startLoading() {
        let url=request.url!
        precondition(url.host=="192.168.44.11" && url.port==32400 && !url.absoluteString.contains("fixture"))
        precondition(request.value(forHTTPHeaderField:"X-Plex-Token")=="fixture")
        let query=URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems ?? []
        func field(_ name:String)->String? {query.first{$0.name==name}?.value}
        var result=Object(), status=200
        let mode=Self.mode
        if url.path != "/media/subscriptions" {precondition(request.httpMethod=="GET")}
        switch url.path {
        case "/livetv/dvrs":
            let dev:Object=["key":5,"model":"Dispatcharr HDHomeRun","state":"enabled","status":"alive",
                            "uri":"http://192.168.44.11:9191/hdhr","ChannelMapping":[["channelKey":42,"deviceIdentifier":2,"enabled":1]]]
            result=["Dvr":[["key":3,"epgIdentifier":"tv.plex.providers.epg.xmltv:3","Device":[dev]] as Object]]
        case "/media/grabbers/devices/5/channels":
            result=["DeviceChannel":[["key":42,"identifier":"2","name":"AU: FOX SPORTS 1","drm":mode=="drm" ? 1:0] as Object]]
        case "/tv.plex.providers.epg.xmltv:3/grid":
            var v=Self.video
            if mode=="changed"{v["guid"]="other"}
            result=["Metadata":[v]]
        case "/media/subscriptions/template":
            precondition(field("guid")==Self.guid)
            result=Self.template()
        case "/library/sections":result=Self.libraries
        case "/media/subscriptions/scheduled":
            var v=Self.video
            if mode=="wrong" {v["guid"]="other"}
            let operation:Object=["Metadata":v,"mediaIndex":0,"status":mode=="conflict" ? "conflict":"scheduled","mediaSubscriptionID":"90"]
            let present=Self.postCount>0 || mode=="duplicate"
            result=["size":present ? 1:0,"MediaGrabOperation":present ? [operation]:[]]
        case "/media/subscriptions":
            Self.postCount+=1
            precondition(Self.postCount==1 && request.httpMethod=="POST")
            precondition(field("X-Plex-Token")==nil && field("prefs[oneShot]")=="1" && field("type")=="4")
            precondition(field("prefs[startTimeslot]")==String(Self.start) && field("prefs[lineupChannel]")=="42")
            precondition(field("prefs[endOffsetMinutes]")=="30" && field("prefs[replaceLowerQuality]")=="0")
            precondition(field("targetSectionLocationID")=="6" && field("targetLibrarySectionID")=="8")
            precondition(field("hints[title]")=="A + B" && !url.absoluteString.contains("+"))
            if mode=="denied" {status=403}
            if mode=="already" {status=409}
            if mode=="dropped" {status=503}
            result=["MediaSubscription":[["key":90,"type":4,"targetLibrarySectionID":8,"targetSectionLocationID":6]]]
        default: fatalError("Unexpected recording request")
        }
        let data=try! JSONSerialization.data(withJSONObject:["MediaContainer":result])
        client!.urlProtocol(self,didReceive:HTTPURLResponse(url:url,statusCode:status,httpVersion:nil,headerFields:nil)!,cacheStoragePolicy:.notAllowed)
        client!.urlProtocol(self,didLoad:data)
        client!.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading(){}
}

@main struct RecordingCheck {
    static func main() async throws {
        let config=URLSessionConfiguration.ephemeral
        config.protocolClasses=[Fixture.self]
        var server=PlexServer(name:"Test",id:"1",token:"fixture",client:"client",base:URL(string:"http://192.168.44.11:32400")!)
        let feed=SportsFeed(api:PlexAPI(server,mock:URLSession(configuration:config)))
        let now=Fixture.start-86400
        let channel=try await feed.recordingGuide(from:now,to:now+86401).first!
        let event=channel.shows[0],airing=SportAiring(channel,event,at:now)!
        precondition(SportAiring(channel,event,at:event.end)==nil)
        precondition(SportAiring(channel,event,at:event.start+120) != nil)
        let plan=try await feed.recordingPlan(for:airing,now:now)
        precondition(plan.libraries.count==2 && plan.libraries[0].id=="8")
        precondition((try? plan.parameters(plan.libraries[0],extra:61))==nil)
        precondition((try? plan.parameters(RecordingLibrary(id:"3",location:"9",name:"Other"),extra:0))==nil)
        for t in [Fixture.template("2"),Fixture.template(once:false),Object()] {
            precondition((try? RecordingPlan(airing,template:t,sections:Fixture.libraries))==nil)
        }
        var movie=event
        movie.kind="movie"
        var movies=channel
        movies.shows=[movie]
        let film=try RecordingPlan(SportAiring(movies,movie,at:now)!,template:Fixture.template("1"),sections:Fixture.libraries)
        precondition(film.libraries.map(\.id)==["4"])
        for (mode,expected,count) in [("changed",RecordingIssue.changed,0),("drm",.changed,0),("duplicate",.duplicate,0),
            ("denied",.access,1),("already",.duplicate,1),("dropped",.uncertain,1),("conflict",.conflict,1),("wrong",.uncertain,1)] {
            Fixture.mode=mode;Fixture.postCount=0
            do { _=try await feed.record(plan,library:plan.libraries[0],extra:30);fatalError(mode) }
            catch let issue as RecordingIssue {precondition(issue==expected,mode)}
            precondition(Fixture.postCount==count)
        }
        Fixture.mode="ok";Fixture.postCount=0
        let confirmed=try await feed.record(plan,library:plan.libraries[0],extra:30)
        precondition(confirmed.matches(airing) && confirmed.confirmed && Fixture.postCount==1)
        server.viewer=Viewer(name:"Child",libraries:["8"])
        let child=SportsFeed(api:PlexAPI(server,mock:URLSession(configuration:config)))
        do {_=try await child.record(plan,library:plan.libraries[0],extra:30);fatalError("restricted")}
        catch RecordingIssue.access {}
        precondition(Fixture.postCount==1)
        print("PASS DVR guide, movies, episodes, library, extra time, one-off only, changed airing, DRM, permission, duplicate, conflict, lost response, exact confirmation and child guard")
    }
}
