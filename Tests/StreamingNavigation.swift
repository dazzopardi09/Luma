import Foundation

// Exercise the same Catalog and service load callbacks the tvOS view uses.
// Every listing is synthetic. No Discover request or provider launch is needed.
struct FixtureDiscover {
    private func title(_ n:Int)->Title {
        let id=String(format:"%024x",n)
        return Title.fromListing(["type":"movie","ratingKey":id,"guid":"plex://movie/"+id,"title":"Item \(n)"])!
    }
    func shelf(_ service:Service?)async throws->[Title] {
        switch service {
        case .netflix:return (1...11).map(title)
        case .stan:return (11...19).map(title)
        case nil:return [title(24)]
        default:return [title(22)]
        }
    }
    func find(_ term:String)async throws->[Title] {term=="missing" ? []:[title(21)]}
}

@MainActor enum StreamingNavigation {
    static func run(_ model:Catalog,restricted:Catalog) async throws {
        var checks=0
        func check(_ ok:Bool,_ description:String){
            precondition(ok,description);checks+=1
        }
        let items=(1...24).map{i -> Title in
            let id=String(format:"%024x",i)
            return Title.fromListing(["type":"movie","ratingKey":id,"guid":"plex://movie/"+id,"title":"Item \(i)"])!
        }
        let first=Array(items.prefix(11)),second=Array(items[10..<19])
        let provider:@Sendable (Service?) async throws->[Title]={service in
            switch service {
            case .netflix:return first
            case .stan:return second
            case nil:return [items[23]]
            default:throw PlexProblem.unavailable
            }
        }
        let key=model.scope+"services.au"
        model.prefs.set(["netflix","stan"],forKey:key)
        model.prefs.removeObject(forKey:model.scope+"streamTab")
        model.loadStreaming(fetch:provider)
        await model.streamTask?.value
        check(model.folderTabs.map(\.label)==["All","Netflix","Stan","Watchlist"],"selected services and Watchlist")
        check(model.isStreaming && model.toolbar && model.folderCursor==0 && model.side==nil,"opens on All")
        check(model.screen.columns==6 && model.screen.rails.map{$0.titles.count}==[6,6,6,1],"six portrait posters per streaming row")
        check(model.screen.catalog.prefix(4).map(\.id)==[first[0].id,second[0].id,first[1].id,second[1].id],"interleave and remove duplicates")
        check(model.streams.subtitle(items[10])?.contains("+ more")==true,"multiple providers")
        model.move(.left)
        check(model.side==model.here && model.canExit,"Left opens drawer")
        model.move(.right)
        check(model.side==nil && model.toolbar && model.folderCursor==0,"Right from drawer restores tab")
        model.move(.right)
        check(model.streams.active=="netflix" && model.screen.catalog.count==11,"instant Netflix")
        model.move(.down);model.move(.right);model.move(.right)
        check(!model.toolbar && model.screen.selected?.id==first[2].id,"enter and move through content")
        for _ in 0..<3 {model.move(.right)}
        check(model.screen.column==5 && model.screen.selected?.id==first[5].id,"reach sixth poster")
        model.move(.down);check(model.screen.row==1 && model.screen.column==4 && model.screen.selected?.id==first[10].id,"short final row")
        model.move(.up);check(model.screen.column==5,"restore sixth column after short row")
        for _ in 0..<3 {model.move(.left)}
        model.move(.up)
        check(model.toolbar && model.folderCursor==1,"Up restores active tab")
        model.move(.right);model.select()
        check(!model.toolbar && model.screen.selected?.id==second[0].id,"Select enters Stan")
        model.move(.right);model.move(.up);model.move(.left)
        check(model.streams.active=="netflix" && model.screen.selected?.id==first[2].id,"Netflix selection restored")
        model.move(.right)
        check(model.screen.selected?.id==second[1].id,"independent Stan selection")
        model.move(.right)
        check(model.streams.active=="watchlist" && model.screen.columns==6 && model.screen.catalog.map(\.id)==[items[23].id],"Watchlist isolated")
        model.move(.right);model.select()
        check(model.panel?.items.map(\.name)==["Search Plex and streaming","Choose services","Refresh services"],"action menu reachable")
        model.move(.down);model.select()
        check(model.panel?.title=="Choose services","picker opens")
        model.move(.down);model.select()
        check(model.panel?.cursor==1 && !model.preferred.contains(.netflix),"service toggle holds focus")
        model.select()
        check(model.preferred.contains(.netflix),"service can be restored")
        model.back()
        await model.streamTask?.value
        check(model.panel==nil && model.folderCursor==3 && model.streams.active=="watchlist","Back applies updated tabs")
        model.move(.down);model.back()
        check(model.side==model.here && model.canExit,"Back from grid reaches drawer")
        model.move(.right)
        check(!model.toolbar && model.screen.selected?.id==items[23].id,"drawer preserves exact card")
        model.move(.up);model.move(.left);model.remember()
        model.options();model.select()
        check(model.keyboard,"Search opens keyboard")
        model.search("Item")
        for _ in 0..<100 where model.pending != nil {try await Task.sleep(for:.milliseconds(5))}
        check(!model.toolbar && model.screen.columns==6 && model.screen.selected?.id==items[20].id,"combined search results grid")
        check(model.folderTabs.map(\.label)==["Results"],"search has a dedicated tab")
        model.move(.up);model.move(.right);model.move(.left)
        check(model.screen.query=="Item","moving from search options never opens All")
        model.back()
        check(model.streams.active=="stan" && model.screen.selected?.id==second[1].id && model.toolbar,"Back restores pre-search tab and position")
        model.prefs.set(Service.allCases.map(\.rawValue),forKey:key)
        model.loadStreaming(fetch:provider)
        await model.streamTask?.value
        check(model.folderTabs.count==Service.allCases.count+2 && model.streams.active=="stan","service change preserves stable slug")
        model.move(.right)
        check(model.screen.rails.isEmpty && model.screen.streamNotice.contains("unavailable"),"isolated service failure")
        model.move(.left)
        check(model.screen.catalog.count==second.count && model.screen.streamNotice.isEmpty,"working tab stays available")
        model.move(.right);model.select();await model.streamTask?.value
        check(model.screen.selected?.id==items[21].id && model.screen.streamNotice.isEmpty,"retry failed tab")
        for _ in 0..<(Service.allCases.count+4) {model.move(.right)}
        check(model.folderCursor==model.folderTabs.count && model.streams.active=="watchlist","overflow tabs reach action and clamp")
        model.select();model.move(.down);model.select()
        for s in [Service.nine,.ten,.paramount] {
            guard let at=model.panel?.items.firstIndex(where:{$0.name==s.label}) else {preconditionFailure("manual channel missing")}
            while model.panel!.cursor<at {model.move(.down)}
            model.select()
            check(model.panel?.cursor==at && !model.preferred.contains(s),"switch off persists on "+s.label)
            model.select()
            check(model.panel?.cursor==at && model.preferred.contains(s),"switch on persists on "+s.label)
        }
        model.back();await model.streamTask?.value
        check(model.folderTabs.suffix(4).map(\.label)==["9Now","10","Paramount+","Watchlist"],"expanded service tabs")
        for _ in 0..<4 {model.move(.left)}
        check(model.streams.active=="sbs-on-demand" && !model.screen.catalog.isEmpty,"reach SBS by remote")
        for id in ["9now","tenplay","paramount-plus"] {
            model.move(.right);check(model.streams.active==id && !model.screen.catalog.isEmpty,"service tab "+id)
        }
        model.prefs.set([String](),forKey:key)
        model.loadStreaming{_ in []};await model.streamTask?.value
        check(model.folderTabs.map(\.label)==["Watchlist"] && model.folderCursor==0 && model.screen.rails.isEmpty,"zero services and empty Watchlist")
        model.select()
        check(model.panel?.title=="Streaming","picker accessible from empty")
        model.back()
        model.prefs.set(["netflix","removed","stan"],forKey:key)
        check(model.preferred==[.netflix,.stan],"stale service cannot return through saved preferences")
        model.prefs.set("removed",forKey:model.scope+"streamTab")
        model.streams=StreamingTabs()
        model.loadStreaming { service in
            if service == .netflix {try await Task.sleep(for:.seconds(5))}
            return try await provider(service)
        }
        for _ in 0..<100 where model.screen.rails.isEmpty {try await Task.sleep(for:.milliseconds(5))}
        check(model.pending==nil && model.toolbar && model.streams.inFlight && model.screen.catalog.count==second.count,"fast provider usable before slow one")
        model.move(.down);model.move(.right)
        check(model.screen.selected?.id==second[1].id,"responsive while loading")
        let stale=model.streamTask
        model.loadStreaming { _ in [items[20]] }
        await model.streamTask?.value;await stale?.value
        check(model.screen.catalog.map(\.id)==[items[20].id],"stale generation cannot overwrite reload")
        // Deliver another provider and then Watchlist only after the user
        // has gone up to the tab bar. Down must land on the same card.
        for testProvider in [false,true] {
            let (gate,release)=AsyncStream<Void>.makeStream()
            model.streams=StreamingTabs()
            model.prefs.set(testProvider ? "stan":"all",forKey:model.scope+"streamTab")
            model.loadStreaming { service in
                if service != .stan {for await _ in gate {}}
                return try await provider(service)
            }
            for _ in 0..<100 where model.screen.rails.isEmpty {try await Task.sleep(for:.milliseconds(5))}
            model.move(.down);model.move(.right);model.move(.up)
            check(model.toolbar && model.screen.selected?.id==second[1].id,"chosen before delayed replies")
            release.finish()
            await model.streamTask?.value
            model.move(.down)
            check(!model.toolbar && model.screen.selected?.id==second[1].id && model.screen.column==1 && model.screen.row==0,"return after delayed replies on "+model.streams.active)
        }
        var board=StreamingTabs()
        board.begin([.netflix,.stan],restore:nil)
        board.accept(second,for:.stan,keepOrder:false)
        board.remember(second[2].id)
        board.accept(first,for:.netflix,keepOrder:true)
        check(board.page().column==2 && board.page().selected?.id==second[2].id,"late reply cannot reorder focused grid")
        restricted.services()
        check(restricted.panel==nil && restricted.detectedApps.isEmpty,"no restricted service panel")
        restricted.loadStreaming(fetch:provider)
        check(restricted.streamTask==nil && !restricted.isStreaming && !restricted.entries.contains{$0.id=="streaming"},"restricted access remains disabled")
        for (service,link,id) in [(Service.ten,"https://10.com.au/sample","409289742"),(.nine,"https://www.9now.com.au/sample","542088539")] {
            let offer=Offer(["country":"AU","offerType":"free","platform":service.rawValue,"platformUrl":link])!
            var choices=WatchChoices(title:first[0],copies:[],offers:[offer],notice:"")
            check(choices.catchUpHint?.contains(service.label)==true && choices.storeLink==nil,"TV search guidance for "+service.label)
            choices.move(.down)
            check(choices.catchUpHint==nil,"hide provider hint on Trailers")
            choices.move(.up)
            choices.fallback=offer
            choices.openManually=service.appURL
            check(choices.storeLink==nil && choices.selection.contains("to search"),"manual launch only by explicit choice")
            model.watch=choices
            model.back()
            check(model.watch?.selection==service.label && model.watch?.openManually==nil,"Back exits without launching Home")
            choices.openManually=nil
            check(choices.storeLink?.absoluteString=="itms-apps://itunes.apple.com/au/app/id"+id && !choices.selection.contains("Scan"),"TV store without a phone code for "+service.label)
            choices.storeUnavailable=true
            choices.move(.down)
            check(choices.storeLink==nil && choices.selection=="Back to sources" && choices.cursor==0,"no dead end when Store is unavailable")
            model.watch=choices
            model.back()
            check(model.watch?.fallback==nil && model.watch?.selection==service.label,"Back restores the same source")
            model.watch=nil
        }
        model.pauseWarmup()
        print("PASS",checks,"Streaming tab, navigation, service failure and recovery checks")
    }
}
