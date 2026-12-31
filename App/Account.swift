import SwiftUI
import Security

enum Vault {
    static let query:[String:Any]=[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"Luma.Plex.local",kSecAttrAccount as String:"server"]
    static func load() throws ->PlexServer? {
        var q=query;q[kSecReturnData as String]=true
        var result:CFTypeRef?
        let status=SecItemCopyMatching(q as CFDictionary,&result)
        if status==errSecItemNotFound {return nil}
        guard status==errSecSuccess,let data=result as? Data else {throw PlexProblem.unavailable}
        return try JSONDecoder().decode(PlexServer.self,from:data)
    }
    static func save(_ server:PlexServer)throws {
        let values:[String:Any]=[kSecValueData as String:try JSONEncoder().encode(server),kSecAttrAccessible as String:kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status=SecItemUpdate(query as CFDictionary,values as CFDictionary)
        if status==errSecItemNotFound {status=SecItemAdd(query.merging(values){$1} as CFDictionary,nil)}
        guard status==errSecSuccess else {throw PlexProblem.invalid}
    }
    static func clear()->Bool { [errSecSuccess,errSecItemNotFound].contains(SecItemDelete(query as CFDictionary)) }
}
extension Color {
    static let ink=Color(red:0.045,green:0.055,blue:0.08)
    static let amber=Color(red:1,green:0.73,blue:0.27)
}
struct Brand:View {
    var body:some View {
        HStack(spacing:15){
            Image(systemName:"circle.righthalf.filled").foregroundStyle(Color.amber).font(.system(size:41,weight:.semibold))
            Text("LUMA").tracking(7).font(.system(size:31,weight:.bold))
        }.foregroundStyle(.white)
    }
}
private struct LinkButtonStyle:ButtonStyle {
    @Environment(\.isFocused) private var focused
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.system(size:28,weight:.semibold))
            .padding(.horizontal,27).padding(.vertical,18)
            .foregroundStyle(focused ? Color.ink:Color.white)
            .background(focused ? Color.white:Color.white.opacity(0.15),in:RoundedRectangle(cornerRadius:18))
            .scaleEffect(configuration.isPressed ? 0.96:focused ? 1.04:1)
    }
}
struct LinkInstructions:View {
    let code:String,expires:Date
    let refresh:()->Void,cancel:()->Void
    var body:some View {
        VStack(alignment:.leading,spacing:32){
            Text("On your phone, visit").font(.system(size:31))
            Text("plex.tv/link").font(.system(size:53,weight:.semibold))
            Text(code).tracking(20).font(.system(size:95,weight:.bold,design:.rounded)).foregroundStyle(Color.amber)
            TimelineView(.periodic(from:.now,by:1)){ tick in
                let seconds=max(0,Int(ceil(expires.timeIntervalSince(tick.date))))
                Text(seconds>0 ? "Code expires in "+DisplayTime.format(Double(seconds)):"Code expired. Request a new code.")
                    .font(.system(size:29)).monospacedDigit()
            }
            HStack(spacing:34){
                Button("New code",action:refresh)
                Button("Cancel",action:cancel)
            }
        }.buttonStyle(LinkButtonStyle()).onExitCommand(perform:cancel)
    }
}
struct ConfirmLibrary:View {
    let account:String,servers:[PlexServer]
    let choose:(PlexServer)->Void,reset:()->Void
    var body:some View {
        VStack(alignment:.leading,spacing:30){
            Text("Confirm your Plex account").font(.system(size:42,weight:.bold))
            Label(account,systemImage:"person.crop.circle").font(.system(size:36,weight:.semibold))
                .foregroundStyle(Color.amber).lineLimit(1).minimumScaleFactor(0.7)
            Text("Choose a server to save this account on your Apple TV.").font(.system(size:28))
            ScrollView {
                VStack(alignment:.leading,spacing:26){
                    ForEach(servers){server in
                        Button {choose(server)} label:{
                            VStack(alignment:.leading,spacing:5){
                                Text(server.name).font(.system(size:30,weight:.semibold)).lineLimit(1)
                                Text(server.address).font(.system(size:21)).lineLimit(1)
                            }.frame(width:526,alignment:.leading)
                        }
                    }
                }.padding(33)
            }.frame(height:servers.count>1 ? 300:175)
            Button("Use a different account",action:reset)
        }.buttonStyle(LinkButtonStyle()).onExitCommand(perform:reset)
    }
}
struct Portal:View {
    @State var active:PlexServer?
    @State var lockedServer:PlexServer?
    @Environment(\.scenePhase) private var phase
    func activate(_ selected:PlexServer){
        lockedServer=nil;active=selected
    }
    @State var choices=[PlexServer]()
    @State private var linkName=""
    @State var warning=""
    @State var code=""
    @State private var pinExpiry=Date.distantPast
    @State var status="Opening your library"
    @State var files=false
    @State var link:Task<Void,Never>?
    @State var attempt=UUID()
    @State var confirm:PlexServer?
    @State var started=false
    @State var cached=false
    @State var welcome=false
    @State private var blocked=false
    private var known:[String:String] {
        guard let url=Bundle.main.url(forResource:"Server",withExtension:"plist"),
              let data=try? Data(contentsOf:url) else{return [:]}
        return (try? PropertyListDecoder().decode([String:String].self,from:data)) ?? [:]
    }
    var servers:[PlexServer]{PlexAPI.consolidate(choices,preferred:known["host"])}
    var body:some View {
        ZStack{
            Color.ink.ignoresSafeArea()
            if blocked {
                VStack(spacing:28) {
                    Text("Unable to read this Apple TV’s account").font(.title)
                    Button("Retry"){resume()}
                }
            }else if let lockedServer {
                FamilyPicker(server:lockedServer,sections:[],manage:false,locked:true,choose:activate)
            }else if let active {
                Cinema(server:active,welcome:welcome && active.viewer==nil,chooseProfile:{welcome=false;activate($0)},disconnect:{
                    if Vault.clear(){self.active=nil;cached=false;choices=[];status="";warning="";code="";link=nil}
                },files:{files=true}).id(active.scope)
            }else{
                RadialGradient(colors:[Color(red:0.26,green:0.21,blue:0.14),.clear],center:.topTrailing,startRadius:12,endRadius:1450).ignoresSafeArea()
                HStack(spacing:110){
                    VStack(alignment:.leading,spacing:36){
                        Brand()
                        Spacer().frame(height:42)
                        Text("Your library.\nYour living room.").font(.system(size:78,weight:.bold)).lineSpacing(3)
                        Text("Connect directly to your Plex server.\nKeep it on while you watch.").font(.system(size:34)).foregroundStyle(.white.opacity(0.78))
                        if !warning.isEmpty {Text(warning).font(.system(size:27)).foregroundStyle(Color.amber).frame(maxWidth:700,alignment:.leading)}
                    }.frame(width:740,alignment:.leading)
                    VStack(alignment:.leading,spacing:34){
                        if let s=confirm {
                            Text("Trust this local network?").font(.system(size:42,weight:.bold))
                            Text("The secure address didn’t connect. \(s.name) at \(s.base.host ?? "") offers HTTP. On this network, people able to read local traffic could see your Plex session and media.").font(.system(size:29))
                            Button("Use this trusted network"){connect(s)}
                            Button("Cancel"){confirm=nil}
                        } else if !choices.isEmpty {
                            ConfirmLibrary(account:linkName,servers:servers,choose:choose,reset:{choices=[];linkName="";reset()})
                        } else if !code.isEmpty {
                            LinkInstructions(code:code,expires:pinExpiry,refresh:begin,cancel:reset)
                        } else if !status.isEmpty {
                            HStack(spacing:24){ProgressView();Text(status)}
                            Button("Cancel"){reset()}
                        } else {
                            if cached {Button("Reconnect"){resume()}}
                            Button(cached ? "Link another account":"Link Plex"){begin()}
                            Button("Open network files"){files=true}
                        }
                    }.frame(width:710,alignment:.leading)
                }
            }
        }.preferredColorScheme(.dark)
        .onAppear{if !started {started=true;resume()}}
        .onChange(of:phase){_,p in
            guard p == .background,let selected=active,selected.viewer==nil else{return}
            if (try? Household.load(selected).enabled) != false {
                files=false;lockedServer=selected;active=nil
            }
        }
        .fullScreenCover(isPresented:$files){Shelf()}
    }
    func reset(){
        attempt=UUID();link?.cancel();link=nil;code="";status="";confirm=nil;warning=""
    }
    func resume(){
        reset()
        do {
            blocked=false
            if let s=try Vault.load(){
                RoomUpgrade.restore(s)
                cached=true
                // Gate a protected account before an offline connection, cancellation
                // or timeout can reveal the unrestricted account and SMB screen.
                if try Household.load(s).enabled {lockedServer=s;return}
                connect(s)
            }
            #if LUMA_REVIEW
            elseIfNeeded()
            #endif
        }catch{blocked=true}
    }
    #if LUMA_REVIEW
    func elseIfNeeded(){if !cached && Review.enabled{begin()}}
    #endif
    func connect(_ target:PlexServer){
        var s=target
        if target.tlsName==nil {
            if let host=target.base.host,let tls=target.localTLS(host) {s=tls}
            else if target.base.scheme=="http",confirm==nil,known["plexServerID"]==target.id,
                    let host=known["plexTLS"],let tls=target.localTLS(host){s=tls}
        }
        let alternatives=choices
        reset();choices=[];status="Connecting to "+s.name
        let current=attempt
        link=Task{
            do{
                let p=PlexAPI(s)
                try await p.verify()
                _=try await p.sections()
                guard current==attempt else{return}
                try Vault.save(s)
                linkName=""
                welcome = !alternatives.isEmpty || !cached
                cached=true;status=""
                if (try? Household.load(s).enabled) != false {lockedServer=s}
                else {activate(s)}
            }catch{
                guard current==attempt else{return}
                status=""
                if s.base.scheme=="https",let backup=alternatives.first(where:{$0.id==s.id && $0.address==s.address && $0.base.scheme=="http"}) {
                    choices=alternatives;confirm=backup
                    #if LUMA_REVIEW
                    Review.note(["stage":"trust"])
                    #endif
                }else{choices=alternatives;warning=error is PlexProblem ? error.localizedDescription:PlexProblem.unavailable.localizedDescription}
            }
        }
    }
    func choose(_ s:PlexServer){ if s.base.scheme=="https"{connect(s)}else{confirm=s} }
    func begin(){
        reset();status="Requesting your code"
        let current=attempt
        link=Task{
            do{
                let client=UUID().uuidString
                let pin=try await PlexAPI.pin(client)
                guard current==attempt else{return}
                let id=pin.i("id");code=pin.s("code")
                guard id>0,!code.isEmpty else{throw PlexProblem.invalid}
                #if LUMA_REVIEW
                Review.note(["stage":"link","length":code.count])
                #endif
                let expires=Date().addingTimeInterval(Double(pin.i("expiresIn")>0 ? pin.i("expiresIn"):300))
                pinExpiry=expires
                while Date()<expires {
                    try await Task.sleep(nanoseconds:2_000_000_000)
                    guard current==attempt,Date()<expires else{break}
                    let check=try await PlexAPI.pin(client,id:id)
                    guard current==attempt else{return}
                    guard Date()<expires else{break}
                    if !check.s("authToken").isEmpty {
                        code="";status="Finding your Plex server"
                        let name=try await PlexAPI.linkedName(client,token:check.s("authToken"))
                        guard current==attempt else{return}
                        let matches=try await PlexAPI.discover(client,token:check.s("authToken"))
                        guard current==attempt else{return}
                        linkName=name;choices=matches;status=""
                        return
                    }
                }
                throw PlexProblem.login
            }catch{
                guard current==attempt else{return}
                #if LUMA_REVIEW
                Review.note(["stage":"link-error"])
                #endif
                status="";code="";warning=error is PlexProblem ? error.localizedDescription:"Couldn’t link to Plex. Please request another code."
            }
        }
    }
}

