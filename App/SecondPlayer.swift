import UIKit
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
        guard let room=HandoffRoom.local else{return ("Off",nil)}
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
    func configurePlayer() {
        guard let room = HandoffRoom.local else { return }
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
                self.error="Plex started this film under another profile. Stop it on the second player and switch to the same Plex profile as Luma before trying again."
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
