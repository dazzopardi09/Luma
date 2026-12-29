import Foundation

/// A user-supplied file link, never a web page, saved account or Plex token.
struct MediaLink {
    let url:URL
    let repack:Bool
    var name:String { url.lastPathComponent }
    init?(_ text:String){
        let cleaned=text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard let parsed=URLComponents(string:cleaned),
              parsed.scheme?.lowercased()=="https",let host=parsed.host,!host.isEmpty,
              parsed.user==nil,parsed.password==nil,parsed.fragment==nil,
              let url=parsed.url,["m3u8","mp4","mov","m4v","mkv"].contains(url.pathExtension.lowercased())
        else {return nil}
        self.url=url
        repack=url.pathExtension.lowercased()=="mkv"
    }
}
