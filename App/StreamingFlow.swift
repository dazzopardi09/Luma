#if canImport(UIKit)
import UIKit
#else
import Foundation
#endif

extension Catalog {
    static func detectedServices()->Set<Service>{
        #if canImport(UIKit)
        return Service.detected { UIApplication.shared.canOpenURL($0) }
        #else
        return []
        #endif
    }
    func services(refresh:Bool=true){
        guard !restricted else{return}
        if refresh {refreshServices()}
        display("Choose services",[Choice("Show selected tabs","checkmark.circle.fill"){self.streaming()}]+Service.picker(detectedApps).map{s in
            Choice(s.menuLabel(detectedApps),preferred.contains(s) ? "checkmark.square.fill":"square"){
                var rows=self.preferred
                if rows.contains(s){rows.removeAll{$0==s}}else{rows.append(s)}
                self.prefs.set(rows.map(\.rawValue),forKey:self.scope+"services.au")
                self.services(refresh:false)
            }
        })
    }
    func streaming(){
        let cloud=Discover(api:api)
        loadStreaming { try await cloud.shelf($0) }
    }
    func loadStreaming(fetch:@escaping @Sendable (Service?)async throws->[Title]){
        guard !restricted else{return}
        syncIfNeeded()
        if isStreaming && screen.query.isEmpty {streams.remember(screen.selected?.id)}
        streamTask?.cancel()
        let choices=preferred
        let tab=streams.ready ? streams.active:prefs.string(forKey:scope+"streamTab")
        streams.begin(choices,restore:tab)
        let generation=streams.generation
        showStreamTab(streams.index)
        streamTask=Task { [weak self] in
            await withTaskGroup(of:(Service?,[Title]?).self){group in
                let sources:[Service?]=choices.map{Optional($0)}+[nil]
                for s in sources {group.addTask{(s,try? await fetch(s))}}
                for await (s,titles) in group {
                    guard let owner=self,!Task.isCancelled,owner.streams.generation==generation else{
                        group.cancelAll();return
                    }
                    let visible=owner.isStreaming && owner.screen.query.isEmpty
                    if visible && !owner.toolbar {owner.streams.remember(owner.screen.selected?.id)}
                    owner.streams.accept(titles,for:s,keepOrder:visible && !owner.toolbar)
                    if visible {
                        owner.screen=owner.streams.page()
                        if owner.screen.rails.isEmpty {owner.toolbar=true}
                    }
                }
            }
        }
    }
    func showStreamTab(_ index:Int){
        guard !restricted,streams.ready,streams.tabs.indices.contains(index) else{return}
        if isStreaming && screen.query.isEmpty && streams.index != index {
            streams.remember(screen.selected?.id)
        }
        streams.switchTo(index)
        screen=streams.page();folderCursor=streams.index;side=nil
        toolbar=true
        prefs.set(streams.active,forKey:scope+"streamTab")
    }
    func returnToStreaming(){
        if streams.ready {showStreamTab(streams.index)}else{streaming()}
    }
    func openStreaming(force:Bool,returnToTabs:Bool){
        guard !restricted else{return}
        if force || !streams.ready || streams.services != preferred {streaming();return}
        if isStreaming {
            toolbar=returnToTabs || screen.rails.isEmpty
            if !toolbar {folderCursor=selectedTab}
        }else{showStreamTab(streams.index)}
    }
    func searchEverywhere(_ term:String) {
        guard !restricted else{return}
        remember()
        let libs=sections,api=self.api,cloud=Discover(api:api)
        run("Searching libraries and Plex Discover"){
            async let listings=try? cloud.find(term)
            let parts=await withTaskGroup(of:(String,[Title]?).self){group in
                for lib in libs {group.addTask{(lib.id,try? await api.matches(term,in:lib))}}
                var output=[String:[Title]]()
                for await (key,value) in group {output[key]=value}
                return output
            }
            let online=await listings
            try Task.checkCancellation()
            let local=Discovery.rank(libs.flatMap{parts[$0.id] ?? []},term:term)
            var b=Browse(key:"streaming",heading:"Streaming")
            self.folderCursor=0
            b.query=term;b.grid(Discover.merge(local,online ?? []))
            b.streamNotice=[online==nil ? "Discover unavailable":"",parts.count<libs.count ? "Some libraries unavailable":""].filter{!$0.isEmpty}.joined(separator:" · ")
            self.screen=b;self.side=nil;self.toolbar=b.rails.isEmpty;self.remember()
        }
    }
    #if canImport(UIKit)
    func whereToWatch(_ title:Title) {
        guard !restricted else{return}
        let cloud=Discover(api:api),services=preferred
        run("Checking where to watch"){
            async let sources=try? cloud.availability(title,preferred:services)
            async let details=cloud.metadata(title)
            let local=title.online ? try? await cloud.copies(title):[title]
            let (rawOffers,item)=await (sources,details)
            let offers=rawOffers.map{self.ask?.filterOffers($0,enabled:services) ?? $0}
            try Task.checkCancellation()
            let notice=[local==nil ? "Library unavailable.":"",offers==nil ? "Plex Discover unavailable.":offers?.isEmpty==true ? "No supported Australian streaming links found.":""].filter{!$0.isEmpty}.joined(separator:" ")
            self.watch=WatchChoices(title:item,copies:local ?? [],offers:offers ?? [],notice:notice)
        }
    }
    func chooseSource(_ w:WatchChoices,open:@escaping @MainActor (Offer) async throws->Bool = {try await Catalog.launch($0)}) {
        if w.fallback != nil {
            if let store=w.storeLink {
                run("Opening App Store"){
                    let opened=await UIApplication.shared.open(store)
                    try Task.checkCancellation()
                    if opened {self.watch?.fallback=nil}
                    else {self.watch?.storeUnavailable=true}
                }
            }else if let app=w.openManually {
                run("Opening app"){
                    let opened=await UIApplication.shared.open(app)
                    try Task.checkCancellation()
                    self.watch?.openManually=nil
                    if opened {self.watch?.fallback=nil}
                }
            }else{watch?.fallback=nil}
            return
        }
        if w.cursor==w.listIndex {toggleList(w.title);return}
        guard let position=w.sourceIndex(w.cursor) else{showTrailers(w.title);return}
        if w.copies.indices.contains(position) {
            watch=nil
            if w.title.online {show(w.copies[position])}
            else {detail?.action=0}
            return
        }
        let i=position-w.copies.count
        guard w.offers.indices.contains(i) else{watch=nil;return}
        let source=w.offers[i]
        run("Opening "+source.service.label){
            let offer=await source.resolved(forSeries:w.title.type=="show")
            try Task.checkCancellation()
            let opened=try await open(offer)
            try Task.checkCancellation()
            if !opened {
                self.watch?.fallback=offer
                self.watch?.storeUnavailable=false
                if offer.service.isCatchUp || offer.service == .paramount,
                   let root=offer.service.appURL,UIApplication.shared.canOpenURL(root) {
                    self.watch?.openManually=root
                }
            }
        }
    }
    static func launch(_ offer:Offer) async throws->Bool {
        let app=UIApplication.shared
        if offer.service.isCatchUp {
            return try await offer.openCatchUp { link,universal in
                if universal {return await app.open(link,options:[.universalLinksOnly:true])}
                guard app.canOpenURL(link) else{return false}
                return await app.open(link)
            }
        }
        var opened=false
        if let link=offer.app,app.canOpenURL(link) {opened=await app.open(link)}
        try Task.checkCancellation()
        if !opened {opened=await app.open(offer.web,options:[.universalLinksOnly:true])}
        return opened
    }
    #endif
}
