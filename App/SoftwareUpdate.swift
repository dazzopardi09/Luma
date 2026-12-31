import Foundation
import CryptoKit
#if os(tvOS)
import UIKit
#endif

/// The TV never downloads an executable. The paired Mac checks this exact
/// release independently before it accepts a short-lived request.
struct LumaRelease: Decodable {
    let schema: Int
    let build: Int
    let notes: [String]
    var digest = ""
    enum CodingKeys: String, CodingKey { case schema, build, notes }

    static func parse(_ data: Data) throws -> Self {
        guard data.count <= 65536 else { throw URLError(.dataLengthExceedsMaximum) }
        var result = try JSONDecoder().decode(Self.self, from: data)
        guard result.schema == 1, (1...999999).contains(result.build),
              (1...3).contains(result.notes.count), result.notes.allSatisfy({
                  (1...88).contains($0.count) && $0.rangeOfCharacter(from: .controlCharacters) == nil
              }) else { throw URLError(.cannotParseResponse) }
        result.digest = SHA256.hash(data: data).map { String(format: "%02x",$0) }.joined()
        return result
    }

    static let address = URL(string: "https://raw.githubusercontent.com/dazzopardi09/Luma/main/Updates.json")!
    static func latest() async throws -> Self {
        let config = URLSessionConfiguration.ephemeral
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 12
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(from: address)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.url == address
        else { throw URLError(.badServerResponse) }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 65536 else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return try parse(data)
    }
}

struct MacUpdate {
    let id = UUID().uuidString
    let folder: URL
    let release: LumaRelease
    let current: Int
    private var request: URL { folder.appendingPathComponent("LumaUpdate.json") }
    struct Reply: Decodable { let id: String; let phase: String }
    func status() -> String? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("LumaUpdateStatus.json")),
              data.count < 1024, let reply = try? JSONDecoder().decode(Reply.self, from: data),
              reply.id == id else { return nil }
        return reply.phase
    }
    func pulse(ready: Bool) throws {
        let obj: [String:Any] = ["id":id, "from":current, "build":release.build, "digest":release.digest,
                                 "time":Int(Date().timeIntervalSince1970), "ready":ready]
        try JSONSerialization.data(withJSONObject: obj).write(to: request, options: .atomic)
    }
    func stop() { try? FileManager.default.removeItem(at: request) }
}

@MainActor extension Catalog {
    var installedVersion: Int {
        Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0
    }

