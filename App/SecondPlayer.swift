import UIKit
import SwiftUI
import Security

// Store the paired preference in the same device-only Keychain as the remote.
// A fresh account, server, pairing or destination always requires a fresh choice.
private struct PairedChoice {
    let query:[String:Any]
    init?(_ room:HandoffRoom,server:PlexServer) {
        guard room.valid,room.serverID==server.id,let key=room.remoteLink,let target=room.playerID else{return nil}
        let scope=[server.scope,room.account,key,target].joined(separator:"|").digest
        query=[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"Luma.Shield.Choice",
               kSecAttrAccount as String:scope]
    }
    func read()->String {
        var q=query;q[kSecReturnData as String]=true
        var result:CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&result)==errSecSuccess,
              let bytes=result as? Data,let value=String(data:bytes,encoding:.utf8),
              ["Ask","Automatic"].contains(value) else{return "Off"}
        return value
    }
    func save(_ mode:String)->Bool {
        if mode=="Off" {
            return [errSecSuccess,errSecItemNotFound].contains(SecItemDelete(query as CFDictionary))
        }
        guard ["Ask","Automatic"].contains(mode) else{return false}
        let fields:[String:Any]=[kSecValueData as String:Data(mode.utf8),
            kSecAttrAccessible as String:kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status=SecItemUpdate(query as CFDictionary,fields as CFDictionary)
        if status==errSecItemNotFound {status=SecItemAdd(query.merging(fields){$1} as CFDictionary,nil)}
        return status==errSecSuccess && read()==mode
    }
}

