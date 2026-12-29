import Foundation

enum PairingFixture {
    static func main() throws {
        let data=FileHandle.standardInput.readDataToEndOfFile()
        let value=try PropertyListDecoder().decode(ShieldCredential.Delivery.self,from:data)
        let host="10.1.1.2"
        precondition((try? value.unpack(for:"10.1.1.3"))==nil)
        precondition((try? value.unpack(for:host,now:value.created.addingTimeInterval(901)))==nil)
        let (id,credential)=try value.unpack(for:host)
        precondition(id.count==64 && credential.peer.count>100)
        print("PASS temporary Mac pairing imported in memory, stale and mismatched device rejected")
    }
}