    func checkVersion(manual: Bool = false) {
        guard !restricted, macUpdate == nil else { return }
        if !manual && prefs.bool(forKey: "luma.updates.off") { return }
        versionTask?.cancel()
        if manual { versionMenu(checking: true) }
        versionTask = Task { [weak self] in
            let release = try? await LumaRelease.latest()
            guard !Task.isCancelled, let self, !self.restricted, self.macUpdate == nil else { return }
            self.availableVersion = release
            #if os(tvOS)
            // A single local diagnostic for support. No identifiers, account data or log uploads.
            if let folder = FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask).first {
                let check: [String:Int] = ["installed":self.installedVersion,"latest":release?.build ?? 0,
                                            "manual":manual ? 1:0,"checked":Int(Date().timeIntervalSince1970)]
                try? JSONEncoder().encode(check).write(to:folder.appendingPathComponent("LumaVersionCheck.json"),options:.atomic)
            }
            #endif
            if self.panel?.title == "Software updates" {
                self.versionMenu()
            } else if !manual, let release, release.build > self.installedVersion,
                      self.prefs.integer(forKey: "luma.updates.later") != release.build {
                // Never take focus away from a person browsing or playing.
                self.versionNotice = release.build
            }
        }
    }

    func versionMenu(checking: Bool = false, message: String? = nil) {
        guard !restricted else { return }
        let auto = !prefs.bool(forKey: "luma.updates.off")
        var rows = [Choice]()
        var note = "Installed · Luma \(installedVersion)"
        if checking {
            note += "\nChecking GitHub…"
        } else if let release = availableVersion {
            if release.build > installedVersion {
                note += "\nLuma \(release.build) is available\n" + release.notes.joined(separator:"\n")
                rows.append(Choice("Update now","arrow.down.circle.fill") { self.beginUpdate(release) })
                rows.append(Choice("Later","clock") {
                    self.prefs.set(release.build,forKey:"luma.updates.later")
                    self.versionNotice = nil
                })
                note += "\nKeep this screen open and your paired Mac awake."
            } else {
                note += "\nYou’re up to date."
                if release.build == installedVersion {
                    note += "\n\nWhat’s new\n" + release.notes.joined(separator:"\n")
                }
            }
        } else {
            note += "\nCouldn’t check GitHub. Check your connection and try again."
        }
        if !checking {
            rows.append(Choice("Check now","arrow.clockwise") { self.checkVersion(manual:true) })
            rows.append(Choice("Check on launch · " + (auto ? "On":"Off"),auto ? "checkmark.circle":"circle") {
                self.prefs.set(auto,forKey:"luma.updates.off")
                if auto { self.versionNotice = nil }
                self.versionMenu()
            })
            rows.append(Choice("How to set up your Mac","desktopcomputer") {
                self.panel = SheetMenu(title:"Set up updates", items:[Choice("Done"){ self.versionMenu() }],
                    note:"On your paired Mac, open Renew Luma.command from the Luma folder. Choose 5 to enable TV updates and signing renewal.\n\nLeave the Mac awake and signed in during an update. You can watch without it.")
            })
        } else { rows.append(Choice("Close"){ self.versionTask?.cancel() }) }
        panel = SheetMenu(title:"Software updates", items:rows, note:message ?? note)
    }

    func stopUpdate() {
        updateTask?.cancel()
        updateTask = nil
        macUpdate?.stop()
        macUpdate = nil
        committingUpdate = false
        #if os(tvOS)
        if restoreIdleTimer { UIApplication.shared.isIdleTimerDisabled = false }
        restoreIdleTimer = false
        #endif
    }

    func leaveUpdates() {
        guard macUpdate != nil else { return }
        stopUpdate()
        panel = nil
        trail.removeAll()
    }

    func beginUpdate(_ release:LumaRelease) {
        guard !restricted, macUpdate == nil, release.build > installedVersion,
              release.digest == availableVersion?.digest, play == nil, trailerPlayer == nil, sportPlayer == nil,
              let folder = FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask).first else { return }
        versionTask?.cancel()
        let job = MacUpdate(folder:folder,release:release,current:installedVersion)
        macUpdate = job
        #if os(tvOS)
        restoreIdleTimer = !UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
        #endif
        versionNotice = nil
        let waiting = "Keep Luma open and your paired Mac awake. Allow a minute for the helper to connect."
        panel = SheetMenu(title:"Updating to Luma \(release.build)", items:[
            Choice("Cancel","xmark.circle"){ self.stopUpdate(); self.versionMenu() }
        ], note:waiting)
        updateTask = Task { [weak self] in
            var connected = false
            var readySince: Int?
            for tick in 0...1200 {
                guard let self, !Task.isCancelled, self.macUpdate?.id == job.id else { return }
                let phase = job.status()
                if phase != nil { connected = true }
                var problem: String?
                switch phase {
                case "building": self.panel?.note = "Your Mac is building Luma. The first build can take several minutes. Keep this screen open."
                case "signing": self.panel?.note = "Signing with your Apple development profile…"
                case "ready":
                    readySince = readySince ?? tick
                    self.committingUpdate = true
                    self.panel?.items = []
                    self.panel?.note = "Installing Luma \(release.build)… Luma will close. Reopen it from the Apple TV Home Screen."
                case "manual": problem = "This update needs a new Mac setup. Follow the update steps in the GitHub installation guide."
                case "failed": problem = "The Mac couldn’t complete this update. Check Renew Luma.command on your Mac before retrying."
                default: break
                }
                if !connected && tick >= 150 { problem = "No reply from your Mac. Check that it’s awake, paired and set up for updates." }
                if tick == 1200 || readySince.map({tick - $0 > 120}) == true {
                    problem = "Installation hasn’t been confirmed. Check the version before retrying."
                }
                do { if problem == nil { try job.pulse(ready:self.committingUpdate) } }
                catch { problem = "Couldn’t save the update request. Check Apple TV storage and try again." }
                if let problem {
                    self.stopUpdate()
                    self.panel = SheetMenu(title:"Update paused",items:[Choice("Back to updates"){self.versionMenu()}],note:problem)
                    return
                }
                do { try await Task.sleep(nanoseconds:1_000_000_000) } catch { return }
            }
        }
    }
}