extension Catalog {
    var playerChoice:(mode:String,target:String?) {
        guard let room=HandoffRoom.saved(for:api.server) else{return ("Off",nil)}
        if room.remoteLink != nil {
            let mode=PairedChoice(room,server:api.server)?.read() ?? "Off"
            return (mode,mode=="Off" ? nil : room.playerID)
        }
        guard let mode=prefs.string(forKey:scope+"secondPlayer"), ["Ask","Automatic"].contains(mode),
              let id=prefs.string(forKey:scope+"companion"),!id.isEmpty else{return ("Off",nil)}
        return (mode,id)
    }
    var transferMode:String {playerChoice.mode}
    private func choosePlayer(_ mode:String,room:HandoffRoom,target:String?) {
        if room.remoteLink != nil {
            guard (mode=="Off" || target==room.playerID),
                  PairedChoice(room,server:api.server)?.save(mode)==true else {
                error="Couldn’t save the second player setting. Check Settings before playing a film."
                return
            }
        } else if mode != "Off",let target {
            prefs.set(target,forKey:scope+"companion")
            prefs.set(mode,forKey:scope+"secondPlayer")
            return
        }
        prefs.removeObject(forKey:scope+"companion")
        prefs.removeObject(forKey:scope+"secondPlayer")
    }
    func saveRoom(_ room:HandoffRoom,mode:String,credential:Data?)throws {
        let server=api.server
        guard !restricted,room.valid,room.serverID==server.id,room.selectBeforePlay==true,
              let target=room.playerID,["Ask","Automatic","Off"].contains(mode) else{throw PlexProblem.invalid}
        let old=HandoffRoom.saved(for:server)
        if let link=room.remoteLink {
            if let credential {try ShieldCredential.store(credential,id:link)}
            _=try ShieldCredential.stored(link)
            guard PairedChoice(room,server:server)?.save(mode)==true else{
                if old?.remoteLink != link {ShieldCredential.forget(link)}
                throw ShieldProblem.unpaired
            }
        }
        try room.save(for:server)
        if let old,let link=old.remoteLink,link != room.remoteLink {
            _=PairedChoice(old,server:server)?.save("Off")
            ShieldCredential.forget(link)
        }
        prefs.removeObject(forKey:scope+"companion")
        prefs.removeObject(forKey:scope+"secondPlayer")
        if room.remoteLink==nil {choosePlayer(mode,room:room,target:target)}
    }
    func forgetRoom(){
        guard !restricted,let old=HandoffRoom.saved(for:api.server) else{return}
        choosePlayer("Off",room:old,target:nil)
        if let link=old.remoteLink {ShieldCredential.forget(link)}
        let key=HandoffRoom.key(api.server)
        prefs.set(true,forKey:key+".removed")
        prefs.removeObject(forKey:key)
        prefs.removeObject(forKey:scope+"companion")
        prefs.removeObject(forKey:scope+"secondPlayer")
    }
    func configurePlayer() {
        guard let room = HandoffRoom.saved(for:api.server) else { return }
        func choose(_ option:String) -> Choice {
            Choice(option,transferMode==option ? "checkmark":"circle") {
                if option == "Off" {
                    self.choosePlayer("Off",room:room,target:nil)
                    return
                }
                self.run("Looking for Plex on your second player…") {
                    let io=HandoffNetwork(api:self.api,room:room)
                    // Pairing already bound a destination. Configuring the preference
                    // should not wake the Shield or switch inputs.
                    let paired = room.serverID==self.api.server.id &&
                        (room.remoteLink.flatMap {try? ShieldCredential.stored($0)} != nil)
                    guard room.remoteLink==nil || paired else{
                        self.error="The Shield pairing is unavailable for this Plex server. Check the pairing before trying again."
                        return
                    }
                    var destination = paired ? room.playerID : nil
                    if destination==nil {destination=try? await io.discover().id}
                    guard let target=destination else {
                        if !Task.isCancelled { self.playerUnavailable() }
                        return
                    }
                    try Task.checkCancellation()
                    self.display(paired ? "Wake the Shield and open Plex when needed?" : "Use Plex at "+room.address+"?",[
                        Choice("Cancel"){},
                        Choice(option+"   ·   TrueHD, DTS:X and DTS-HD MA","tv"){
                            self.choosePlayer(option,room:room,target:target)
                        }
                    ])
                }
            }
        }
        display("Second player",["Off","Ask","Automatic"].map(choose))
    }
    func playerUnavailable(){
        error="Open Plex on the second player and choose your profile. Check Settings → Advanced → Allow Remote Control, then try again."
    }
    func transfer(_ detail:SceneDetail,at offset:Double?,plan:HandoffPlan,room:HandoffRoom,target:String) {
        run("Checking your second player…") {
            let flow=HandoffFlow(io:HandoffNetwork(api:self.api,room:room),target:target)
            let previous=UIApplication.shared.isIdleTimerDisabled
            UIApplication.shared.isIdleTimerDisabled=true
            defer {UIApplication.shared.isIdleTimerDisabled=previous}
            let end=await flow.run(plan){ text in
                if !Task.isCancelled { self.sentToPlayer=true; self.pending=text }
            }
            guard !Task.isCancelled else { return }
            self.sentToPlayer=false
            switch end {
            case .local:
                self.display("Second player unavailable",[
                    Choice("Play on this Apple TV","appletv"){self.startHere(detail,offset:offset)},
                    Choice("Cancel"){}
                ])
            case .stopped:
                let t=try await self.api.detail(plan.key)
                try Task.checkCancellation()
                var updated=detail
                updated.title=t
                self.apply(updated,seconds:t.offset,ended:t.watched && t.offset==0)
            case .wrongProfile:
                self.error="Plex started this title under another profile. Stop it on the second player and switch to the same Plex profile as Luma before trying again."
            case .uncertain:
                self.error="Plex didn’t confirm the selected track and position. Check the other player before trying again."
            case .lost:
                self.error="Lost contact during playback. Use the other remote to stop and select the Apple TV input."
            case .manual:
                self.error="The input or playback changed. Automatic switching has ended. Check the second player before retrying."
            }
        }
    }
}

