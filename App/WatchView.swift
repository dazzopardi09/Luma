import SwiftUI
import CoreImage

struct WatchView:View {
    let watch:WatchChoices
    let api:PlexAPI
    let sections:[Section]
    var listed=false
    var body:some View {
        ZStack{
            Color.ink
            Artwork(api:api,key:watch.title.art,wide:true,online:watch.title.online).frame(width:1920,height:1080).opacity(0.30)
            LinearGradient(colors:[Color.ink.opacity(0.50),Color.ink],startPoint:.top,endPoint:.bottom)
            HStack(alignment:.center,spacing:86){
                VStack(alignment:.leading,spacing:26){
                    Brand()
                    Artwork(api:api,key:watch.title.poster,online:watch.title.online)
                        .frame(width:272,height:408).clipShape(RoundedRectangle(cornerRadius:18))
                    Text(watch.title.display).font(.system(size:55,weight:.bold)).lineLimit(2).minimumScaleFactor(0.70)
                    Text(watch.title.caption).font(.system(size:27,weight:.semibold)).foregroundStyle(Color.amber)
                    if !watch.title.summary.isEmpty {
                        Text(watch.title.summary).font(.system(size:27)).lineSpacing(4).lineLimit(4).foregroundStyle(.white.opacity(0.81))
                    }
                }.frame(width:720,alignment:.leading)
                VStack(alignment:.leading,spacing:19){
                    if let provider=watch.fallback?.service,provider.isCatchUp,watch.openManually != nil {
                        Text("Title link unavailable").font(.system(size:45,weight:.bold))
                        Text(provider.label+" couldn’t open this title directly. You can search in the app or go back to choose another source.")
                            .font(.system(size:29)).lineSpacing(6)
                        Text("Open "+provider.label+" to search")
                            .font(.system(size:28,weight:.semibold))
                            .padding(.horizontal,26).frame(height:63).foregroundStyle(Color.ink)
                            .background(.white,in:Capsule())
                        Text("Back to sources").font(.system(size:25)).foregroundStyle(.secondary)
                    }else if let provider=watch.fallback?.service,provider.isCatchUp {
                        Text("Couldn’t open "+provider.label).font(.system(size:45,weight:.bold))
                        Text(watch.storeUnavailable
                             ? "Open the App Store on your Apple TV and search for "+provider.label+"."
                             : "Install or update "+provider.label+" on this Apple TV, then try again.")
                            .font(.system(size:29)).lineSpacing(6)
                        Text("If asked to sign in, follow the instructions in the "+provider.label+" app.")
                            .font(.system(size:26)).foregroundStyle(.secondary).lineSpacing(4)
                        Text(watch.storeLink == nil ? "Back to sources":"View "+provider.label+" in the App Store")
                            .font(.system(size:28,weight:.semibold))
                            .padding(.horizontal,26).frame(height:63).foregroundStyle(Color.ink)
                            .background(.white,in:Capsule())
                        if watch.storeLink != nil {
                            Text("Back to sources").font(.system(size:25)).foregroundStyle(.secondary)
                        }
                    }else if let f=watch.fallback {
                        Text("Open with "+f.service.label).font(.system(size:45,weight:.bold))
                        Text("This Apple TV couldn’t open the link. Scan it with your phone or search for this title in the app.")
                            .font(.system(size:29)).lineSpacing(6)
                        if let qr=Self.code(f.web) {
                            Image(uiImage:qr).interpolation(.none).resizable().frame(width:358,height:358).padding(32).background(.white,in:RoundedRectangle(cornerRadius:15))
                        }
                        Text(f.web.host ?? "").font(.system(size:26)).foregroundStyle(Color.amber)
                        if watch.openManually != nil {
                            Text("Open "+f.service.label+" to search").font(.system(size:28,weight:.semibold))
                                .padding(.horizontal,26).frame(height:63).foregroundStyle(Color.ink)
                                .background(.white,in:Capsule())
                        }
                        Text("Back to sources").font(.system(size:25)).foregroundStyle(.secondary)
                    }else {
                        Text("Where to watch").font(.system(size:47,weight:.bold))
                        Text("AUSTRALIA    /    PLEX DISCOVER").font(.system(size:21,weight:.bold)).tracking(2).foregroundStyle(Color.amber)
                        if !watch.notice.isEmpty {Text(watch.notice).font(.system(size:26)).fixedSize(horizontal:false,vertical:true)}
                        let lo=max(0,min(watch.cursor-2,watch.count-5))
                        ForEach(lo..<min(lo+5,watch.count),id:\.self){n in
                            if n==watch.listIndex {
                                row(n,listed ? "bookmark.fill":"plus",listed ? "In My List":"My List",listed ? "Remove":"Save in Luma")
                            }else if n==watch.trailerIndex {
                                row(n,"film","Trailers","Preview options")
                            }else if let source=watch.sourceIndex(n),source<watch.copies.count {
                                let item=watch.copies[source]
                                let section=sections.first{$0.id==item.library}?.title ?? "Plex"
                                row(n,"play.rectangle.fill","Open in Luma",section+"   ·   Your library")
                            }else if let source=watch.sourceIndex(n){
                                let offer=watch.offers[source-watch.copies.count]
                                row(n,"arrow.up.forward.app",offer.service.label,offer.free ? "Free":"Subscription")
                            }
                        }
                        if watch.count>5 {Text("\(watch.cursor+1) of \(watch.count)").font(.system(size:24)).foregroundStyle(.secondary)}
                        Text(watch.catchUpHint ?? "Streaming opens in the provider’s app where supported. Availability depends on your plan.").font(.system(size:24)).foregroundStyle(.white.opacity(0.72)).lineSpacing(4)
                    }
                }.frame(width:750,alignment:.leading).padding(52).background(Color.white.opacity(0.065),in:RoundedRectangle(cornerRadius:32))
            }
        }
    }
    func row(_ n:Int,_ icon:String,_ label:String,_ hint:String)->some View {
        let hot=n==watch.cursor
        return HStack(spacing:18){
            Image(systemName:icon).font(.system(size:31)).frame(width:44)
            Text(label).font(.system(size:30,weight:.semibold))
            Spacer()
            Text(hint).font(.system(size:23)).opacity(0.83)
            Image(systemName:"chevron.right").font(.system(size:20,weight:.bold))
        }.lineLimit(1).minimumScaleFactor(0.70).padding(.horizontal,24).frame(height:87)
            .background(hot ? Color.white:.white.opacity(0.09),in:RoundedRectangle(cornerRadius:16))
            .foregroundStyle(hot ? Color.ink:.white)
    }
    static func code(_ url:URL)->UIImage? {
        guard let filter=CIFilter(name:"CIQRCodeGenerator") else{return nil}
        filter.setValue(Data(url.absoluteString.utf8),forKey:"inputMessage")
        filter.setValue("M",forKey:"inputCorrectionLevel")
        guard let image=filter.outputImage else{return nil}
        let qr=image.transformed(by:CGAffineTransform(scaleX:12,y:12))
        guard let bitmap=CIContext().createCGImage(qr,from:qr.extent) else{return nil}
        return UIImage(cgImage:bitmap)
    }
}
