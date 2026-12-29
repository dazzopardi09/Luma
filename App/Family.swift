import SwiftUI
import Security

struct Household:Codable {
    var pin=""
    var viewers=[Viewer]()
    var failures=0
    var blockedUntil=Date.distantPast
    var enabled:Bool {!pin.isEmpty}
    private static func query(_ host:PlexServer)->[String:Any]{
        [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"Luma.Family.local",kSecAttrAccount as String:host.id.digest]
    }
    static func load(_ host:PlexServer)throws->Household{
        var q=query(host);q[kSecReturnData as String]=true
        var value:CFTypeRef?
        let code=SecItemCopyMatching(q as CFDictionary,&value)
        if code==errSecItemNotFound{return Household()}
        guard code==errSecSuccess,let data=value as? Data else{throw PlexProblem.invalid}
        let saved=try JSONDecoder().decode(Self.self,from:data)
        guard saved.pin.utf8.count==4,saved.pin.utf8.allSatisfy({(48...57).contains($0)}) else{throw PlexProblem.invalid}
        return saved
    }
    func save(_ host:PlexServer)throws{
        guard enabled else{throw PlexProblem.invalid}
        let q=Self.query(host)
        let attr:[String:Any]=[kSecValueData as String:try JSONEncoder().encode(self),kSecAttrAccessible as String:kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var code=SecItemUpdate(q as CFDictionary,attr as CFDictionary)
        if code==errSecItemNotFound {code=SecItemAdd(q.merging(attr){$1} as CFDictionary,nil)}
        guard code==errSecSuccess else{throw PlexProblem.invalid}
    }
    mutating func check(_ value:String,host:PlexServer)throws->Bool{
        guard enabled,blockedUntil<=Date() else{return false}
        let match=value==pin
        failures=match ? 0:failures+1
        if failures>=5 {blockedUntil=Date().addingTimeInterval(60);failures=0}
        try save(host);return match
    }
}
struct FamilyPicker:View{
    let server:PlexServer,sections:[Section],manage:Bool
    var locked=false
    let choose:(PlexServer)->Void
    @Environment(\.dismiss) var dismiss
    @State private var book:Household?
    @State private var mode="profiles"
    @State private var digits=""
    @State private var confirm=""
    @State private var error=""
    @State private var draft=Viewer(name:"",libraries:[])
    var body:some View{
        ZStack {
            Color.ink.ignoresSafeArea()
            RadialGradient(colors:[Color.amber.opacity(0.13),.clear],center:.topLeading,startRadius:10,endRadius:1450).ignoresSafeArea()
            HStack(alignment:.center,spacing:92){
                VStack(alignment:.leading,spacing:26){
                    Brand()
                    Text(mode=="edit" ? "Choose libraries":mode=="setup" ? "Parent PIN":mode=="profiles" ? "Who’s watching?":"Family profiles")
                        .font(.system(size:63,weight:.bold)).lineLimit(2)
                    Text("The main profile uses Plex history. Family profiles have their own history and preferences on this Apple TV.").font(.system(size:30))
                    Text("Family profiles see only the libraries you allow. Streaming, external players and network files are unavailable to them.").font(.system(size:26)).foregroundStyle(.white.opacity(0.76))
                    if !error.isEmpty {Text(error).font(.system(size:25)).foregroundStyle(Color.amber)}
                }.frame(width:650,alignment:.leading)
                ScrollView{
                    VStack(alignment:.leading,spacing:28){
                        if let b=book {controls(b)}
                        else if error.isEmpty {ProgressView()}
                        else {Button("Retry"){load()}}
                        if !locked {Button("Back to Luma"){dismiss()}}
                    }.frame(width:710,alignment:.leading).padding(50)
                }.frame(width:840,height:840)
            }
        }.preferredColorScheme(.dark).onAppear{load()}
        .onExitCommand {if mode=="edit" {mode="manage";error=""}else if mode=="unlock"{mode="profiles";digits="";error=""}else if !locked {dismiss()}}
        .interactiveDismissDisabled(locked)
    }
    func load(){
        do{
            let b=try Household.load(server);book=b;error=""
            mode=manage && server.viewer==nil ? (b.enabled ? "manage":"setup"):"profiles"
        }catch{self.error="Family settings couldn’t be read. Please try again."}
    }
    func switchTo(_ viewer:Viewer?){
        var host=server;host.viewer=viewer
        if !locked {dismiss()}
        digits="";confirm="";error=""
        choose(host)
    }
    func persist(_ changed:Household){
        do {try changed.save(server);book=changed;mode="manage";digits="";confirm="";error=""}
        catch {self.error="Couldn’t save family settings in Keychain."}
    }
    @ViewBuilder func controls(_ b:Household)->some View {
        switch mode {
        case "profiles":
            ForEach(b.viewers){person in
                Button {switchTo(person)} label:{Label(person.name,systemImage:"person.circle.fill")}
            }
            Button {digits="";mode="unlock"} label:{Label("Main profile",systemImage:"lock.fill")}
        case "unlock":
            SecureField("Parent PIN",text:$digits)
            Button("Unlock"){
                do{
                    var copy=b
                    let ok=try copy.check(digits,host:server)
                    book=copy;digits=""
                    if ok {switchTo(nil)}else{error=copy.blockedUntil>Date() ? "Try again in a minute.":"Check your PIN."}
                }catch{self.error="Couldn’t verify the parent PIN."}
            }
        case "setup":
            Text("Choose four digits and keep them safe. Luma will ask before opening the main profile.").font(.system(size:27))
            SecureField("New PIN",text:$digits)
            SecureField("Confirm PIN",text:$confirm)
            Button("Save PIN"){
                guard digits==confirm,digits.utf8.count==4,digits.utf8.allSatisfy({(48...57).contains($0)}) else{error="Enter the same four digits twice.";return}
                var copy=b;copy.pin=digits;persist(copy)
            }
        case "edit":
            TextField("First name",text:$draft.name)
            Button("Save profile"){
                let name=draft.name.trimmingCharacters(in:.whitespacesAndNewlines)
                guard (1...24).contains(name.count),!draft.libraries.isEmpty,!b.viewers.contains(where:{$0.id != draft.id && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame})
                else{error="Choose a unique name of up to 24 characters and at least one library.";return}
                var copy=b;draft.name=name
                if let n=copy.viewers.firstIndex(where:{$0.id==draft.id}){copy.viewers[n]=draft}
                else{copy.viewers.append(draft)}
                persist(copy)
            }
            ForEach(sections){section in
                Button {if !draft.libraries.insert(section.id).inserted {draft.libraries.remove(section.id)}} label:{
                    Label(section.title,systemImage:draft.allows(section.id) ? "checkmark.circle.fill":"circle")
                }
            }
        default:
            Button("Switch profile"){mode="profiles";error=""}
            Button("Add profile"){draft=Viewer(name:"",libraries:[]);mode="edit";error=""}
            ForEach(b.viewers){person in
                Button("Edit "+person.name){draft=person;mode="edit";error=""}
            }
            Button("Change parent PIN"){mode="setup";digits="";confirm=""}
        }
    }
}