// Native controls keep the tvOS keyboard and Siri Remote focus inside setup.
struct RoomSetup:View {
    @ObservedObject var model:Catalog
    @Environment(\.dismiss) private var dismiss
    @State private var receiver=""
    @State private var shield=""
    @State private var home="MPLAY"
    @State private var player="BD"
    @State private var message=""
    @State private var mode="Ask"
    @State private var checked:HandoffRoom?
    @State private var profiles=[(id:String,name:String)]()
    @State private var profile=0
    @State private var delivery:Data?
    @State private var importing=false
    @State private var forgetting=false
    @State private var work:Task<Void,Never>?
    private let labels=["MPLAY":"Media Player","BD":"Blu-ray","SAT/CBL":"Cable / Satellite","GAME":"Game"]
    private var existing:HandoffRoom? {HandoffRoom.saved(for:model.api.server)}
    private var bundle:String {Bundle.main.bundleIdentifier ?? ""}
    private var explain:String {
        if forgetting {return "This removes Luma’s input mapping and wake key on this Apple TV. Plex stays signed in."}
        if importing {return "On your Mac, run the pairing helper from your Luma folder. Enter the Shield’s code on the Mac. Return here and import the pairing within 15 minutes."}
        if checked != nil {return "Choose the same Plex profile on both devices. Automatic hands eligible TrueHD and DTS-HD titles to Plex on the Shield. Ask lets you decide each time."}
        return "Use the local IP addresses from Network Settings on each device. Leave Plex open and idle on the Shield. Select the Apple TV input on your Denon and turn off Zone 2."
    }
    var body:some View {
        ZStack {
            Color.ink.ignoresSafeArea()
            HStack(alignment:.center,spacing:105) {
                VStack(alignment:.leading,spacing:25) {
                    Label("LUMA   /   SETUP",systemImage:"tv.and.hifispeaker.fill")
                        .font(.system(size:25,weight:.semibold)).tracking(2).foregroundStyle(Color.amber)
                    Text(forgetting ? "Forget this room?" : importing ? "Wake the Shield" : checked==nil ? "Shield & receiver":"Playback")
                        .font(.system(size:59,weight:.bold))
                    Text(explain).font(.system(size:30)).lineSpacing(6).foregroundStyle(.white.opacity(0.84))
                    if importing {
                        Text("python3 Scripts/pair_shield.py").font(.system(size:24,design:.monospaced))
                        Text("App ID   "+bundle+"\nShield   "+shield).font(.system(size:24))
                    } else if checked==nil && !forgetting {
                        Text("Check devices reads status only. It won’t change inputs or start playback.").foregroundStyle(Color.amber).font(.system(size:24))
                    }
                    if work != nil {ProgressView().controlSize(.large)}
                    if !message.isEmpty {Text(message).font(.system(size:25,weight:.medium)).foregroundStyle(Color.amber)}
                }.frame(width:665,alignment:.leading)
                VStack(spacing:28) {
                    if forgetting {
                        row("Keep this room"){forgetting=false}
                        row("Forget room"){model.forgetRoom();dismiss()}
                    } else if importing {
                        row("Import pairing"){receive()}
                        row("Back to playback"){importing=false;message=""}
                    } else if let room=checked {
                        row("Plex profile   ·   "+profiles[profile].name){profile=(profile+1)%profiles.count}
                        row("Playback   ·   "+mode){mode=mode=="Ask" ? "Automatic":mode=="Automatic" ? "Off":"Ask"}
                        row(room.remoteLink==nil ? "Pair for wake   ·   Optional":"Wake paired   ·   Replace"){importing=true;message=""}
                        if room.remoteLink != nil {
                            row("Remove wake pairing"){checked?.remoteLink=nil;delivery=nil}
                        }
                        Text(room.remoteLink==nil ? "Keep Plex open on the Shield for handoff." : "Luma can wake the Shield and launch Plex.")
                            .font(.system(size:24)).foregroundStyle(.white.opacity(0.85))
                        row("Save room"){save(room)}
                        row("Edit devices"){reset()}
                    } else {
                        TextField("Denon IP address",text:$receiver).keyboardType(.numbersAndPunctuation)
                        TextField("Shield IP address",text:$shield).keyboardType(.numbersAndPunctuation)
                        row("Apple TV input   ·   "+(labels[home] ?? home)){home=next(home,except:player)}
                        row("Shield input   ·   "+(labels[player] ?? player)){player=next(player,except:home)}
                        row("Check devices"){check()}
                        if existing != nil {row("Forget room…"){forgetting=true;message=""}}
                        row("Cancel"){dismiss()}
                    }
                }.frame(width:720).disabled(work != nil)
            }
        }
        .onAppear {
            if let room=existing {
                receiver=room.host;shield=room.address;home=room.home;player=room.player
            }
        }
        .onExitCommand{
            if let work {work.cancel();self.work=nil;message=""}
            else if forgetting || importing {forgetting=false;importing=false;message=""}
            else if checked != nil {reset()}
            else {dismiss()}
        }
        .onDisappear {work?.cancel()}
    }
    private func row(_ text:String,action:@escaping ()->Void)->some View {
        Button(action:action){Text(text).lineLimit(1).minimumScaleFactor(0.7).frame(width:625,alignment:.leading)}
    }
    private func next(_ input:String,except:String)->String {
        let list=HandoffRoom.inputs.filter{$0 != except}
        return list[((list.firstIndex(of:input) ?? 0)+1)%list.count]
    }
    private func reset(){checked=nil;delivery=nil;message="";mode="Ask";profile=0}
    private func check(){
        guard work==nil,!model.restricted else{return}
        receiver=receiver.trimmingCharacters(in:.whitespacesAndNewlines)
        shield=shield.trimmingCharacters(in:.whitespacesAndNewlines)
        guard receiver.privateV4,shield.privateV4,receiver != shield,home != player else{
            message="Use two different private IPv4 addresses and two different inputs.";return
        }
        work=Task { @MainActor in
            defer {if !Task.isCancelled {work=nil}}
            let api=model.api
            message="Reading Plex profiles…"
            guard let response=try? await api.container("/accounts"),!Task.isCancelled else{
                if !Task.isCancelled {message="Cannot list profiles. Use your Plex server owner account."};return
            }
            let accounts=HandoffRoom.profiles(response)
            guard let first=accounts.first else{message="No Plex profiles found. Check the server owner account.";return}
            var room=HandoffRoom(host:receiver,home:home,player:player,address:shield,account:first.id)
            message="Checking the receiver…"
            guard let source=try? await HandoffNetwork(api:api,room:room).source(),source==home,!Task.isCancelled else{
                if !Task.isCancelled {message="Check Denon network control, Zone 2 and the Apple TV input."};return
            }
            message="Checking Plex on the Shield…"
            do {
                room.playerID=try await CompanionRoute.identify(room:room,client:api.server.client)
                room.serverID=api.server.id;room.selectBeforePlay=true
                try Task.checkCancellation()
                let io=HandoffNetwork(api:api,room:room)
                guard try await io.discover().id==room.playerID else{throw TransferIssue.invalid}
                _=try await io.sessions()
                try Task.checkCancellation()
                if let old=existing,old.address==room.address,old.playerID==room.playerID {
                    if let id=old.remoteLink,(try? ShieldCredential.stored(id)) != nil {room.remoteLink=id}
                    profile=accounts.firstIndex(where:{$0.id==old.account}) ?? 0
                    if old.host==receiver,old.home==home,old.player==player {mode=model.transferMode}
                }
                profiles=accounts;checked=room;message="Devices found. Confirm the Plex profile before saving."
            } catch {
                if !Task.isCancelled {message="Check the Shield address and Plex remote control. Stop playback and leave Plex open on your profile."}
            }
        }
    }
    private func receive(){
        guard work==nil,checked != nil else{return}
        message="Checking the pairing…"
        work=Task { @MainActor in
            defer {if !Task.isCancelled {work=nil}}
            do {
                let (id,data)=try await ShieldCredential.receive(host:shield)
                try Task.checkCancellation()
                checked?.remoteLink=id;delivery=data;importing=false;message="Pairing verified. Save the room to keep it."
            }catch{
                if !Task.isCancelled {message="Couldn’t verify the pairing. Check the Shield address and run the helper again."}
            }
        }
    }
    private func save(_ room:HandoffRoom) {
        let final=HandoffRoom(host:room.host,home:room.home,player:room.player,address:room.address,
            account:profiles[profile].id,playerID:room.playerID,serverID:room.serverID,selectBeforePlay:true,remoteLink:room.remoteLink)
        do {
            try model.saveRoom(final,mode:mode,credential:delivery)
            dismiss()
        }catch{message="Couldn’t save the room. Check the pairing or remove wake and retry."}
    }
}