// One-time upgrade for previously paired development installations. This is
// opt-in through a paired Mac launch, never a URL, network or account import.
// No passwords, pairing credentials or server tokens are accepted.
private struct RoomUpgrade:Decodable {
    let serverID:String
    let room:HandoffRoom
    let sports:SportsSettings
    let taste:Data
    let listCertificate:Data
    let traktClientID:String
    let created:Date

    static func restore(_ server:PlexServer) {
        let args=ProcessInfo.processInfo.arguments
        guard server.viewer==nil,let n=args.firstIndex(of:"restoreRoom"),
              args.indices.contains(n+1),let id=UUID(uuidString:args[n+1]),
              let folder=FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask).first else{return}
        let input=folder.appendingPathComponent(id.uuidString+".plist")
        let result=folder.appendingPathComponent(id.uuidString+".result")
        let fm=FileManager.default
        guard fm.fileExists(atPath:input.path) else{return}
        defer {try? fm.removeItem(at:input)}
        let prefs=UserDefaults.standard
        guard let attrs=try? input.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]),
              attrs.isRegularFile==true,attrs.isSymbolicLink != true,(attrs.fileSize ?? Int.max)<300000,
              let bytes=try? Data(contentsOf:input),
              let state=try? PropertyListDecoder().decode(Self.self,from:bytes),
              abs(state.created.timeIntervalSinceNow)<600,
              state.serverID==server.id,state.room.serverID==server.id,state.room.valid,state.room.selectBeforePlay==true,
              let link=state.room.remoteLink,(try? ShieldCredential.stored(link)) != nil,
              state.sports.tuner?.valid==true,
              PickProfile.load(server,bytes:state.taste) != nil,
              SecCertificateCreateWithData(nil,state.listCertificate as CFData) != nil,
              Trakt(client:state.traktClientID).configured else{return}
        let prefix="plex."+server.scope
        guard !prefs.bool(forKey:prefix+".legacyImported") else{return}
        let key=HandoffRoom.key(server)
        if !prefs.bool(forKey:key+".removed"),prefs.object(forKey:key)==nil {
            do {try state.room.save(for:server,prefs:prefs)} catch {return}
        }
        if prefs.object(forKey:SportsSettings.key(server))==nil {state.sports.save(server,prefs:prefs)}
        prefs.set(state.taste,forKey:prefix+".taste")
        prefs.set(state.listCertificate,forKey:prefix+".listCertificate")
        prefs.set(state.traktClientID,forKey:"Luma.traktClientID")
        if HandoffRoom.saved(for:server)?.remoteLink==link,
           SportsSettings.read(server).tuner==state.sports.tuner,
           SportsSettings.read(server).providers==state.sports.providers,
           PickProfile.load(server) != nil,ListConnection.certificate(for:server)==state.listCertificate,
           Trakt.clientID==state.traktClientID {
            do {
                try Data("restored".utf8).write(to:result,options:.atomic)
                prefs.set(true,forKey:prefix+".legacyImported")
            } catch {return}
        }
    }
}
