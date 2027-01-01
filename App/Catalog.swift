import SwiftUI

@MainActor final class Catalog:ObservableObject {
    @Published var repair:RepairMenu?
    @Published var editingMatch=false
    @Published var savingRepair=false
    @Published var savingRecording=false
    @Published var artworkRevision=[String:Int]()
    @Published var naming=false
    @Published var claudeSetup:ClaudeSetup?
    @Published var switching=false
    @Published var managePeople=false
    @Published var spoilers=false
    @Published var groups=[ShelfGroup]()
    private var adding:Title?
    private var stalePicks=Set<String>()
    private var pickWork:Task<Void,Never>?
    private var pickResult=PickResult()
    private var historyWork:Task<Void,Never>?
    private var historyGeneration=0
    @Published private var synced=ViewingHistory()
    private var pickParents=[(page:SceneDetail,episode:SceneDetail?)]()
    private var layout:HomeLayout
    private var houseRows=[Rail]()
    private var onlineCards=[ListingCard]()
    private var refreshJob:Task<Void,Never>?
    private var refreshQueued=false
    private var warmJob:Task<Void,Never>?
    private var warmDetails=[String:(Title,Date)]()
    private var latest=[Title]()
    var restricted:Bool {api.server.viewer != nil}
    var collections:Bool {screen.key=="collections"}
    @Published var sections=[Section]()
    @Published var screen=Browse(key:"home",heading:"Home")
    @Published var side:Int?
    @Published private(set) var sidebarEditor:SidebarEditor?
    @Published private var sidebarLayout=SidebarLayout()
    @Published var toolbar=false
    @Published private(set) var letterOrigin:String?
    var usingLetters:Bool {letterOrigin != nil && !screen.alphabet.isEmpty && !toolbar && side==nil && libraryKind != nil}
    private func finishLetters(cancel:Bool){
        defer{letterOrigin=nil;remember()}
        if cancel,let id=letterOrigin {
            for (r,row) in screen.rails.enumerated(){
                if let c=row.titles.firstIndex(where:{$0.id==id}) {screen.jump(row:r,column:c);return}
            }
        }
    }
    private func moveLetters(_ dir:Direction){
        if dir == .left {finishLetters(cancel:false);return}
        if dir == .right {return}
        let letters=screen.alphabet
        guard let i=letters.firstIndex(where:{$0.label==screen.selectedLetter}) else{finishLetters(cancel:true);return}
        let n=max(0,min(letters.count-1,i+(dir == .down ? 1:-1)))
        screen.jump(row:letters[n].row,column:letters[n].column)
    }
    @Published var folderCursor=0
    @Published var panel:SheetMenu?
    @Published var detail:SceneDetail?
    @Published var pending:String?
    @Published var sentToPlayer=false
    @Published var error:String?
    @Published var keyboard=false
    @Published var ask:AskJourney?
    @Published var askFocused=false
    @Published private(set) var homePicker:HomePicker?
    #if LOCAL_COMPANION_TEST
    var testClaudePick:((String,Int)async throws->PlanSuggestion)?
    var testPlanPick:((String,Int)async throws->PlanSuggestion)?
    #endif
    @Published var watch:WatchChoices?
    @Published var synopsis:Synopsis?
    @Published private(set) var savingWatch=false
    @Published private(set) var feedback:String?
    private var clearFeedback:Task<Void,Never>?
    @Published var trailers:TrailerMenu?
    @Published var trailerPlayer:TrailerClip?
    @Published var settingUpRoom=false
    @Published var sports=SportsBoard()
    @Published var sportsRefresh=0
    @Published var sportsCode:SportsApp?
    @Published var sportPlayer:SportChannel?
    var isSports:Bool {!restricted && screen.key=="sports"}
    var isStreaming:Bool {screen.key=="streaming"}
    @Published private var listingMarkers=[String:WatchMarker]()
    @Published private var watchRevision=0
    var streams=StreamingTabs()
    var streamTask:Task<Void,Never>?
    var tabbed:Bool {isStreaming || libraryKind != nil}
    var libraryControlsFocused:Bool {
        toolbar && side==nil && libraryKind != nil && !folderTabs.isEmpty && folderCursor==folderTabs.count
    }
    var selectedTab:Int {
        if isStreaming {return screen.query.isEmpty ? streams.index:0}
        return folderTabs.firstIndex{$0.key==screen.key} ?? 0
    }
    private(set) var detectedApps=Set<Service>()
    func refreshServices(){
        guard !restricted else{return}
        detectedApps=Self.detectedServices()
    }
    var preferred:[Service] {Service.selected(prefs.stringArray(forKey:scope+"services.au"))}
    @Published var play:Screening? {
        didSet { if play != nil { navigationSound.stop() } }
    }
    let navigationSound = NavigationSound()
    private(set) var navigationSounds = true
    @Published private(set) var posterSummaries = true
    // Discover shelves generally omit the description. Keep fetched summaries
    // local to this profile's Catalog, separate from the provider's listing.
    @Published private var streamingSummaries=[String:String]()

    @Published var soft=false
    @Published var plain=true
    @Published var pins=[String]()
    @Published var originalSearch=""
    private var library=[String:[Title]]()
    private var batches=[String:SectionBatch]()
    private var saved=[String:Browse]()
    private var hidden=Set<String>()
    private var work:Task<Void,Never>?
    var trail=[SheetMenu]()
    var availableVersion:LumaRelease?
    var versionTask:Task<Void,Never>?
    var macUpdate:MacUpdate?
    var updateTask:Task<Void,Never>?
    var committingUpdate=false
    var restoreIdleTimer=false
    @Published var versionNotice:Int?
    var browsedSinceLaunch=false
    private var seasonFetch:Task<Void,Never>?
    private var seasonGeneration=0
    private var enterEpisodes=false
    @Published var loadingEpisodes=false
    private var serial=0
    private var searchFilter="all"
    @Published private(set) var personal=PersonalList(nil)
    private var listed=[Title]()
    private var previousEpisode:SceneDetail?
    var isList:Bool {screen.key=="mine"}
    private var disconnect:()->Void,files:()->Void
    let api:PlexAPI
    var scope:String{"plex."+api.server.scope+"."}
    var prefs:UserDefaults{.standard}
    init(_ s:PlexServer,_ signout:@escaping ()->Void,_ open:@escaping ()->Void) {
        api=PlexAPI(s);disconnect=signout;files=open
        layout=HomeLayout(nil)
        if let data=prefs.data(forKey:scope+"sidebar.v1"),let saved=try? JSONDecoder().decode(SidebarLayout.self,from:data) {
            sidebarLayout=saved
        }
        layout=HomeLayout(prefs.data(forKey:scope+"homeLayout"))
        spoilers=prefs.bool(forKey:scope+"spoilers")
        if let data=prefs.data(forKey:scope+"groups"),let g=try? JSONDecoder().decode([ShelfGroup].self,from:data){groups=g}
        if !restricted,let data=prefs.data(forKey:scope+"online"),let items=try? JSONDecoder().decode([ListingCard].self,from:data){onlineCards=items}
        navigationSounds = !prefs.bool(forKey:scope+"muteNavigation")
        posterSummaries = !prefs.bool(forKey:scope+"hidePosterSummaries")
        soft=prefs.bool(forKey:scope+"quiet")
        plain = !prefs.bool(forKey:scope+"large")
        pins=prefs.stringArray(forKey:scope+"pins") ?? []
        personal=PersonalList(prefs.data(forKey:scope+"list.v1"))
        if sharesList,let data=prefs.data(forKey:listKey),let journal=try? JSONDecoder().decode(ListJournal.self,from:data){listJournal=journal}
        hidden=Set(prefs.stringArray(forKey:scope+"hidden") ?? [])
        if !restricted && !prefs.bool(forKey:scope+"checkedFreeTV70") {
            refreshServices()
            let key=scope+"services.au"
            if let tabs=Service.initialTabs(prefs.stringArray(forKey:key),detected:detectedApps) {
                prefs.set(tabs,forKey:key)
            }
            prefs.set(true,forKey:scope+"checkedFreeTV70")
        }
    }
    var ordered:[Section]{
        pins.compactMap{p in sections.first{$0.id==p}}+sections.filter{!pins.contains($0.id)}
    }
    private var sidebarPages:[SidebarItem]{
        var base=[("home","Home","house"),("search","Search","magnifyingglass"),("mine","My List","bookmark"),("collections","Collections","square.3.layers.3d")]
        if !restricted {
            base.append(("streaming","Streaming","sparkles.tv"))
            base.append(("sports","Sports","basketball"))
        }
        for kind in ["movie","show"] where sections.contains(where:{$0.type==kind}) {
            base.append((FolderTab.group(kind),FolderTab.title(kind),kind=="movie" ? "film":"tv"))
        }
        return base
    }
    var entries:[SidebarItem] {
        sidebarLayout.arranged(sidebarPages)+[("settings","Settings","slider.horizontal.3")]
    }
    var canEditSidebar:Bool {canExit && !naming && !switching}
    func editSidebar(fromSettings:Bool=false) {
        guard fromSettings || canEditSidebar else{return}
        let pages=entries
        guard let n=fromSettings ? pages.indices.last:side,pages.indices.contains(n) else{return}
        side=n
        sidebarEditor=SidebarEditor(sidebarLayout,available:sidebarPages,focus:pages[n].id)
    }
    private func closeSidebarEditor() {
        guard sidebarEditor?.finish()==true,let editor=sidebarEditor else{return}
        let saved=editor.result
        if let data=try? JSONEncoder().encode(saved) {
            prefs.set(data,forKey:scope+"sidebar.v1")
        }
        sidebarLayout=saved
        sidebarEditor=nil
        let visible=entries
        if !visible.contains(where:{$0.id==currentSidebarID}) {
            openHome()
        } else {
            let target=editor.origin=="settings" ? "settings":editor.selected?.id ?? editor.origin
            side=visible.firstIndex{$0.id==target} ?? here
        }
    }
    private func openHome() {
        if let home=entries.firstIndex(where:{$0.id=="home"}) {openPage(home)}
    }
    var libraryKind:String? {
        for kind in ["movie","show"] where screen.key==FolderTab.group(kind) || screen.key==Picks.key(kind) {return kind}
        return sections.first{$0.id==screen.key}?.type
    }
    var folderTabs:[FolderTab] {
        if isStreaming {
            return screen.query.isEmpty ? streams.tabs:[FolderTab(key:StreamingTabs.results,label:"Results")]
        }
        return libraryKind.map{libraryTabs($0)} ?? []
    }
    private var currentSidebarID:String {libraryKind.map(FolderTab.group) ?? screen.key}
    var here:Int {entries.firstIndex{$0.id==currentSidebarID} ?? entries.firstIndex{$0.id=="home"} ?? 0}
    var isHome:Bool {screen.key=="home"}
    var isSearch:Bool {screen.key=="search"}
    var pageKey:String {scope+"last."+screen.key}
    // Every sidebar entry is at the root, even when the highlighted tab
    // differs from the page behind it. Child screens still own Back.
    var canExit:Bool {
        guard ask==nil,sidebarEditor==nil,side != nil,detail==nil,panel==nil,pending==nil,error==nil else{return false}
        guard play==nil,watch==nil,synopsis==nil,trailers==nil,trailerPlayer==nil,
              sportPlayer==nil,sportsCode==nil,repair==nil else{return false}
        return claudeSetup==nil && !keyboard && !naming && !switching && !editingMatch && !savingRepair && !savingWatch
    }
    private var requestingPick=false
    func run(_ message:String,requestingPick:Bool=false,_ body:@escaping ()async throws->Void) {
        cancel(startingNext:true);let token=serial;error=nil;pending=message
        self.requestingPick=requestingPick
        work=Task {
            do{try await body()}
            catch {if serial==token && !Task.isCancelled { self.error=(error as? LibraryActionError)?.errorDescription ?? (error as? RepairIssue)?.errorDescription ?? (error as? WatchUpdateError)?.errorDescription ?? (error as? PlexProblem)?.localizedDescription ?? PlexProblem.unavailable.localizedDescription }}
            if serial==token {
                self.requestingPick=false;pending=nil;work=nil
                if refreshQueued {refreshPosition()}else if posterReady {prefetch()}
            }
        }
    }
    func cancel(startingNext:Bool=false){
        serial+=1;work?.cancel();work=nil;pending=nil;requestingPick=false
        if refreshQueued && !startingNext {refreshPosition()}
    }
    func remember() {
        if isStreaming {
            if screen.query.isEmpty {streams.remember(screen.selected?.id)}
            return
        }
        saved[screen.key]=screen
        if let t=screen.selected,!isSearch{prefs.set(t.id,forKey:pageKey)}
    }
    func home(welcome:Bool=false) {
        run("Loading your libraries"){
            let list=try await self.api.sections()
            try Task.checkCancellation()
            self.sections=list
            var rows=[Rail]()
            async let featured=self.features()
            if let c=try? await self.api.continuing(){
                self.latest=c
                rows.append(Rail("Continue Watching",c.filter{!self.hidden.contains($0.id)}))
            }
            if let list=try? await self.api.personalTitles(self.personal) {
                try Task.checkCancellation()
                self.listed=self.resolved(list)
            }
            rows.append(Rail("My List",self.listed))
            rows+=await featured
            if let seed=self.latest.first(where:{$0.type=="movie"}),let related=try? await self.api.suggestions(seed),!related.isEmpty {
                rows.append(Rail("Because you watched "+seed.name,related))
            }
            let order=self.ordered,api=self.api
            let sorted=await withTaskGroup(of:(Int,[Title]).self){g in
                for (i,s) in order.enumerated(){g.addTask{ (i,(try? await api.recent(s.id)) ?? []) }}
                var output=[(Int,[Title])]()
                for await part in g {output.append(part)}
                return output.sorted{$0.0<$1.0}
            }
            try Task.checkCancellation()
            let recent=sorted.filter{!self.layout.hidden.contains("Recently Added   ·   "+order[$0.0].title)}
                .flatMap{$0.1}.sorted{(Int($0.serverAddedAt) ?? 0) > (Int($1.serverAddedAt) ?? 0)}
            rows.insert(Rail("Recently Added",Array(recent.prefix(48))),at:rows.first?.name=="Continue Watching" ? 1:0)
            for (i,list) in sorted {rows.append(Rail("Recently Added   ·   "+order[i].title,list))}
            if rows.allSatisfy({$0.titles.isEmpty}) && !list.isEmpty {throw PlexProblem.unavailable}
            var b=self.saved["home"] ?? Browse(key:"home",heading:"Home")
            try Task.checkCancellation()
            self.houseRows=rows
            b.set(LibraryShelves.sorted(rows,layout:self.layout),restore:b.selected?.id)
            self.screen=b;self.side=nil;self.toolbar=b.rails.isEmpty;self.remember()
            self.syncList()
            if welcome && !self.restricted {self.setup()}
        }
    }
    func openPage(_ n:Int,force:Bool=false){
        homePicker=nil
        letterOrigin=nil
        guard entries.indices.contains(n) else{return}
        let whereTo=entries[n]
        if whereTo.id=="settings" {side=nil;settings();return}
        let returnToTabs=toolbar && side != nil
        remember();side=nil;toolbar=false
        if let kind=["movie","show"].first(where:{FolderTab.group($0)==whereTo.id}) {
            if !force,libraryKind==kind {
                folderCursor=folderTabs.firstIndex{$0.key==screen.key} ?? 0
                toolbar=returnToTabs || screen.rails.isEmpty
            }else{enterLibrary(kind,force:force)}
            return
        }
        if whereTo.id=="streaming" {
            openStreaming(force:force,returnToTabs:returnToTabs);return
        }
        if !force,whereTo.id==screen.key,!screen.rails.isEmpty {return}
        if whereTo.id=="sports" && !restricted {
            sports.configure(SportsSettings.read(api.server), hasRecordings: sections.contains(where: \.isRecordingLibrary))
            sports.stars=Set(prefs.stringArray(forKey:scope+"sports.v1") ?? [])
            screen=Browse(key:"sports",heading:"Sports")
            return
        }
        if whereTo.id=="collections" {openCollections();return}
        if whereTo.id=="mine" {
            run("Opening My List"){
                let titles=self.resolved(try await self.api.personalTitles(self.personal))
                try Task.checkCancellation()
                self.listed=titles
                var b=self.saved["mine"] ?? Browse(key:"mine",heading:"My List")
                b.grid(titles,restore:b.selected?.id ?? self.prefs.string(forKey:self.scope+"last.mine"))
                self.screen=b;self.toolbar=b.rails.isEmpty;self.remember();self.syncList()
            }
            return
        }
        if whereTo.id=="search" {
            screen=saved["search"] ?? Browse(key:"search",heading:"Search")
            askFocused=false
            if screen.rails.isEmpty || force {toolbar=true;keyboard=restricted}
            return
        }
        if !force,let old=saved[whereTo.id],!old.rails.isEmpty {
            screen=old
            if whereTo.id=="home" {refreshPosition()}
            return
        }
        if whereTo.id=="home" {home();return}
        run("Opening "+whereTo.label){
            let list=try await self.api.catalog(whereTo.id)
            try Task.checkCancellation()
            self.library[whereTo.id]=list
            var b=self.saved[whereTo.id] ?? Browse(key:whereTo.id,heading:whereTo.label)
            b.sort=self.prefs.integer(forKey:self.scope+"sort."+b.key)
            b.filter=self.prefs.integer(forKey:self.scope+"filter."+b.key)
            b.grid(list,restore:b.selected?.id ?? self.prefs.string(forKey:self.scope+"last."+b.key))
            self.screen=b;self.toolbar=b.rails.isEmpty;self.remember()
        }
    }
    func search(_ q:String){
        let term=q.trimmingCharacters(in:.whitespacesAndNewlines)
        keyboard=false
        guard !term.isEmpty else{return}
        if isStreaming {searchEverywhere(term);return}
        askFocused=false;originalSearch=term
        let sources=sections.filter{searchFilter=="all" || searchFilter==$0.id}
        var page=Browse(key:"search",heading:"Search");page.query=term
        page.streamNotice=sources.isEmpty ? "":"Loading…"
        screen=page;toolbar=true;side=nil;remember()
        var found=[String:[Title]]()
        fetchSections("search",requested:sources,search:term){ owner,id,titles,batch in
            found[id]=titles
            let visible=owner.isSearch && owner.screen.query==term
            var b=visible ? owner.screen:page
            let empty=b.rails.isEmpty
            b.grid(Discovery.rank(sources.flatMap{found[$0.id] ?? []},term:term))
            b.streamNotice=batch.notice(sources)
            page=b;owner.saved["search"]=b
            if visible {
                owner.screen=b
                if empty && !b.rails.isEmpty && owner.side==nil && owner.panel==nil &&
                    !owner.askFocused && owner.ask==nil {owner.toolbar=false}
            }
        }
    }
    private var listJournal=ListJournal()
    private var listTask:Task<Void,Never>?
    private var listAgain=false
    private var listWarning=false
    private var listManual=false
    private var listOffline=false
    private var listKey:String {scope+"list.sync.v1"}
    private var sharesList:Bool {!restricted && ListConnection.certificate(for:api.server) != nil}
    private func storeJournal(){
        if let data=try? JSONEncoder().encode(listJournal){prefs.set(data,forKey:listKey)}
    }
    private func changedList(_ t:Title,add:Bool){
        guard sharesList else{return}
        listJournal.change(t,add:add)
        storeJournal()
        syncList()
    }
    func syncList(){
        guard sharesList,let cert=ListConnection.certificate(for:api.server) else{return}
        if listTask != nil {listAgain=true;return}
        listTask=Task{[weak self] in
            guard let self else{return}
            defer{self.listTask=nil}
            repeat{
                self.listAgain=false
                do{
                    let packet=self.listJournal.prepare(self.api.server.id,list:self.personal,cards:self.onlineCards)
                    self.storeJournal()
                    let reply=try await ListConnection.exchange(packet,via:self.api.server,certificate:cert)
                    try Task.checkCancellation()
                    // Resolve only when membership changed. Reapply any edits
                    // made while Plex was loading the new posters.
                    var draft=self.listJournal
                    let preview=try draft.accept(reply,server:self.api.server.id)
                    let needs=preview.map(\.ref) != self.personal.refs || self.listed.count != preview.count
                    let titles=needs ? try await self.api.favourites(preview.filter{$0.ref.isLocalItem}.map{$0.ref.key}):[]
                    try Task.checkCancellation()
                    let items=try self.listJournal.accept(reply,server:self.api.server.id)
                    if needs || items.map(\.ref) != self.personal.refs {
                        let data=try JSONEncoder().encode(items.map(\.ref))
                        self.personal=PersonalList(data)
                        self.onlineCards=items.compactMap(\.card)
                        self.prefs.set(data,forKey:self.scope+"list.v1")
                        self.prefs.set(try JSONEncoder().encode(self.onlineCards),forKey:self.scope+"online")
                        self.listed=self.resolved(titles+self.listed)
                        self.refreshListRows()
                    }
                    self.storeJournal()
                    self.listOffline=false
                    if (self.listWarning || self.listManual) && !self.listJournal.dirty {
                        self.listManual=false;self.listWarning=false
                        self.showFeedback("My List synced")
                    }
                    if self.listJournal.dirty {self.listAgain=true}
                }catch{
                    self.listOffline=true
                    if self.listManual {
                        self.listManual=false
                        self.showFeedback("Can’t sync yet. Your list is still on this Apple TV.")
                    }else if self.listJournal.dirty && !self.listWarning && !Task.isCancelled {
                        self.listWarning=true
                        self.showFeedback("Saved on this Apple TV. My List will sync when connected.")
                    }
                    break
                }
            }while self.listAgain && !Task.isCancelled
        }
    }
    func toggleList(_ item:Title) {
        guard ListReference(item).isLocalItem || (!restricted && ListReference(item).isOnlineItem) else{return}
        if item.online {
            onlineCards.removeAll{$0.key==item.discoverID && $0.kind==item.type}
            if !personal.contains(item){onlineCards.append(ListingCard(item))}
            prefs.set(try? JSONEncoder().encode(onlineCards),forKey:scope+"online")
        }
        personal.toggle(item)
        showFeedback(personal.contains(item) ? "Added to My List":"Removed from My List")
        prefs.set(personal.data,forKey:scope+"list.v1")
        changedList(item,add:personal.contains(item))
        listed=personal.resolve([item]+listed)
        let screenBeforeRemoval=screen.selected?.id
        let leaving=isList || (isHome && screen.rails.indices.contains(screen.row) && screen.rails[screen.row].name=="My List")
        refreshListRows()
        if leaving && !personal.contains(item) && item.id==screenBeforeRemoval {
            stopSeason();detail=nil;previousEpisode=nil
        }
        toolbar=screen.rails.isEmpty;remember()
    }
    private func refreshListRows(){
        if var list=saved["mine"] {list.grid(listed,restore:list.selected?.id);saved["mine"]=list}
        func refresh(_ b:inout Browse) {
            var rows=b.rails.filter{$0.name != "My List"}
            if !listed.isEmpty && !layout.hidden.contains("My List") {rows.insert(Rail("My List",listed),at:rows.prefix{["Continue Watching","Recently Added"].contains($0.name)}.count)}
            b.set(LibraryShelves.sorted(rows,layout:layout))
        }
        if let idx=houseRows.firstIndex(where:{$0.name=="My List"}) {houseRows[idx].titles=listed}
        else {houseRows.insert(Rail("My List",listed),at:min(1,houseRows.count))}
        if var home=saved["home"] {refresh(&home);saved["home"]=home}
        if isHome {refresh(&screen)}
        if isList {screen.grid(listed,restore:screen.selected?.id)}
        if isList || isHome {toolbar=screen.rails.isEmpty;remember()}
    }
    func browseEpisodes(_ episode:SceneDetail) {
        let item=episode.title
        guard item.type=="episode",item.seriesID.numericKey,item.parent.numericKey else{return}
        run("Opening "+item.series){
            let result=try await self.api.episodeBrowser(item)
            try Task.checkCancellation()
            self.previousEpisode=episode;self.detail=result
        }
    }
    func display(_ title:String,_ choices:[Choice]){panel=SheetMenu(title:title,items:choices)}
    func settings(){
        let build=Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String
        var menu=SheetMenu(title:build.map{"Settings   ·   Luma "+$0} ?? "Settings",items:[])
        menu.settingsBuild=build
        var profile=[Choice]()
        if !restricted {
            profile.append(Choice("Set up Luma","slider.horizontal.3"){self.setup()})
            profile.append(Choice("AI providers","sparkles"){self.aiSettings()})
            profile.append(Choice("Recommendations","heart"){self.pickSettings()})
        }
        profile.append(Choice(restricted ? "Switch profile":"Family profiles","person.2.fill"){
            self.managePeople = !self.restricted
            self.switching=true
        })
        if !restricted {
            let label = availableVersion.flatMap { $0.build > installedVersion ? "Luma " + String($0.build) : nil }
            profile.append(Choice("Software updates","arrow.down.circle",value:label ?? ""){
                self.versionNotice=nil
                self.checkVersion(manual:true)
            })
        }
        menu.addGroup(restricted ? "Profile":"Profile & AI","person.crop.circle",profile)
        menu.addGroup("Home & sidebar","house",[
            Choice("Edit sidebar","sidebar.left"){self.editSidebar(fromSettings:true)},
            Choice("Home shelves","rectangle.grid.1x2"){self.editHome()},
            Choice("Navigation sounds",navigationSounds ? "speaker.wave.2":"speaker.slash",value:navigationSounds ? "On":"Off"){
                self.navigationSounds.toggle()
                self.prefs.set(!self.navigationSounds,forKey:self.scope+"muteNavigation")
                if !self.navigationSounds {self.navigationSound.stop()}
                self.settings()
            }
        ])
        menu.addGroup("Appearance","paintbrush",[
            Choice("Poster summaries","text.alignleft",value:posterSummaries ? "On":"Off"){
                self.posterSummaries.toggle()
                self.prefs.set(!self.posterSummaries,forKey:self.scope+"hidePosterSummaries")
                self.settings()
            },
            Choice("Background","circle.lefthalf.filled",value:soft ? "Quiet":"Artwork"){
                self.soft.toggle()
                self.prefs.set(self.soft,forKey:self.scope+"quiet")
                self.settings()
            },
            Choice("Title size","textformat.size",value:plain ? "Compact":"Large"){
                self.plain.toggle()
                self.prefs.set(!self.plain,forKey:self.scope+"large")
                self.settings()
            },
            Choice("Hide episode spoilers","eye.slash",value:spoilers ? "On":"Off"){
                self.spoilers.toggle()
                self.prefs.set(self.spoilers,forKey:self.scope+"spoilers")
                self.settings()
            }
        ])
        var playback=[
            Choice("Playback controls","play.rectangle"){self.playbackSettings()},
            Choice("Languages & Subtitles","globe"){self.languages()}
        ]
        if !restricted && HandoffRoom.saved(for:api.server) != nil {
            playback.append(Choice("Second player","tv.and.hifispeaker.fill",value:transferMode){self.configurePlayer()})
        }
        menu.addGroup("Playback","play.circle",playback)
        var library=[
            Choice("Pin or reorder libraries","pin"){self.organize()},
            Choice("Restore hidden Continue Watching items","eye"){
                self.hidden=[];self.prefs.removeObject(forKey:self.scope+"hidden");self.home()
            }
        ]
        if sharesList {
            library.append(Choice(listOffline ? "Retry My List sync":"Sync My List now","arrow.triangle.2.circlepath"){
                self.listManual=true;self.syncList();self.showFeedback("Syncing My List…")
            })
        }
        library.append(Choice("Refresh all libraries","arrow.clockwise"){
            self.batches=[:];self.library=[:];self.saved=[:];self.streamTask?.cancel();self.streams=StreamingTabs();self.home()
        })
        if !restricted {
            library.append(Choice("Network files and video links","folder"){self.files()})
            library.append(Choice("Sign out of "+api.server.name,"person.crop.circle"){
                self.display("Forget Plex and local AI sign-ins?",[Choice("Cancel"){},Choice("Sign out","rectangle.portrait.and.arrow.right"){if self.unlinkHistory(){
                    do{try PlanManager.shared.reset(self.planVault)}catch{self.error=PlanError.storage.message;return}
                    #if os(tvOS)
                    self.forgetRoom()
                    #endif
                    self.disconnect()
                }}])})
        }
        menu.addGroup(restricted ? "Library":"Library & server","square.stack",library)
        panel=menu
    }
    func playbackSettings(){
        let o=PlaybackOptions(prefs,scope)
        func interval(_ forward:Bool){
            let options=forward ? PlaybackOptions.forwardChoices:PlaybackOptions.backChoices
            self.display(forward ? "Skip forward":"Skip back",options.map{ n in
                Choice("\(n) seconds",n==(forward ? o.forward:o.back) ? "checkmark":"circle"){
                    self.prefs.set(n,forKey:self.scope+(forward ? "forward":"back"))
                    self.playbackSettings()
                    self.panel?.cursor=forward ? 0:1
                }
            })
        }
        display("Playback controls",[
            Choice("Skip forward   ·   \(o.forward) seconds","goforward"){interval(true)},
            Choice("Skip back   ·   \(o.back) seconds","gobackward"){interval(false)},
            Choice("Across seasons   ·   "+(prefs.bool(forKey:scope+"stayInSeason") ? "Off":"On"),"rectangle.stack"){
                self.prefs.set(!self.prefs.bool(forKey:self.scope+"stayInSeason"),forKey:self.scope+"stayInSeason");self.playbackSettings()
            },
            Choice("Autoplay next episode   ·   "+(o.autoNext ? "On":"Off"),"play.square.stack"){
                self.prefs.set(!o.autoNext,forKey:self.scope+"autoNext");self.playbackSettings()
            }
        ])
    }
    func organize(){
        display("Pin to top or unpin",ordered.map{s in
            Choice(s.title,pins.contains(s.id) ? "pin.slash":"pin"){
                if self.pins.contains(s.id){self.pins.removeAll{$0==s.id}}else{self.pins.insert(s.id,at:0)}
                self.prefs.set(self.pins,forKey:self.scope+"pins");self.folderCursor=self.selectedTab;self.organize()
            }
        })
    }
    func options(){
        if isRecommended {pickSettings();return}
        if collections {collectionMenu(screen.selected);return}
        if isStreaming {
            display("Streaming",[
                Choice("Search Plex and streaming","magnifyingglass"){self.keyboard=true},
                Choice("Choose services","checklist"){self.services()},
                Choice(screen.query.isEmpty ? "Refresh services":"Back to Streaming","arrow.clockwise"){
                    if self.screen.query.isEmpty {self.streaming()}else{self.returnToStreaming()}
                }
            ]);return
        }
        if isSearch {
            var list=[Choice("Enter a title","magnifyingglass"){self.keyboard=true}]
            list.append(Choice("Include streaming via Plex Discover","sparkles.tv"){
                if self.originalSearch.isEmpty {
                    self.remember();self.returnToStreaming();self.keyboard=true
                }else{self.searchEverywhere(self.originalSearch)}
            })
            if restricted {list.removeLast()}
            else {list.insert(Choice("Ask Luma","sparkles"){self.openAsk()},at:1)}
            if !screen.streamNotice.isEmpty && !sectionsLoading && !screen.query.isEmpty {
                list.insert(Choice("Retry search","arrow.clockwise"){self.search(self.screen.query)},at:0)
            }
            for (id,title) in [("all","All libraries")]+ordered.map({($0.id,$0.title)}) {
                list.append(Choice(title,searchFilter==id ? "checkmark":"folder"){
                    self.searchFilter=id
                    if self.originalSearch.isEmpty {self.keyboard=true}else{self.search(self.originalSearch)}
                })
            }
            display("Search in",list);return
        }
        var list=[Choice("Refresh","arrow.clockwise"){self.openPage(self.here,force:true)}]
        if isList {display("My List",list);return}
        if isHome {list.append(Choice("Edit shelves","rectangle.grid.1x2"){self.editHome()});list.append(Choice("Customise","gearshape"){self.settings()})}
        else {
            if libraryKind==nil && !screen.rails.isEmpty {
                list.insert(Choice("Jump to letter","textformat.abc"){
                    let index=self.screen.jumps
                    self.display("Jump to letter",index.map{letter in
                        Choice(letter.label,"textformat"){
                            self.screen.jump(row:letter.row,column:letter.column)
                            self.toolbar=false;self.remember()
                        }
                    })
                    self.panel?.indexTitles=index.map{self.screen.rails[$0.row].titles[$0.column].display}
                },at:0)
            }
            for (n,name) in ["Title A to Z","Newest year","Title Z to A"].enumerated(){
                list.append(Choice(name,screen.sort==n ? "checkmark":"arrow.up.arrow.down"){self.screen.sort=n;self.reorder()})
            }
            for (n,name) in ["All titles","Unwatched","Watched","In progress"].enumerated(){
                list.append(Choice(name,screen.filter==n ? "checkmark":"line.3.horizontal.decrease"){self.screen.filter=n;self.reorder()})
            }
        }
        display(libraryKind == nil ? screen.heading:"Sort & filter",list)
    }
    func reorder(){
        prefs.set(screen.sort,forKey:scope+"sort."+screen.key);prefs.set(screen.filter,forKey:scope+"filter."+screen.key)
        // Only a deliberate sort or filter starts at the first result.
        // Refreshes and cancelling the menu still keep the current poster.
        var page=screen
        page.grid(library[page.key] ?? [])
        page.jump(row:0,column:0)
        letterOrigin=nil
        screen=page
        toolbar=page.rails.isEmpty
        if toolbar {prefs.removeObject(forKey:pageKey)}
        remember()
    }
    func show(_ item:Title,quick:Bool=false) {
        remember()
        if detail==nil {pickParents.removeAll()}
        if item.online {whereToWatch(item);return}
        run("Opening "+safe(item).display){
            let t:Title
            if let (w,when)=self.warmDetails[item.id],w.id==item.id,!w.guid.isEmpty,w.guid==item.guid,w.type==item.type,Date().timeIntervalSince(when)<4 {
                t=w
            }else{t=try await self.api.detail(item.id)}
            guard t.type==item.type,item.guid.isEmpty || t.guid==item.guid else{throw PlexProblem.missing}
            try Task.checkCancellation()
            // One Select lands on the episode strip. Don't push a hidden episode
            // page onto Back, and don't make the Play shortcut wait for siblings.
            if t.type=="episode" && !quick {
                let page=try? await self.api.episodeBrowser(t)
                try Task.checkCancellation()
                if let page {
                    self.previousEpisode=nil;self.detail=page
                    return
                }
                // The standalone page still plays if the series is unavailable.
            }
            var d=SceneDetail(title:t)
            if t.type=="show" {
                d.seasons=try await self.api.children(t.id)
                let current=try? await self.api.continuing()
                try Task.checkCancellation()
                if let current {self.updateContinue(current)}
                let resume=self.latest.first{$0.seriesID==t.id && $0.type=="episode"}
                d.season=EpisodeRules.initial(d.seasons,last:self.prefs.string(forKey:self.scope+"season."+t.id),resume:resume)
                if d.seasons.indices.contains(d.season){
                    let sid=d.seasons[d.season].id
                    d.episodes=try await self.api.children(sid)
                    d.episode=EpisodeRules.start(d.episodes,last:self.prefs.string(forKey:self.scope+"episode."+sid),resume:resume)
                    d.line=d.episodes.isEmpty ? 1:2
                }
            }else{
                guard try self.restoreOrChoose(&d,then:{self.openPickedDetail($0)}) else{return}
            }
            try Task.checkCancellation()
            self.openPickedDetail(d)
            if quick && t.playable {self.start(d)}else if quick && t.type=="show" {self.startEpisode(d)}
        }
    }
    // A saved copy can disappear between visits. Offer the surviving copies
    // from the episode strip just as we do on the standalone detail screen.
    private func restoreOrChoose(_ d:inout SceneDetail,commitReplacement:Bool=true,then use:@escaping (SceneDetail)->Void)throws->Bool {
        do {try restore(&d);return true}
        catch {
            let t=d.title
            guard !t.editions.isEmpty else{throw error}
            try Task.checkCancellation()
            display("Saved version missing. Choose a copy",t.editions.enumerated().map{n,e in
                Choice(e.quality.isEmpty ? "Original file \(n+1)":e.quality,"film"){
                    var selected=SceneDetail(title:t)
                    selected.edition=n
                    SeriesTracks(prefs:self.prefs,scope:self.scope).load(&selected)
                    if commitReplacement {self.prefs.set(e.part,forKey:self.scope+"part."+t.id)}
                    use(selected)
                }
            })
            return false
        }
    }
    func restore(_ d:inout SceneDetail)throws{
        let t=d.title
        guard !t.editions.isEmpty else{throw PlexProblem.missing}
        if let part=prefs.string(forKey:scope+"part."+t.id){
            if let n=t.editions.firstIndex(where:{$0.part==part}) {d.edition=n}
            else if t.offset>0 {throw PlexProblem.missing}
            else {d.edition=0}
        }
        SeriesTracks(prefs:prefs,scope:scope).load(&d)
    }
    func stopSeason(){
        seasonGeneration+=1;seasonFetch?.cancel();seasonFetch=nil
        loadingEpisodes=false;enterEpisodes=false
    }
    func season(_ d:SceneDetail) {
        guard d.seasons.indices.contains(d.season) else{return}
        stopSeason()
        var focus=d;focus.episodes=[];focus.episode=0;focus.episodeAction=0
        detail=focus;loadingEpisodes=true
        let id=d.seasons[d.season].id,token=seasonGeneration,api=self.api
        seasonFetch=Task{ [weak self] in
            // A detail replacement can invalidate the page without starting a
            // newer fetch. Never leave that page in a permanent loading state.
            defer {
                if let self,self.seasonGeneration==token {
                    self.loadingEpisodes=false;self.enterEpisodes=false;self.seasonFetch=nil
                }
            }
            do{
                try await Task.sleep(nanoseconds:100_000_000)
                let episodes=try await api.seasonSelection(id)
                try Task.checkCancellation()
                guard let self,self.seasonGeneration==token,var updated=self.detail,updated.title.id==d.title.id,
                      updated.season==d.season else{return}
                // Loading a season can insert Playback Options. Keep focus on
                // the same action if the viewer has already moved across.
                let oldActions=TitleAction.choices(updated,restricted:self.restricted)
                let action=oldActions.indices.contains(updated.action) ? oldActions[updated.action]:.play
                updated.episodes=episodes
                updated.episode=EpisodeRules.start(episodes,last:self.prefs.string(forKey:self.scope+"episode."+id),resume:self.latest.first{$0.parent==id})
                updated.action=TitleAction.choices(updated,restricted:self.restricted).firstIndex(of:action) ?? 0
                let before=self.libraryFocus
                if self.enterEpisodes && !episodes.isEmpty {updated.line=2}
                self.detail=updated
                if self.enterEpisodes {self.reportMove(from:before)}
                self.prefs.set(id,forKey:self.scope+"season."+d.title.id)
            }catch{
                guard let self,self.seasonGeneration==token,!Task.isCancelled,
                      self.detail?.title.id==d.title.id,self.detail?.season==d.season else{return}
                self.error="Couldn’t load this season. Select it to retry."
            }
        }
    }
    func startEpisode(_ d:SceneDetail,choose:Bool=false,restart:Bool=false){
        guard let e=d.focusedEpisode else{return}
        prefs.set(e.id,forKey:scope+"episode."+e.parent);prefs.set(e.parent,forKey:scope+"season."+d.title.id)
        run("Opening "+e.badge){
            let current=try await self.api.detail(e.id)
            try Task.checkCancellation()
            guard Discovery.sameEpisode(e,current) else{throw PlexProblem.missing}
            var info=SceneDetail(title:current)
            let use:(SceneDetail)->Void={info in
                if choose {self.playbackMenu(info)} else {self.start(info,offset:restart ? 0:nil)}
            }
            if try self.restoreOrChoose(&info,commitReplacement:!choose,then:use) {use(info)}
        }
    }
    func actions(_ d:SceneDetail)->[String] {
        let listed=personal.contains(d.title)
        return TitleAction.choices(d,restricted:restricted).map{$0.name(d,listed:listed)}
    }
    func current(_ d:SceneDetail,_ index:Int){
        let options=TitleAction.choices(d,restricted:restricted)
        guard options.indices.contains(index) else{return}
        perform(options[index],d)
    }
    private func secondaryChoices(_ d:SceneDetail)->[Choice] {
        let listed=personal.contains(d.title)
        return TitleAction.secondary(d,restricted:restricted).map{action in
            Choice(action.name(d,listed:listed),action.icon(d,listed:listed)){self.perform(action,d)}
        }
    }
    private func perform(_ action:TitleAction,_ d:SceneDetail) {
        switch action {
        case .play:
            if d.title.type=="show" {startEpisode(d)}else {start(d)}
        case .restart:
            if d.title.type=="show" {startEpisode(d,restart:true)}else{start(d,offset:0)}
        case .playback:
            if d.title.type=="show" {startEpisode(d,choose:true)}else{playbackMenu(d)}
        case .trailers:showTrailers(d.title)
        case .allEpisodes:browseEpisodes(d)
        case .sources:whereToWatch(d.title)
        case .list:toggleList(d.title)
        case .watched:watchOptions(d)
        case .more:
            if d.title.type=="show" {
                var list=[Choice("About this series","text.alignleft"){self.synopsis=Synopsis(self.safe(d.title))}]
                if let e=d.focusedEpisode {
                    list.append(Choice("About this episode","text.alignleft"){self.synopsis=Synopsis(self.safe(e))})
                }
                if let next=d.episodes.firstIndex(where:{!$0.watched}) {
                    list.insert(Choice("First unwatched in this season  ·  "+d.episodes[next].badge,"forward.end"){
                        self.detail?.episode=next;self.detail?.line=2;self.detail?.episodeAction=0
                    },at:0)
                }
                list.append(Choice("Add to collection","square.stack"){self.pickGroup(d.title)})
                list+=relatedChoice(d.title)
                list+=repairActions(d.title)
                if let e=d.focusedEpisode {
                    list+=continueActions(e)
                    list+=diskActions(e)
                }
                display("More",secondaryChoices(d)+list)
            }else{more(d)}
        }
    }
    func more(_ d:SceneDetail){
        var options=secondaryChoices(d)
        if d.title.type=="episode",detail?.title.type=="show" {
            options.append(Choice(personal.contains(d.title) ? "Remove episode from My List":"Add episode to My List","bookmark"){self.toggleList(d.title)})
        }
        if d.title.editions.count>1 {
            options.append(Choice("Choose version","square.stack"){
                self.display("Versions",d.title.editions.enumerated().map{n,e in
                    Choice(e.quality,d.edition==n ? "checkmark":"play"){
                        var v=d;v.edition=n;SeriesTracks(prefs:self.prefs,scope:self.scope).load(&v);self.prefs.set(e.part,forKey:self.scope+"part."+d.title.id)
                        if self.detail?.title.id==d.title.id {self.detail=v}
                        self.start(v)
                    }
                })
            })
        }
        if !d.title.chapters.isEmpty {options.append(Choice("Chapters","list.number"){
            self.display("Chapters",self.safe(d.title).chapters.map{c in Choice(c.title+"   "+DisplayTime.format(c.seconds)){self.start(d,offset:c.seconds)}})
        })}
        options+=continueActions(d.title)
        options.append(Choice("Add to collection","square.stack"){self.pickGroup(d.title)})
        options+=relatedChoice(d.title)
        options+=repairActions(d.title)
        options+=diskActions(d.title)
        display("More",options)
    }
    func tracks(_ d:SceneDetail,_ kind:Int) {
        guard let f=d.file else{return}
        let names=f.streams.filter{$0.type==kind && $0.usable}
        let store=SeriesTracks(prefs:prefs,scope:scope)
        func choose(_ t:Track?,series:Bool){
            var next=d
            if kind==2 {
                next.audio=t
                if next.automaticSubtitles {next.subtitle=store.policy.preview(f,audio:t)}
            }else{next.automaticSubtitles=false;next.subtitle=t}
            store.save(t,type:kind,item:d.title,file:f,series:series)
            if self.detail?.title.id==d.title.id {self.detail=next}
            else if series {self.showFeedback("Series preference updated")}
            else {self.start(next)}
        }
        var items=[nil as Track?].appending(names).map{t in
            let selected=kind==2 ? d.audio:d.subtitle
            return Choice(t?.menuLabel(in:f.streams) ?? (kind==2 ? "Automatic · prefer original":"Off"),t?.id==selected?.id && (kind != 3 || !d.automaticSubtitles) ? "checkmark":"circle"){
                choose(t,series:false)
            }
        }
        if kind==3 {
            items.insert(Choice("Automatic · use language settings",d.automaticSubtitles ? "checkmark":"circle"){
                store.useAutomatic(d.title,f)
                var next=d
                next.automaticSubtitles=true
                next.subtitle=store.policy.preview(f,audio:d.audio)
                self.detail=next
            },at:0)
        }
        if d.title.type=="episode",d.title.seriesID.numericKey {
            items.append(Choice("Remember for this series","rectangle.stack"){
                self.display("Series preference",[Choice(kind==2 ? "Automatic · prefer original":"Off","arrow.counterclockwise"){choose(nil,series:true)}]+names.filter{!$0.language.isEmpty}.map{t in Choice(t.menuLabel(in:f.streams),"globe"){choose(t,series:true)}})
            })
        }
        display(kind==2 ? "Audio":"Subtitles",items)
    }
    func start(_ d:SceneDetail,offset:Double?=nil) {
        if restricted {startHere(d,offset:offset);return}
        let choice=playerChoice
        let route=prefs.string(forKey:scope+"route."+d.title.id)
        if route=="local" {startHere(d,offset:offset);return}
        guard let room=HandoffRoom.saved(for:api.server), choice.mode != "Off",
              let target=choice.target, !target.isEmpty else {
            startHere(d,offset:offset);return
        }
        guard let plan=HandoffPlan(d,at:offset ?? d.title.offset) else {
            // For missing original-language metadata, offer the exact stream by name.
            // Accepting the label is an explicit per-film selection, never a global rule.
            if d.audio == nil, let file=d.file, let audio=HandoffPlan.suggestion(d,at:offset ?? d.title.offset) {
                var chosen=d
                chosen.audio=audio
                if let proposed=HandoffPlan(chosen,at:offset ?? d.title.offset) {
                    display("Confirm soundtrack",[
                        Choice("Play on this Apple TV","appletv"){self.startHere(d,offset:offset)},
                        Choice("Second player  ·  "+audio.label,"tv"){
                            self.prefs.set(audio.id,forKey:self.scope+"audio."+file.part)
                            if self.detail?.title.id==d.title.id {self.detail=chosen}
                            self.transfer(chosen,at:offset,plan:proposed,room:room,target:target)
                        }
                    ])
                    return
                }
            }
            startHere(d,offset:offset);return
        }
        let transfer = { self.transfer(d,at:offset,plan:plan,room:room,target:target) }
        if choice.mode=="Automatic" || route=="paired" {transfer();return}
        display(plan.format.rawValue,[
            Choice("Play on this Apple TV","appletv"){self.startHere(d,offset:offset)},
            Choice("Play on second player","tv",transfer)
        ])
    }
    func startHere(_ d:SceneDetail,offset:Double?) {
        guard let e=d.file else{error=PlexProblem.missing.localizedDescription;return}
        prefs.set(e.part,forKey:scope+"part."+d.title.id)
        let entry=Screening(api:api,detail:d,at:offset ?? d.title.offset)
        if let context=detail,context.title.type=="show" {entry.queue=context.episodes}
        entry.restore={ [weak self] item in
            guard let self else{throw PlexProblem.missing}
            var state=SceneDetail(title:item)
            try self.restore(&state)
            return state
        }
        entry.commit={ [weak self] state,seconds,ended in
            self?.apply(state,seconds:seconds,ended:ended)
        }
        entry.onSeason={ [weak self] e,episodes in
            guard let self else{return}
            if var d=self.detail,d.title.type=="show",e.seriesID==d.title.id,let index=d.seasons.firstIndex(where:{$0.id==e.parent}){
                d.season=index;d.episode=episodes.firstIndex(where:{$0.id==e.id}) ?? 0;d.episodes=episodes;d.line=2;d.episodeAction=0
                self.detail=d
            }
        }
        entry.onClose={ [weak self] _,_,message in
            guard let self else{return}
            self.play=nil
            self.warmDetails.removeAll()
            self.error=message
            // Quick Play skips season reads on entry. Resolve the last played
            // episode on exit, including when autoplay advanced to a new one.
            if message==nil,let item=self.detail?.title,item.type=="episode",
               item.seriesID.numericKey,item.parent.numericKey {
                self.run("Opening "+self.safe(item).display){
                    let page=try? await self.api.episodeBrowser(item)
                    try Task.checkCancellation()
                    if let page {
                        self.previousEpisode=nil;self.detail=page
                        self.publishProgress(page.title,ended:false)
                    }
                }
            }
            self.refreshPosition()
        }
        play=entry
    }
    func apply(_ state:SceneDetail,seconds:Double,ended:Bool) {
        let t=PlaybackBookmark.applying(seconds,to:state.title,finished:ended)
        if restricted {var ledger=api.history;ledger.save(t);prefs.set(ledger.data,forKey:api.viewerKey)}
        if previousEpisode?.title.id==t.id {previousEpisode=state;previousEpisode?.title=t;previousEpisode?.action=1}
        if var d=detail {
            if d.title.id==t.id || (d.title.type=="episode" && t.type=="episode" && t.seriesID.numericKey && d.title.seriesID==t.seriesID){
                d=state;d.title=t
            }else if d.title.type=="show" {
                d.updateEpisode(t)
                if ended && t.type=="episode" && t.seriesID==d.title.id {
                    publishProgress(d.title,ended:false)
                }
            }
            detail=d
        }
        if t.type=="episode" {
            prefs.set(t.id,forKey:scope+"episode."+t.parent)
            if t.seriesID.numericKey {prefs.set(t.parent,forKey:scope+"season."+t.seriesID)}
        }
        publishProgress(t,ended:ended)
        latest.removeAll{$0.id==t.id || (t.type=="episode" && t.seriesID.numericKey && $0.seriesID==t.seriesID)}
        if !ended && t.offset>0 {latest.insert(t,at:0)}
        updateContinue(latest)
        if screen.rails.isEmpty {toolbar=true}
        remember()
    }
    private func publishProgress(_ t:Title,ended:Bool) {
        if let index=listed.firstIndex(where:{$0.id==t.id}) {listed[index]=t}
        if ended {watchRevision &+= 1}
        for key in Array(library.keys) {
            if let index=library[key]?.firstIndex(where:{$0.id==t.id}) {library[key]?[index]=t}
        }
        for key in Array(saved.keys){saved[key]?.applyProgress(t,finished:ended)}
        screen.applyProgress(t,finished:ended)
        for i in houseRows.indices {
            for j in houseRows[i].titles.indices where houseRows[i].titles[j].id==t.id {houseRows[i].titles[j]=t}
        }
    }
    private var libraryFocus:LibraryFocus {
        if let editor=sidebarEditor {return .menu(editor.cursor)}
        if let repair {return repair.confirming ? .source(repair.apply ? 1:0):.menu(repair.cursor)}
        if let synopsis {return .menu(synopsis.index)}
        if let trailers {return .menu(trailers.cursor)}
        if let menu=panel {return menu.onGroups ? .setting(menu.groupIndex ?? 0):.menu(menu.cursor)}
        if let w=watch {return .source(w.cursor)}
        if let d=detail {
            switch d.line {
            case 0:return .action(d.action)
            case 1:return .season(d.season)
            case 3:return .setting(d.title.type=="show" ? d.episodeAction:d.setting)
            default:return .episode(d.episode)
            }
        }
        if let ask {return .menu(ask.cursor)}
        if isHome,toolbar,side==nil,let picker=homePicker {return .menu(picker.cursor)}
        if isSearch && toolbar && side==nil && askFocused {return .menu(1)}
        if let side {return .sidebar(side)}
        if isSports {
            switch sports.area {
            case .filters:return .menu(sports.tabIndex)
            case .links:return .source(sports.link)
            case .stations:return .tile(sports.tabIndex,sports.index)
            }
        }
        if usingLetters {return .menu(screen.alphabet.firstIndex{$0.label==screen.selectedLetter} ?? 0)}
        if toolbar && tabbed {return .menu(folderCursor)}
        return toolbar ? .toolbar:.tile(screen.row,screen.column)
    }
    private func reportMove(from before:LibraryFocus){
        guard play==nil,trailerPlayer==nil,!keyboard,error==nil,pending==nil else{return}
        navigationSound.moved(from:before,to:libraryFocus,enabled:navigationSounds)
    }
    func move(_ dir:Direction){
        browsedSinceLaunch=true
        if committingUpdate {return}
        guard claudeSetup==nil else{return}
        guard sportPlayer==nil,sportsCode==nil,!editingMatch else{return}
        guard pending==nil,error==nil,play==nil,trailerPlayer==nil,!keyboard else{return}
        let before=libraryFocus
        defer {reportMove(from:before)}
        if sidebarEditor != nil {sidebarEditor?.move(dir);return}
        if repair != nil {repair?.move(dir);return}
        if synopsis != nil {synopsis?.move(dir);return}
        if trailers != nil {trailers?.move(dir);return}
        if watch != nil {watch?.move(dir);return}
        if panel != nil {panel?.move(dir);return}
        if var d=detail {
            if loadingEpisodes {
                if dir == .down && d.line==1 {enterEpisodes=true;return}
                if dir == .up {enterEpisodes=false}
            }
            let prior=d.season;d.move(dir,count:actions(d).count)
            if d.line != 0 && d.title.type=="show" {d.action=0}
            if d.season != prior {season(d)}else{detail=d}
            return
        }
        if let flow=ask {
            if dir == .right,flow.step == .results,let item=flow.selected {askOptions(flow,item)}
            else {ask?.move(dir,services:preferred)}
            return
        }
        if let n=side {
            if dir == .right {openPage(n)}
            if dir == .up {side=max(0,n-1)}
            if dir == .down {side=min(entries.count-1,n+1)}
            return
        }
        if isSports {if sports.move(dir){side=here};return}
        if toolbar,tabbed {
            let tabs=folderTabs
            // Horizontal movement selects a library immediately. Its controls
            // live above the tabs, so reaching them never changes the library.
            if libraryControlsFocused {
                if dir == .down || dir == .left {folderCursor=selectedTab}
                return
            }
            if dir == .up,libraryKind != nil,!tabs.isEmpty {
                folderCursor=tabs.count
                return
            }
            switch dir {
            case .left where folderCursor==0:side=here
            case .left,.right:
                folderCursor=max(0,min(tabs.count,folderCursor+(dir == .left ? -1:1)))
                if tabs.indices.contains(folderCursor) {
                    if let kind=libraryKind {switchFolder(kind,folderCursor)}
                    else if isStreaming && screen.query.isEmpty {showStreamTab(folderCursor)}
                }
            case .down:toolbar=screen.rails.isEmpty
            case .up:break
            }
            return
        }
        if toolbar {
            if isHome,!restricted,let picker=homePicker {
                if dir == .down {leaveHomePicker()}
                else if picker.hasWords {return}
                else if dir == .left && picker.cursor==0 {leaveHomePicker();side=here}
                // Home options can change the active plan. Snapshot it again
                // before the viewer chooses a mood, never on submission.
                else if dir == .right && picker.cursor==0 {homePicker=HomePicker(provider:homeProvider)}
                else {homePicker?.move(dir)}
                return
            }
            if isSearch && !restricted {
                if dir == .right {askFocused=true;return}
                if dir == .left && askFocused {askFocused=false;return}
            }
            if dir == .left {toolbar=false;side=here}
            if dir == .down && !screen.rails.isEmpty {toolbar=false}
            return
        }
        if usingLetters {moveLetters(dir);return}
        if dir == .right,libraryKind != nil,screen.alphabet.count>1,
           screen.rails.indices.contains(screen.row),screen.column==screen.rails[screen.row].titles.count-1,
           let current=screen.selected,let target=screen.alphabet.first(where:{$0.label==Browse.initial(current)}) {
            letterOrigin=current.id
            screen.jump(row:target.row,column:target.column)
            return
        }
        switch screen.move(dir){
        case .sidebar:side=here
        case .toolbar:
            // Up hands focus to the tabs. Keep the last real selection even
            // if the next provider finishes before Down returns to the grid.
            if tabbed {remember()}
            if isHome,!restricted,dir == .up,!screen.rails.isEmpty {
                homePicker=HomePicker(provider:homeProvider)
            }
            toolbar=true;folderCursor=selectedTab
        case .none:break
        }
    }
    func select(quick:Bool=false){
        browsedSinceLaunch=true
        if committingUpdate {return}
        guard claudeSetup==nil else{return}
        guard sportPlayer==nil else{return}
        if sportsCode != nil {sportsCode=nil;return}
        if savingRecording || savingWatch || savingRepair || editingMatch {return}
        if synopsis != nil {synopsis=nil;return}
        if error != nil {error=nil;if ask==nil && screen.rails.isEmpty && !isSports {side=here};return}
        if pending != nil {
            if ask != nil {return}
            // A second click while opening a thumbnail must not cancel playback.
            // Back remains available to cancel a slow episode lookup.
            if !sentToPlayer && detail?.line != 2 {cancel()}
            return
        }
        guard trailerPlayer==nil else{return}
        if sidebarEditor != nil {sidebarEditor?.press(quick:quick);return}
        if repair != nil {if !quick {chooseRepair()};return}
        if let menu=trailers {chooseTrailer(menu);return}
        if let w=watch {chooseSource(w);return}
        if let menu=panel {
            if menu.onGroups {panel?.onGroups=false;return}
            if quick && menu.note != nil {return}
            panel=nil
            if menu.items.indices.contains(menu.cursor){menu.items[menu.cursor].act()}
            if panel?.replacesTrail==true {trail=[];return}
            // Keep the actual draft and focus behind a cancellable tuner request.
            // Its result pushes the next page only after the read completes.
            if pending != nil && ["Sports & IPTV","Plex Live TV"].contains(menu.title) {
                panel=menu
                return
            }
            // Saving a services draft commits it. Drop the editor pages, keeping
            // the setup root and its real caller (Settings or first launch).
            if menu.title=="Review setup",settingUpRoom || panel?.title=="Sports & IPTV" {
                if let root=trail.lastIndex(where:{$0.title=="Set up Luma"}) {
                    trail.removeSubrange((settingUpRoom ? root:root+1)...)
                }
                return
            }
            if settingUpRoom {return} // onDismiss rebuilds setup above the existing parent
            if panel?.replacesTrail==true {trail=[];return}
            if let child=panel {
                if child.title=="Software updates",let parent=trail.lastIndex(where:{$0.title==child.title}) {
                    trail.removeSubrange(parent...)
                    return
                }
                // Applying a role returns to the refreshed settings, never a stale copy.
                if (child.title=="AI providers" || child.title=="Playback controls"),
                   let parent=trail.lastIndex(where:{$0.title==child.title}) {
                    trail.removeSubrange(parent...)
                    return
                }
                if child.title=="Sports & IPTV",let parent=trail.lastIndex(where:{$0.title==child.title}) {
                    if child.cursor==0 {panel?.cursor=trail[parent].cursor}
                    trail.removeSubrange(parent...)
                }
                else if menu.title=="Sports & IPTV",child.title=="Set up Luma",
                        let root=trail.lastIndex(where:{$0.title==child.title}) {
                    trail.removeSubrange(root...)
                }
                else if child.title=="Languages & Subtitles",let parent=trail.lastIndex(where:{$0.title=="Languages & Subtitles"}) {
                    trail.removeSubrange(parent...)
                }else if menu.title=="Review setup" || (menu.title=="Saved version missing. Choose a copy" && child.title=="Playback Options") {trail=[]}
                else if child.title=="Playback Options",let parent=trail.lastIndex(where:{$0.title=="Playback Options"}) {
                    trail.removeSubrange(parent...)
                }else if child.title=="Home shelves",let parent=trail.lastIndex(where:{$0.title=="Home shelves"}) {
                    trail.removeSubrange(parent...)
                }else if child.title != menu.title {trail.append(menu)}
                else if child.items.indices.contains(menu.cursor){panel?.cursor=menu.cursor}
            }else{trail=[]}
            return
        }
        if let d=detail {
            if d.line==3 && !quick {
                if d.title.type=="show" {
                    guard let item=d.focusedEpisode else{return}
                    switch d.episodeAction {
                    case 0:confirmWatch(WatchUpdate(target:item,watched:!item.watched))
                    case 1:toggleList(item)
                    case 2:startEpisode(d,choose:true)
                    default:synopsis=Synopsis(safe(item))
                    }
                    return
                }
                if d.setting==2 {synopsis=Synopsis(safe(d.title),source:d.file?.quality ?? "")}
                else{tracks(d,d.setting==0 ? 2:3)}
                return
            }
            if d.line==1 {
                if loadingEpisodes {enterEpisodes=true}
                else if !d.episodes.isEmpty {detail?.line=2}
                else {season(d);enterEpisodes=true}
                return
            }
            if d.line==2 {startEpisode(d);return}
            current(d,quick ? 0:min(actions(d).count-1,d.action));return
        }
        if let ask {if !quick && !keyboard {chooseAsk(ask)};return}
        if usingLetters {finishLetters(cancel:false);return}
        if let n=side {openPage(n);return}
        if isSports {selectSport(quick:quick);return}
        if toolbar,tabbed,folderCursor<folderTabs.count {
            if !screen.rails.isEmpty {toolbar=false;return}
            if isRecommended {pickSettings();return}
            if let kind=libraryKind,!screen.streamNotice.isEmpty {
                if !sectionsLoading {enterLibrary(kind,force:false)}
                return
            }
            if isStreaming && screen.query.isEmpty {
                if streams.inFlight {return}
                if !screen.streamNotice.isEmpty {streaming();return}
            }
        }
        if isSearch && toolbar && !restricted {
            if askFocused {openAsk();return}
            if screen.query.isEmpty {keyboard=true;return}
        }
        if isHome,toolbar,!restricted,let picker=homePicker,picker.hasWords || picker.mood != nil {
            if !quick && !keyboard {confirmHomeRequest()}
            return
        }
        if toolbar || screen.rails.isEmpty {options();return}
        if let title=screen.selected {show(title,quick:quick)}
    }
    func back(){
        browsedSinceLaunch=true
        if committingUpdate {return}
        guard claudeSetup==nil else{return}
        if sportPlayer != nil {sportPlayer=nil;return}
        if sportsCode != nil {sportsCode=nil;return}
        if savingRecording || savingWatch || savingRepair || editingMatch {return}
        if synopsis != nil {synopsis=nil;return}
        if error != nil {error=nil;return}
        if pending != nil {
            if sentToPlayer {
                cancel()
                sentToPlayer=false
                error="Automatic return stopped. The title may still be playing. Use the second player’s remote to stop it."
            } else {cancel()}
            return
        }
        if sidebarEditor != nil {closeSidebarEditor();return}
        if let pick=repair {
            if pick.confirming {repair?.cancelConfirmation()}else{repair=nil}
            return
        }
        if trailerPlayer != nil {trailerPlayer=nil;return}
        if let menu=trailers {
            if menu.scan != nil {trailers?.scan=nil}else{trailers=nil}
            return
        }
        if let w=watch {
            if w.fallback != nil {watch?.fallback=nil;watch?.openManually=nil}else{watch=nil}
            return
        }
        if macUpdate != nil {
            stopUpdate()
            if trail.last?.title=="Software updates" {trail.removeLast()}
            versionMenu()
            return
        }
        if panel != nil {
            if panel?.title=="Link Trakt" {cancelHistory()}
            if panel?.title=="Choose services" && isStreaming {
                panel=nil;trail=[];streaming();return
            }
            if panel?.title=="AI providers",trail.last?.title=="Recommendations" {
                // The provider choices may have changed since this menu opened.
                trail.removeLast()
                pickSettings()
                if let row=panel?.items.firstIndex(where:{$0.name=="AI providers"}) {panel?.cursor=row}
                return
            }
            let leavingSetup=panel?.title=="Set up Luma"
            panel=trail.popLast()
            if leavingSetup,panel?.title.hasPrefix("Settings")==true {settings()}
            return
        }
        if let d=detail,d.line==3 {detail?.line=d.title.type=="show" ? 2:0;return}
        if detail != nil {
            stopSeason()
            if let original=previousEpisode {detail=original;previousEpisode=nil}
            else if let parent=pickParents.popLast() {detail=parent.page;previousEpisode=parent.episode}
            else {detail=nil}
            return
        }
        if var flow=ask {
            if isHome {ask=nil;leaveHomePicker();return}
            ask=flow.back() ? flow:nil
            return
        }
        // A queued press from the preceding screen must not move focus back
        // into the grid while tvOS takes over the next Back command.
        if side != nil {return}
        if isHome,toolbar,let picker=homePicker {
            if picker.hasWords {homePicker?.words=""}else{leaveHomePicker()}
            return
        }
        if usingLetters {finishLetters(cancel:true);return}
        if libraryControlsFocused {folderCursor=selectedTab;return}
        if isSports && sports.guideEnabled && sports.area != .filters {sports.area = .filters;return}
        if isStreaming && !screen.query.isEmpty {returnToStreaming();return}
        if libraryKind==nil && screen.isGrid && screen.row>0 && !toolbar && !isSearch && !isStreaming && !isList {
            toolbar=true;return
        }
        if toolbar && !screen.rails.isEmpty {toolbar=tabbed;side=here;return}
        side=here
    }
}
private extension Array where Element==Track? {
    func appending(_ items:[Track])->[Track?]{self+items.map{Optional($0)}}
}

extension Catalog {
    func watchOptions(_ d:SceneDetail){
        guard !loadingEpisodes else{error="Wait for the season to finish loading.";return}
        if d.title.type != "show" {
            confirmWatch(WatchUpdate(target:d.title,watched:!d.title.watched))
            return
        }
        var list=[Choice]()
        func option(_ item:Title,_ what:String,_ value:Bool){
            let label=what+"   ·   Mark "+(value ? "watched":"unwatched")
            let update=WatchUpdate(target:item,watched:value)
            list.append(Choice(label,value ? "checkmark.circle":"circle"){self.confirmWatch(update)})
        }
        func group(_ t:Title,_ name:String){
            guard t.info.total>0 else{return}
            if t.info.completed<t.info.total {option(t,name,true)}
            if t.info.completed>0 {option(t,name,false)}
        }
        if let episode=d.focusedEpisode {option(episode,episode.badge,!episode.watched)}
        if d.seasons.indices.contains(d.season) {
            let season=d.seasons[d.season]
            group(season,season.name)
        }
        group(d.title,"Entire series")
        if list.isEmpty {error="No episodes are available for this series.";return}
        display("Watch status",list)
    }
    private func confirmWatch(_ update:WatchUpdate) {
        let action=update.watched ? "Mark watched":"Mark unwatched"
        let message = restricted ? "This profile only":update.group ? "All "+String(update.target.info.total)+" episodes in Plex" : "This title in Plex"
        display(WatchUpdate(target:safe(update.target),watched:update.watched).label,[Choice("Cancel","xmark"){},Choice(action+"   ·   "+message,update.watched ? "checkmark.circle":"circle"){
            self.updateWatch(update)
        }])
        panel?.note=restricted ? "This changes only the selected profile on this Apple TV.":"This updates your Plex account on every device and may clear resume progress."
    }
    private func updateWatch(_ change:WatchUpdate){
        guard !savingWatch else{return}
        savingWatch=true
        run(restricted ? "Updating watch status":"Updating watch status in Plex"){
            defer {self.savingWatch=false}
            let result=try await self.api.setWatched(change)
            var verified=[result.id:result]
            var related=Set<String>()
            if result.type=="episode" {related.insert(result.parent);related.insert(result.seriesID)}
            if result.type=="season" {related.insert(result.parent)}
            async let next=try? self.api.continuing()
            for key in related where key.numericKey {
                if let t=try? await self.api.detail(key) {verified[t.id]=t}
            }
            if change.group,let d=self.detail,d.title.type=="show",d.seasons.indices.contains(d.season),
               let list=try? await self.api.children(d.seasons[d.season].id) {
                for e in list where e.type=="episode" {verified[e.id]=e}
            }
            let continuing=await next?.filter{!self.hidden.contains($0.id)}
            self.commitWatch(change,verified:verified,continuing:continuing)
            self.showFeedback((change.watched ? "Marked watched":"Marked unwatched")+(self.restricted ? "":" in Plex"))
        }
    }
    func commitWatch(_ change:WatchUpdate,verified:[String:Title],continuing:[Title]?){
        func adjust(_ item:Title)->Title {change.applying(item,verified:verified)}
        func refresh(_ d:SceneDetail)->SceneDetail {
            var copy=d
            copy.title=adjust(d.title)
            copy.seasons=d.seasons.map(adjust)
            copy.episodes=d.episodes.map(adjust)
            return copy
        }
        // Keep unaffected badges visible while the new exact matches load.
        watchRevision &+= 1
        detail=detail.map(refresh)
        previousEpisode=previousEpisode.map(refresh)
        warmJob?.cancel();warmDetails.removeAll()
        listed=listed.map(adjust)
        for key in Array(library.keys) {library[key]=library[key]?.map(adjust)}
        for key in Array(saved.keys){saved[key]?.applyWatch(change,verified:verified,continuing:continuing)}
        screen.applyWatch(change,verified:verified,continuing:continuing)
        for i in houseRows.indices{houseRows[i].titles=houseRows[i].titles.map(adjust)}
        if let continuing {updateContinue(continuing)}else if isRecommended {refreshPicks()}
        toolbar=screen.rails.isEmpty
        remember()
    }
    func showFeedback(_ label:String){
        clearFeedback?.cancel()
        feedback=label
        clearFeedback=Task{[weak self] in
            do {try await Task.sleep(nanoseconds:2_500_000_000)}catch{return}
            self?.feedback=nil
        }
    }
}

extension Catalog {
    func safe(_ item:Title)->Title{LibraryShelves.clean(item,spoilers)}
    func resolved(_ rows:[Title])->[Title]{personal.resolve(rows+onlineCards.compactMap(\.title))}
    func features() async->[Rail]{
        let list=Array(ordered.filter{$0.type=="movie"}.prefix(10)),api=self.api
        let results=await withTaskGroup(of:(Int,[Title],[Title]).self){g in
            for (i,section) in list.enumerated(){
                g.addTask{
                    let r=try? await api.highlights(section.id)
                    return (i,r?.fresh ?? [],r?.picks ?? [])
                }
            }
            var rows=[(Int,[Title],[Title])]()
            for await row in g{rows.append(row)}
            return rows.sorted{$0.0<$1.0}
        }
        let fresh=results.flatMap{$0.1}.sorted{$0.release>$1.release}
        let picks=results.flatMap{$0.2}.sorted{(Double($0.info.rating) ?? 0)>(Double($1.info.rating) ?? 0)}
        return [Rail("New releases",Array(fresh.prefix(24))),Rail("Top picks you haven’t seen",Array(picks.prefix(24)))]
    }
    func updateContinue(_ rows:[Title]){
        latest=rows
        if isRecommended {refreshPicks()}
        let visible=rows.filter{!hidden.contains($0.id)}
        func update(_ b:inout Browse){
            var rails=b.rails.filter{$0.name != "Continue Watching"}
            rails.insert(Rail("Continue Watching",visible),at:0)
            b.set(LibraryShelves.sorted(rails,layout:layout))
        }
        houseRows.removeAll{$0.name=="Continue Watching"}
        houseRows.insert(Rail("Continue Watching",visible),at:0)
        if var b=saved["home"] {update(&b);saved["home"]=b}
        if isHome {let empty=screen.rails.isEmpty;update(&screen);if empty || screen.rails.isEmpty {toolbar=screen.rails.isEmpty}}
    }
    // A movie finished in another player can disappear from Continue
    // Watching entirely. Invalidate both folders even when Home is open.
    func leftApp(){
        // A confirmed pick must not start sending after the viewer has left.
        // Keep unrelated work such as a browser sign-in or sign-out intact.
        if requestingPick {cancel(startingNext:true)}
        pauseWarmup();remember()
        guard !restricted else{return}
        stalePicks=["movie","show"]
        pickWork?.cancel();pickResult=PickResult()
    }
    func resumedApp(){
        syncList()
        guard !restricted else{refreshPosition();return}
        syncIfNeeded()
        if let kind=libraryKind,stalePicks.contains(kind) {
            if isRecommended {reloadPicks(kind)}
            else {
                let priorCursor=folderCursor,wasToolbar=toolbar
                enterLibrary(kind,force:true)
                folderCursor=priorCursor;toolbar=wasToolbar || screen.rails.isEmpty
            }
        }
        refreshPosition()
    }
    func pauseWarmup(){warmJob?.cancel();warmDetails.removeAll();refreshJob?.cancel()}
    func refreshPosition(){
        refreshJob?.cancel()
        guard play==nil,pending==nil,!savingWatch else{refreshQueued=true;return}
        refreshQueued=false
        refreshJob=Task{[weak self,api] in
            guard let c=try? await api.continuing(),!Task.isCancelled,let self else{return}
            guard self.pending==nil,self.play==nil,!self.savingWatch else{
                self.refreshQueued=true
                return
            }
            self.updateContinue(c)

            if let current=self.detail,current.title.type=="show",
               let focus=current.focusedEpisode,let updated=try? await api.detail(focus.id),
               !Task.isCancelled,updated.guid==focus.guid,self.detail?.focusedEpisode?.id==updated.id,
               self.play==nil,self.pending==nil,self.panel==nil {
                if var visible=self.detail {
                    visible.episodes[visible.episode]=updated
                    self.detail=visible
                }
            }
            if let current=self.detail, current.title.playable,
               let updated=try? await api.detail(current.title.id),current.title.guid==updated.guid,
               !Task.isCancelled,self.detail?.title.id==updated.id,self.play==nil,self.panel==nil,self.pending==nil {
                self.detail?.title.offset=updated.offset
                self.detail?.title.watched=updated.watched
            }
            self.prefetch()
        }
    }
    func prefetch(){
        warmJob?.cancel()
        guard let item=screen.selected,side==nil,!toolbar,detail==nil,play==nil,pending==nil,!keyboard,!switching else{return}
        let upcoming=LibraryShelves.nextPosters(screen).map(safe)
        let nearby=Array(screen.rails[screen.row].titles.dropFirst(screen.column).prefix(2))
        let candidates=nearby.filter{!$0.online && !$0.guid.isEmpty && ["movie","show","episode"].contains($0.type)}
        warmJob=Task{[weak self,api] in
            do{try await Task.sleep(nanoseconds:260_000_000)}catch{return}
            guard let owner=self,owner.screen.selected?.id==item.id,owner.posterReady else{return}
            owner.warmDetails=owner.warmDetails.filter{key,entry in candidates.contains{$0.id==key} && Date().timeIntervalSince(entry.1)<4}
            for title in candidates where owner.warmDetails[title.id]==nil {
                guard !Task.isCancelled,owner.posterReady else{return}
                if let data=try? await api.detail(title.id),!Task.isCancelled,title.guid==data.guid,data.type==title.type,owner.posterReady {
                    owner.warmDetails[title.id]=(data,Date())
                }
            }
            for next in upcoming {
                guard !Task.isCancelled else{return}
                await ImagePool.shared.warm(next,api:api)
            }
        }
    }
    private func changeHome(){
        prefs.set(try? JSONEncoder().encode(layout),forKey:scope+"homeLayout")
        var b=isHome ? screen:saved["home"] ?? Browse(key:"home",heading:"Home")
        b.set(LibraryShelves.sorted(houseRows,layout:layout))
        saved["home"]=b
        if isHome {screen=b;toolbar=b.rails.isEmpty}
        editHome()
    }
    func editHome(){
        let all=layout.sorted(houseRows.map(\.name))
        var choices=[Choice("Restore default layout","arrow.counterclockwise"){self.layout=HomeLayout();self.changeHome()}]
        for name in all{
            let hide=layout.hidden.contains(name)
            choices.append(Choice(name,hide ? "eye.slash":"eye"){
                self.display(name,[Choice(hide ? "Show shelf":"Hide shelf",hide ? "eye":"eye.slash"){
                    self.layout.toggle(name);self.changeHome()
                },Choice("Move to top","arrow.up.to.line"){
                    self.layout.first(name);self.changeHome()
                }])
            })
        }
        display("Home shelves",choices)
    }
    func openCollections(){
        let all=groups
        run("Loading collections"){
            let fetched=try await self.api.favourites(Array(Set(all.flatMap{$0.items.map(\.key)})))
            try Task.checkCancellation()
            var page=self.saved["collections"] ?? Browse(key:"collections",heading:"Collections")
            page.set(all.map{Rail($0.name,$0.arranged(fetched))})
            self.screen=page;self.side=nil;self.toolbar=page.rails.isEmpty;self.remember()
        }
    }
    private func storeGroups(){
        prefs.set(try? JSONEncoder().encode(groups),forKey:scope+"groups")
        if collections{openCollections()}
    }
    func createGroup(_ raw:String){
        let name=String(raw.trimmingCharacters(in:.whitespacesAndNewlines).prefix(50))
        guard !name.isEmpty,!groups.contains(where:{$0.name.localizedCaseInsensitiveCompare(name) == .orderedSame}) else{
            naming=false;error="Choose a unique collection name.";return
        }
        var group=ShelfGroup(name:name)
        if let item=adding{group.toggle(item)}
        groups.append(group);adding=nil;naming=false;storeGroups()
        showFeedback("Created "+name)
    }
    func pickGroup(_ item:Title?){
        adding=item
        var list=[Choice("New collection","plus"){self.naming=true}]
        if let item {
            for (i,g) in groups.enumerated(){
                let found=g.contains(item)
                list.append(Choice((found ? "Remove from ":"Add to ")+g.name,found ? "minus":"plus"){
                    self.groups[i].toggle(item);self.storeGroups();self.showFeedback(found ? "Removed from collection":"Added to collection")
                })
            }
        }
        display("Collections",list)
    }
    func collectionMenu(_ t:Title?){
        guard collections,!screen.rails.isEmpty,let t,
              let i=groups.firstIndex(where:{$0.name==screen.rails[screen.row].name}) else{pickGroup(nil);return}
        let g=groups[i]
        var choices=[Choice(g.chronological ? "Use my order":"Sort by release date","calendar"){
            self.groups[i].chronological.toggle();self.storeGroups()
        }]
        if !g.chronological,let n=g.items.firstIndex(where:{$0.matches(t)}){
            for step in [-1,1] where g.items.indices.contains(n+step){
                choices.append(Choice(step<0 ? "Move earlier":"Move later",step<0 ? "arrow.left":"arrow.right"){
                    self.groups[i].shift(t,step);self.storeGroups()
                })
            }
        }
        choices.append(Choice("Remove title from collection","minus"){self.groups[i].toggle(t);self.storeGroups()})
        choices.append(Choice("New collection","plus"){self.adding=nil;self.naming=true})
        choices.append(Choice("Delete collection","trash"){
            self.display("Delete "+g.name+"?",[Choice("Cancel"){},Choice("Delete list only","trash"){
                self.groups.remove(at:i);self.storeGroups()
            }])
        })
        display(g.name,choices)
    }
    var previewTarget:Title? {
        guard posterSummaries,posterReady,(isHome || tabbed),(!isStreaming || !restricted),
              sidebarEditor==nil,synopsis==nil,sportsCode==nil,sportPlayer==nil,
              let item=screen.selected,item.type=="show" || item.type=="movie" || (isHome && item.type=="episode") else{return nil}
        return safe(item)
    }
    private func previewText(_ raw:String)->String? {
        let text=raw.split(whereSeparator:\.isWhitespace).joined(separator:" ")
        return text.isEmpty ? nil:text
    }
    var posterSummary:String? {
        guard let item=previewTarget else{return nil}
        if let text=previewText(item.summary) {return text}
        return isStreaming && item.online ? streamingSummaries[item.guid]:nil
    }
    func resolvePosterSummary(_ item:Title,fetch:((Title) async ->Title)?=nil) async ->String? {
        guard !Task.isCancelled,let current=previewTarget,current.id==item.id,current.guid==item.guid else{return nil}
        if let text=posterSummary {return text}
        if isHome,!current.online,current.id.numericKey {
            let loaded:Title?
            if let warm=warmDetails[current.id]?.0 {loaded=warm}
            else if let fetch {loaded=await fetch(current)}
            else {loaded=try? await api.detail(current.id)}
            guard !Task.isCancelled,isHome,let details=loaded,details.id==current.id,
                  details.guid==current.guid,details.type==current.type,
                  previewTarget?.id==current.id,previewTarget?.guid==current.guid else{return nil}
            return previewText(safe(details).summary)
        }
        guard isStreaming,!restricted,current.online,current.discoverID != nil else{return nil}
        let tab=streams.active,query=screen.query
        let details:Title
        if let fetch {details=await fetch(current)}
        else {details=await Discover(api:api).metadata(current)}
        guard !Task.isCancelled,isStreaming,streams.active==tab,screen.query==query,
              previewTarget?.id==current.id,details.guid==current.guid,details.id==current.id,
              let text=previewText(details.summary) else{return nil}
        if streamingSummaries.count>=128,let key=streamingSummaries.keys.first {streamingSummaries[key]=nil}
        streamingSummaries[current.guid]=text
        return text
    }
    func streamingCaption(_ t:Title)->String {
        let genre=t.genres.first{!$0.isEmpty}
        let parts:[String]
        if screen.query.isEmpty {
            let category=genre ?? (t.type=="show" ? "Series":"Movie")
            parts=[streams.subtitle(t) ?? category,t.year]
        } else {
            parts=[t.online ? "Discover":"Library",t.year,genre ?? ""]
        }
        return parts.filter{!$0.isEmpty}.joined(separator:" · ")
    }
    var posterReady:Bool {ask==nil && !usingLetters && repair==nil && !editingMatch && side==nil && !toolbar && screen.selected != nil && detail==nil && play==nil && panel==nil && watch==nil && trailers==nil && trailerPlayer==nil && !keyboard && !naming && !switching && pending==nil && error==nil}
    private func hideContinue(_ t:Title){
        let current=isHome ? screen.rails.first{$0.name=="Continue Watching"}?.titles:nil
        hidden.insert(t.id);prefs.set(Array(hidden),forKey:scope+"hidden")
        updateContinue(latest.isEmpty ? current ?? []:latest)
        remember()
        showFeedback("Hidden on this Apple TV · Restore in Settings")
    }
    func quickMenu(){
        guard posterReady,let t=screen.selected else{return}
        var list=[Choice("Details","info.circle"){self.show(t)}]
        if t.playable {
            list.append(Choice(t.offset>0 ? "Resume":"Play","play.fill"){self.show(t,quick:true)})
            if t.offset>0 {list.append(Choice("Start Over","arrow.counterclockwise"){self.loadOptions(t,restart:true)})}
            list.append(Choice("Playback Options","slider.horizontal.3"){self.loadOptions(t)})
        }
        list+=continueActions(t)
        list.append(Choice(personal.contains(t) ? "Remove from My List":"Add to My List","bookmark"){self.toggleList(t)})
        if !restricted && (t.type=="show" || t.type=="movie") {list.append(Choice("Trailers","film"){self.showTrailers(t)})}
        if !t.online {
            if t.playable {
                list.append(Choice(t.watched ? "Mark unwatched":"Mark watched","checkmark.circle"){
                    self.confirmWatch(WatchUpdate(target:t,watched:!t.watched))
                })
            }else if t.type=="show" && t.info.total>0 {
                list.append(Choice("Series watch status","checkmark.circle"){self.watchOptions(SceneDetail(title:t))})
            }
            list.append(Choice("Add to collection","square.stack"){self.pickGroup(t)})
            list+=repairActions(t)
            if self.collections {list.append(Choice("Edit collection","slider.horizontal.3"){self.collectionMenu(t)})}
        }
        if !restricted,Picks.eligible(t),!t.online,sections.first(where:{$0.id==t.library}).map(pickPrefs.includes) != false {
            if isRecommended {
                list.insert(Choice("Not for me","hand.thumbsdown"){self.feedbackForPick(t,like:false)},at:1)
            }
            if !pickPrefs.preferred.contains(Picks.id(t)) {
                list.append(Choice("I like this","hand.thumbsup"){self.feedbackForPick(t,like:true)})
            }
        }
        if !restricted,t.online,!Picks.family(t.genres) {
            let state=pickPrefs.streaming[t.guid]
            if state?.finished != true {list.append(Choice("Watched on streaming","checkmark.circle"){self.streamFeedback(t,finished:true)})}
            if state==nil {list.append(Choice("Watching on streaming","play.circle"){self.streamFeedback(t,finished:false)})}
            else {list.append(Choice("Clear streaming status","xmark.circle"){var p=self.pickPrefs;p.streaming[t.guid]=nil;self.savePicks(p);self.objectWillChange.send()})}
        }
        list+=diskActions(t)
        display(safe(t).display,list)
    }
}

extension Catalog {
    func repairActions(_ t:Title)->[Choice] {
        guard !restricted,!t.online else{return []}
        return [RepairKind.poster,.match].compactMap{kind in
            guard LibraryRepair.supports(t,kind:kind) else{return nil}
            return Choice(kind.rawValue,kind == .poster ? "photo.on.rectangle":"magnifyingglass"){
                self.openRepair(t,kind)
            }
        }
    }
    func openRepair(_ item:Title,_ kind:RepairKind,_ term:String?=nil) {
        guard !restricted,!savingRepair,LibraryRepair.supports(item,kind:kind) else{return}
        run(kind == .poster ? "Loading posters from Plex":"Finding movie matches") {
            let menu=try await LibraryRepair(api:self.api).menu(item,kind,query:term)
            try Task.checkCancellation()
            if kind == .poster && item.poster != menu.item.poster {
                self.replaceArtwork(item,menu.item)
            }
            self.repair=menu
        }
    }
    func searchMatch(_ text:String) {
        editingMatch=false
        guard let old=repair,old.kind == .match,!text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{return}
        openRepair(old.item,.match,text)
    }
    func chooseRepair(){
        guard let pick=repair,!restricted,!savingRepair else{return}
        if pick.search {editingMatch=true;return}
        guard let option=pick.option else{repair=nil;return}
        if option.selected {repair=nil;return}
        guard pick.confirming else{repair?.confirming=true;repair?.apply=false;return}
        guard pick.apply else{repair?.cancelConfirmation();return}
        repair=nil;pauseWarmup();savingRepair=true
        run("Updating Plex"){
            defer {self.savingRepair=false}
            let client=LibraryRepair(api:self.api)
            if pick.kind == .poster {
                guard let bytes=try? await client.preview(option,for:pick.item),RepairPreview.decode(bytes) != nil else{
                    var page=pick;page.cancelConfirmation();self.repair=page
                    throw RepairIssue.invalid
                }
            }
            let updated=try await client.commit(pick)
            self.replaceArtwork(pick.item,updated)
            if pick.kind == .match {
                let choices=[Choice("Done","checkmark"){},Choice("Change Poster","photo.on.rectangle"){self.openRepair(updated,.poster)}]
                self.display("Matched to "+option.label,choices)
                self.panel?.note=(updated.name==option.name ? "":"Plex kept the title “"+updated.name+"”. ")+"Plex may keep a locked poster. Choose Change Poster to pick another one."
            }else {self.showFeedback("Poster updated in Plex")}
        }
    }
    func replaceArtwork(_ old:Title,_ updated:Title) {
        guard updated.id==old.id,updated.type==old.type else{return}
        func transform(_ t:Title)->Title {
            guard !t.online else{return t}
            if t.id==old.id && t.type==old.type && (t.guid==old.guid || (t.guid.isEmpty && LibraryRepair.sameItem(t,old,opening:true))) {return updated}
            if old.type=="show" && t.type=="episode" && t.seriesID==old.id {
                var e=t;e.poster=updated.poster;return e
            }
            return t
        }
        pauseWarmup()
        artworkRevision[old.id,default:0]+=1
        ImagePool.shared.cache.removeAllObjects()
        if old.guid != updated.guid {
            if personal.contains(old){changedList(updated,add:true)}
            personal.repairReference(old,updated)
            prefs.set(personal.data,forKey:scope+"list.v1")
            for i in groups.indices {
                groups[i].items=groups[i].items.map{$0.matches(old) ? ListReference(updated):$0}
            }
            if let data=try? JSONEncoder().encode(groups){prefs.set(data,forKey:scope+"groups")}
        }
        listed=listed.map(transform);latest=latest.map(transform)
        for key in Array(library.keys){library[key]=library[key]?.map(transform)}
        for key in Array(saved.keys){saved[key]?.repairTitle(transform)}
        for i in houseRows.indices{houseRows[i].titles=houseRows[i].titles.map(transform)}
        screen.repairTitle(transform)
        if var d=detail {
            d.title=transform(d.title);d.episodes=d.episodes.map(transform)
            d.action=min(d.action,max(0,actions(d).count-1));detail=d
        }
        if var d=previousEpisode {d.title=transform(d.title);previousEpisode=d}
        remember()
    }
}

// Requests are scoped to one Catalog (one viewer). Late replies update only
// their own cache. Changing the query or refreshing replaces that generation.
private final class SectionBatch {
    var remaining:Set<String>
    var failed=Set<String>()
    var task:Task<Void,Never>?
    init(_ ids:[String]){remaining=Set(ids)}
    deinit {task?.cancel()}
    func notice(_ sources:[Section])->String{
        let missing=sources.filter{failed.contains($0.id)}
        if missing.count==1 {return String(missing[0].title.prefix(32))+" unavailable"}
        if !missing.isEmpty {return "\(missing.count) libraries unavailable"}
        return sources.contains{remaining.contains($0.id)} ? "Loading…":""
    }
}

extension Catalog {
    var sectionsLoading:Bool {
        let key=libraryKind.map(FolderTab.group) ?? screen.key
        return !(batches[key]?.remaining.isEmpty ?? true)
    }
    private func fetchSections(_ key:String,requested:[Section],search:String?=nil,
                               update:@escaping @MainActor (Catalog,String,[Title]?,SectionBatch)->Void) {
        let batch=SectionBatch(requested.map(\.id)),api=self.api
        batches[key]?.task?.cancel()
        batches[key]=batch
        batch.task=Task{[weak self,weak batch] in
            await withTaskGroup(of:(String,[Title]?).self){group in
                for section in requested {
                    group.addTask {
                        if let search {return (section.id,try? await api.matches(search,in:section))}
                        return (section.id,try? await api.catalog(section.id).filter{$0.type==section.type})
                    }
                }
                for await (id,rows) in group {
                    guard let owner=self,let batch,owner.batches[key]===batch,!Task.isCancelled else{
                        group.cancelAll();return
                    }
                    batch.remaining.remove(id)
                    if rows==nil {batch.failed.insert(id)}
                    update(owner,id,rows,batch)
                }
            }
        }
    }
    private func enterLibrary(_ kind:String,force:Bool){
        let sources=ordered.filter{$0.type==kind}
        let tabs=libraryTabs(kind),group=FolderTab.group(kind)
        guard !tabs.isEmpty else{return}
        let stored=prefs.string(forKey:scope+"folder."+kind)
        let cursor=tabs.firstIndex{$0.key==stored} ?? 0
        let underway = !(batches[group]?.remaining.isEmpty ?? true)
        let mustReload=stalePicks.remove(kind) != nil || force
        let requested=sources.filter{mustReload || library[$0.id]==nil || batches[group]?.failed.contains($0.id)==true}
        if !requested.isEmpty && (mustReload || !underway) {
            fetchSections(group,requested:requested){ owner,id,titles,batch in
                if let titles {owner.library[id]=titles.map{item in var t=item;t.library=id;return t}}
                var seen=Set<String>()
                owner.library[group]=Section.regularLibraries(sources).flatMap{owner.library[$0.id] ?? []}
                    .filter{seen.insert($0.id).inserted}
                    .sorted{$0.display.localizedStandardCompare($1.display) == .orderedAscending}
                guard owner.libraryKind==kind else{return}
                let key=owner.screen.key
                if key==Picks.key(kind) {
                    if batch.remaining.isEmpty {owner.refreshPicks()}
                    return
                }
                if key==group || key==id {
                    var page=owner.screen
                    let restore=owner.toolbar ? (owner.saved[key]?.selected?.id ?? owner.prefs.string(forKey:owner.scope+"last."+key)):page.selected?.id
                    page.grid(owner.library[key] ?? [],restore:restore)
                    if owner.toolbar && restore==nil {page.jump(row:0,column:0)}
                    page.streamNotice=batch.notice(sources.filter{key==group || $0.id==key})
                    owner.screen=page
                    if page.rails.isEmpty {owner.toolbar=true}
                }
            }
        }
        switchFolder(kind,cursor)
    }
    private func switchFolder(_ kind:String,_ cursor:Int) {
        let tabs=libraryTabs(kind),group=FolderTab.group(kind)
        guard tabs.indices.contains(cursor) else{return}
        remember()
        let key=tabs[cursor].key
        var next=saved[key] ?? Browse(key:key,heading:FolderTab.title(kind))
        letterOrigin=nil
        next.columns=6
        next.alphabetic=key != Picks.key(kind)
        next.sort=prefs.integer(forKey:scope+"sort."+key)
        next.filter=prefs.integer(forKey:scope+"filter."+key)
        next.grid(library[key] ?? [],restore:next.selected?.id ?? prefs.string(forKey:scope+"last."+key))
        next.streamNotice=batches[group]?.notice(ordered.filter{$0.type==kind && (key==group || $0.id==key)}) ?? ""
        screen=next;folderCursor=cursor;toolbar=true
        prefs.set(key,forKey:scope+"folder."+kind)
        if isRecommended {
            if stalePicks.contains(kind) {reloadPicks(kind);return}
            refreshPicks();syncIfNeeded()
        }
    }
}

extension Catalog {
    private func loadOptions(_ t:Title,restart:Bool=false){
        run("Opening "+safe(t).display){
            let title=try await self.api.detail(t.id)
            try Task.checkCancellation()
            guard title.type==t.type,t.guid.isEmpty || t.guid==title.guid else{throw PlexProblem.missing}
            var d=SceneDetail(title:title)
            let use:(SceneDetail)->Void={item in
                if restart {self.start(item,offset:0)}else{self.playbackMenu(item)}
            }
            if try self.restoreOrChoose(&d,commitReplacement:restart,then:use){use(d)}
        }
    }
    // Each nested choice captures its draft. Back discards it without
    // touching Plex, the per-file preferences or the active player.
    private func playbackMenu(_ d:SceneDetail,route:String?=nil,cursor:Int=0) {
        guard let f=d.file else{error=PlexProblem.missing.localizedDescription;return}
        let store=SeriesTracks(prefs:prefs,scope:scope)
        let routeKey=scope+"route."+d.title.id
        let selection=route ?? prefs.string(forKey:routeKey) ?? "default"
        let paired = !restricted && playerChoice.target != nil
        func selectTrack(_ kind:Int){
            let audio=kind==2
            let selected=audio ? d.audio:d.subtitle
            let tracks=[nil as Track?].appending(f.streams.filter{$0.usable && $0.type==kind})
            var choices=tracks.map{t in
                Choice(t?.menuLabel(in:f.streams) ?? (audio ? "Automatic · prefer original":"Off"),selected?.id==t?.id && (audio || !d.automaticSubtitles) ? "checkmark":"circle"){
                    var next=d
                    if audio {
                        next.audio=t;next.pickedAudio=true
                        if next.automaticSubtitles {next.subtitle=store.policy.preview(f,audio:t)}
                    }else{next.automaticSubtitles=false;next.subtitle=t}
                    self.playbackMenu(next,route:selection,cursor:audio ? 0:1)
                }
            }
            var index=tracks.firstIndex{$0?.id==selected?.id} ?? 0
            if !audio {
                choices.insert(Choice("Automatic · use language settings",d.automaticSubtitles ? "checkmark":"circle"){
                    var next=d
                    next.automaticSubtitles=true
                    next.subtitle=store.policy.preview(f,audio:next.audio)
                    self.playbackMenu(next,route:selection,cursor:1)
                },at:0)
                index=d.automaticSubtitles ? 0:index+1
            }
            self.display(audio ? "Audio":"Subtitles",choices)
            self.panel?.cursor=index
            if tracks.count==1 {self.panel?.note=audio ? "No other supported soundtrack was found.":"No supported subtitles were found."}
        }
        var options=[
            Choice("Audio   ·   "+(d.audio?.menuLabel(in:f.streams) ?? "Automatic, prefer original"),"speaker.wave.2"){selectTrack(2)},
            Choice("Subtitles   ·   "+(d.automaticSubtitles ? "Auto · ":"")+(d.subtitle?.menuLabel(in:f.streams) ?? "Off"),"captions.bubble"){selectTrack(3)},
            Choice("Quality   ·   "+(f.quality.isEmpty ? "Original":f.quality),"film"){
                self.display("Original files in Plex",d.title.editions.enumerated().map{index,edition in
                    Choice(edition.quality.isEmpty ? "Original file \(index+1)":edition.quality,index==d.edition ? "checkmark":"circle"){
                        var next=d
                        if next.edition != index {
                            next.edition=index
                            store.load(&next)
                        }
                        self.playbackMenu(next,route:selection,cursor:2)
                    }
                })
                self.panel?.cursor=d.edition
                if d.title.editions.count==1 {self.panel?.note="Plex has one version. Luma plays it at original quality."}
            }
        ]
        if paired {
            let available=HandoffPlan(d,at:d.title.offset) != nil
            var destinations=[("default","Use setting · "+transferMode),("local","Apple TV")]
            if available {destinations.append(("paired","NVIDIA Shield"))}
            let label=destinations.first{$0.0==selection}?.1 ?? "Apple TV"
            options.append(Choice("Play on   ·   "+label,"tv"){
                self.display("Play on",destinations.map{key,name in
                    Choice(name,key==selection ? "checkmark":"circle"){self.playbackMenu(d,route:key,cursor:3)}
                })
                if !available {self.panel?.note="Choose a compatible soundtrack for second-player playback."}
            })
        }
        options.append(Choice("Apply","checkmark.circle.fill"){
            self.prefs.set(f.part,forKey:self.scope+"part."+d.title.id)
            if d.pickedAudio || store.choice(2,item:d.title,file:f)?.id != d.audio?.id {store.save(d.audio,type:2,item:d.title,file:f,series:false)}
            if d.automaticSubtitles {
                if !store.automatic(d.title,f) {store.useAutomatic(d.title,f)}
            }else if store.automatic(d.title,f) || store.choice(3,item:d.title,file:f)?.id != d.subtitle?.id {
                store.save(d.subtitle,type:3,item:d.title,file:f,series:false)
            }
            if paired {
                let value=selection=="paired" && HandoffPlan(d,at:d.title.offset)==nil ? "local":selection
                self.prefs.set(value,forKey:routeKey)
            }
            if self.detail?.title.id==d.title.id {self.detail=d}
            self.showFeedback("Playback options saved")
        })
        options.append(Choice("Cancel","xmark"){})
        display("Playback Options",options)
        panel?.note=[safe(d.title).display,d.title.type=="episode" ? d.title.badge:""].filter{!$0.isEmpty}.joined(separator:"  ·  ")
        panel?.cursor=cursor
    }
}


extension Catalog {
    func setupSports(_ draft:SportsSettings) {
        guard !restricted else{return}
        var choices=SportsApp.allCases.map {app in
            Choice(app.title,draft.providers.contains(app) ? "checkmark.square.fill":"square"){
                var updated=draft
                if !updated.providers.insert(app).inserted {updated.providers.remove(app)}
                self.setupSports(updated)
            }
        }
        choices.append(Choice(draft.tuner==nil ? "Connect Plex IPTV":"Check or change Plex IPTV","antenna.radiowaves.left.and.right"){
            self.findTuners(draft)
        })
        if draft.tuner != nil {
            choices.append(Choice("Disconnect Plex IPTV","minus.circle"){
                var updated=draft;updated.tuner=nil;self.setupSports(updated)
            })
        }
        choices.append(Choice("Save sports","checkmark.circle.fill"){
            draft.save(self.api.server)
            self.sports.configure(draft, hasRecordings: self.sections.contains(where: \.isRecordingLibrary))
            self.sports.stars=Set(self.prefs.stringArray(forKey:self.scope+"sports.v1") ?? [])
            self.sportsRefresh+=1
            if self.trail.contains(where:{$0.title=="Set up Luma"}) {self.setup()} else {self.showFeedback("Sports saved")}
        })
        display("Sports & IPTV",choices)
        panel?.note=(draft.tuner==nil ? "Select only the apps you use.":"Plex Live TV selected.")+" Sign in inside each app. Plex IPTV uses a Dispatcharr tuner already linked to Plex."
    }

    private func findTuners(_ draft:SportsSettings) {
        run("Looking for Plex Live TV tuners…") {
            let choices=try? await SportsFeed(api:self.api).choices()
            guard !Task.isCancelled else{return}
            let available=choices ?? []
            var rows=available.map {tuner in
                Choice("DVR "+tuner.dvrID+"   ·   "+String(tuner.origin.dropFirst(7))+"   ·   "+tuner.device,
                       draft.tuner==tuner ? "checkmark.circle.fill":"antenna.radiowaves.left.and.right"){
                    self.checkTuner(tuner,draft)
                }
            }
            rows.append(Choice("Back to sports","chevron.left"){self.setupSports(draft)})
            if let parent=self.panel {self.trail.append(parent)}
            self.display("Plex Live TV",rows)
            self.panel?.note=available.isEmpty ? "No compatible tuner found. In Plex, enable a local Dispatcharr HDHomeRun with XMLTV, then try again." : "Choose your tuner to check the channel list. This won’t start a stream."
        }
    }

    private func checkTuner(_ tuner:SportsTuner,_ draft:SportsSettings) {
        run("Checking sports channels…") {
            let feed=SportsFeed(api:self.api,selection:tuner)
            let result=try? await feed.load(time:Int(Date().timeIntervalSince1970))
            guard !Task.isCancelled else{return}
            let count=result?.1.count ?? 0
            var actions=[Choice("Back to sports","chevron.left"){self.setupSports(draft)}]
            if count>0 {
                actions.insert(Choice("Use this tuner","checkmark"){
                    var updated=draft;updated.tuner=tuner;self.setupSports(updated)
                    let index=(self.panel?.items.count ?? 1)-1
                    self.panel?.cursor=max(0,index)
                },at:0)
            }
            if let parent=self.panel {self.trail.append(parent)}
            self.display("Plex IPTV",actions)
            self.panel?.note=count==0 ? "No compatible sports channels found. Check the tuner and channel mappings in Plex." :
                "\(count) sports channels found. "+(result?.2==true ? "Guide unavailable. ":"")+"Choose Use this tuner, then Save sports."
        }
    }

    func setup(){
        guard !restricted else{return}
        let audio=prefs.string(forKey:scope+"equipment") ?? "TV speakers"
        display("Set up Luma",[
            Choice("Services and sound","chevron.right"){self.refreshServices();self.setupServices(self.preferred,audio)},
            Choice("Sports & IPTV","sportscourt"){self.setupSports(SportsSettings.read(self.api.server))},
            Choice("Shield & receiver","tv.and.hifispeaker.fill"){self.settingUpRoom=true},
            Choice("Trakt  ·  Optional","clock.arrow.circlepath"){self.traktMenu()},
            Choice("Network folders and video links","folder"){self.files()},
            Choice("Done","checkmark"){}
        ])
        panel?.note="Plex connected to \(api.server.name)  ·  \(sections.count) libraries. Your saved sign-in stays on this Apple TV."
    }
    private func setupServices(_ selected:[Service],_ audio:String){
        var items=Service.picker(detectedApps).map{service in
            Choice(service.menuLabel(detectedApps),selected.contains(service) ? "checkmark.square.fill":"square"){
                let next=selected.contains(service) ? selected.filter{$0 != service}:selected+[service]
                self.setupServices(next,audio)
            }
        }
        items.append(Choice("Next","chevron.right"){self.setupAudio(selected,audio)})
        items.append(Choice("Plex only","film"){self.setupAudio([],audio)})
        display("Streaming services",items)
        panel?.note="Choose tabs to show. Sign in inside each app. You can select apps Luma didn’t detect. Set up sport in Sports & IPTV."
    }
    private func setupAudio(_ services:[Service],_ audio:String) {
        let types=["TV speakers","Soundbar","AV receiver"]
        display("Sound system",types.map{type in
            Choice(type,type==audio ? "checkmark.circle.fill":"circle"){self.setupReview(services,type)}
        })
        panel?.cursor=types.firstIndex(of:audio) ?? 0
        panel?.note="Apple TV manages HDMI audio. This preference is for your setup summary and does not change the receiver."
    }
    private func setupReview(_ services:[Service],_ audio:String) {
        func save(){
            self.prefs.set(services.map(\.rawValue),forKey:self.scope+"services.au")
            self.prefs.set(audio,forKey:self.scope+"equipment")
            if self.isStreaming {self.streaming()}
            else {self.streamTask?.cancel();self.streams=StreamingTabs()}
            self.showFeedback("Setup saved")
        }
        var items=[Choice("Save and go Home","checkmark.circle.fill"){save();self.side=nil;self.openHome()}]
        items.append(Choice("Save and set up sports","sportscourt"){save();self.setupSports(SportsSettings.read(self.api.server))})
        items.append(Choice("Save and set up Shield","tv"){save();self.settingUpRoom=true})
        items.append(Choice("Cancel setup","xmark"){})
        display("Review setup",items)
        let names=services.isEmpty ? "Plex only":services.map(\.label).joined(separator:", ")
        panel?.note="\(api.server.name)\n\(names)\n\(audio)  ·  Second player \(transferMode)"
    }
}


extension Catalog {
    func languages(_ focus:Int=0) {
        let policy=LanguagePolicy(prefs:prefs,scope:scope)
        func update(_ key:String,_ value:Any,_ cursor:Int) {
            self.prefs.set(value,forKey:self.scope+key)
            self.languages(cursor)
        }
        display("Languages & Subtitles",[
            Choice("Main language   ·   "+policy.label,"globe"){
                let all=LanguagePolicy.languages
                self.display("Main language",all.map{code in
                    Choice(LanguagePolicy.name(code),policy.main==code ? "checkmark":"circle"){
                        update("mainLanguage",code,0)
                    }
                })
                self.panel?.cursor=all.firstIndex(of:policy.main) ?? 0
            },
            Choice("Audio   ·   "+(policy.preferDub ? policy.label+" if available":"Original language"),"speaker.wave.2"){
                self.display("Audio preference",[
                    Choice("Original language",policy.preferDub ? "circle":"checkmark"){update("preferDub",false,1)},
                    Choice(policy.label+" if available",policy.preferDub ? "checkmark":"circle"){update("preferDub",true,1)}
                ])
                self.panel?.cursor=policy.preferDub ? 1:0
            },
            Choice("Subtitles   ·   "+policy.mode.rawValue,"captions.bubble"){
                let modes=LanguagePolicy.SubtitleMode.allCases
                self.display("Automatic subtitles",modes.map{mode in
                    Choice(mode.rawValue,policy.mode==mode ? "checkmark":"circle"){update("subtitleMode",mode.rawValue,2)}
                })
                self.panel?.note="Use full subtitles in "+policy.label+" when available."
                self.panel?.cursor=modes.firstIndex(of:policy.mode) ?? 0
            }
        ])
        panel?.note="Defaults for this profile. Choices for a specific title or series take priority."
        panel?.cursor=focus
    }
}


extension Catalog {
    func marker(_ item:Title)->WatchMarker {
        if !item.online {return WatchMarker(item)}
        guard !restricted else{return .empty}
        if pickPrefs.streaming[item.guid]?.finished==true || synced.matches(item)?.finished==true {return .complete}
        return listingMarkers[item.guid] ?? .empty
    }

    // Only match the two visible rows. A single cancellable read on the user's
    // server avoids a library scan and never asks providers for viewing history.
    var visibleListings:[String] {
        guard !restricted,!isSports,detail==nil,play==nil,watch==nil else{return []}
        let b=screen
        let first=isHome || tabbed ? max(0,b.row-1):(b.isGrid ? max(0,min(b.row-1,b.rails.count-2)):b.row)
        var keys=Set<String>()
        for r in b.rails.indices.dropFirst(first).prefix(2) {
            let start=r==b.row ? b.visibleStart:0
            for t in b.rails[r].titles.dropFirst(start).prefix(b.isGrid ? b.columns:6) where t.online && t.discoverID != nil {
                keys.insert(t.guid)
            }
        }
        return keys.sorted()
    }
    struct MarkerQuery:Equatable {
        let keys:[String]
        let revision:Int
    }
    var markerQuery:MarkerQuery {MarkerQuery(keys:visibleListings,revision:watchRevision)}
    func loadListingMarkers(_ query:MarkerQuery) async {
        let keys=query.keys
        guard !keys.isEmpty,query==markerQuery else{return}
        do {
            try await Task.sleep(for:.milliseconds(180))
            let copies=try await api.page("/library/all",params:["guid":keys.joined(separator:",")],count:96).0
            guard !Task.isCancelled,query==markerQuery else{return}
            listingMarkers=WatchMarker.matches(copies,requested:Set(keys))
        }catch{
            if !Task.isCancelled && query==markerQuery {listingMarkers=[:]}
        }
    }
}

extension Catalog {
    var isRecommended:Bool {screen.key.hasPrefix("picks.") && !restricted}
    private var pickPrefs:PickPreferences {
        if let data=prefs.data(forKey:scope+"picks.v1"),let p=try? JSONDecoder().decode(PickPreferences.self,from:data) {return p}
        return PickPreferences()
    }
    private func libraryTabs(_ kind:String)->[FolderTab] {
        var tabs=FolderTab.tabs(kind,in:ordered)
        if !restricted && !tabs.isEmpty {tabs.append(FolderTab(key:Picks.key(kind),label:"Recommended"))}
        return tabs
    }
    private func openPickedDetail(_ page:SceneDetail){
        if let old=detail,old.title.id != page.title.id {
            if pickParents.count>=8 {pickParents.removeFirst()}
            pickParents.append((old,previousEpisode))
        }
        previousEpisode=nil
        detail=page
    }
    private func savePicks(_ config:PickPreferences){
        guard !restricted else{return}
        prefs.set(try? JSONEncoder().encode(config),forKey:scope+"picks.v1")
        if isRecommended {refreshPicks()}
    }
    private func feedbackForPick(_ t:Title,like:Bool){
        var config=pickPrefs
        config.respond(to:t,like:like)
        savePicks(config)
        showFeedback(like ? "Preference saved on this Apple TV":"Removed from recommendations")
    }
    private func reloadPicks(_ kind:String){
        guard isRecommended else{return}
        let cursor=folderCursor,prior=screen,focused=toolbar
        let invalidated=stalePicks.contains(kind)
        enterLibrary(kind,force:true)
        if !prior.rails.isEmpty {
            if !invalidated {screen=prior;screen.streamNotice="Updating…"}
            toolbar=focused
        }
        if cursor==folderTabs.count {folderCursor=cursor}
    }
    private func refreshPicks(){
        guard isRecommended,let kind=libraryKind else{return}
        pickWork?.cancel();pickResult=PickResult()
        let config=pickPrefs,key=screen.key
        let restore=screen.selected?.id ?? saved[key]?.selected?.id ?? prefs.string(forKey:scope+"last."+key)
        let prior=screen.row*screen.columns+screen.column
        let sources=ordered.filter{$0.type==kind && config.includes($0)}
        if sectionsLoading {
            screen.grid([]);screen.streamNotice="Loading libraries…";pickResult=PickResult();return
        }
        let failures=batches[FolderTab.group(kind)]?.failed ?? []
        let list=sources.filter{!failures.contains($0.id)}.flatMap{library[$0.id] ?? []}
        let problem=batches[FolderTab.group(kind)]?.notice(sources) ?? ""
        if screen.rails.isEmpty {screen.streamNotice="Finding recommendations…"}
        pickWork=Task{[weak self,api,latest,synced] in
            let result=await Picks.compute(list,kind,latest,config,api.server,history:synced)
            guard !Task.isCancelled,let self,self.screen.key==key else{return}
            self.pickResult=result
            var page=self.screen
            let focus=page.selected?.id ?? restore
            page.grid(result.titles,restore:focus)
            if let focus,!result.titles.contains(where:{$0.id==focus}) {
                let index=min(prior,max(0,result.titles.count-1))
                page.jump(row:index/page.columns,column:index%page.columns)
            }
            page.streamNotice=problem.isEmpty ? result.notice:problem
            self.screen=page
            if page.rails.isEmpty {self.toolbar=true}
        }
    }
    private func relatedChoice(_ seed:Title)->[Choice] {
        guard !restricted,!seed.online,Picks.eligible(seed) else{return []}
        return [Choice("More like this","rectangle.stack"){self.similarPicks(seed)}]
    }
    private func similarPicks(_ seed:Title) {
        guard !restricted else{return}
        let config=pickPrefs
        let sources=ordered.filter{$0.type==seed.type && config.includes($0)}
        // More can be opened while a resuming grid is still fetching its
        // sections. Always use fresh sections, independent of the grid cache.
        let api=self.api
        run("Finding similar titles"){
            let pool=await withTaskGroup(of:[Title].self){group in
                for s in sources {
                    group.addTask {
                        guard let rows=try? await api.catalog(s.id) else{return []}
                        return rows.map{item in var t=item;t.library=s.id;return t}
                    }
                }
                var items=[Title]()
                for await rows in group {items+=rows}
                return items.sorted{$0.id<$1.id}
            }
            try Task.checkCancellation()
            let result=await Picks.compute(pool,seed.type,self.latest,config,self.api.server,seed:seed,history:self.synced)
            try Task.checkCancellation()
            if result.titles.isEmpty {self.showFeedback(result.notice);return}
            self.display("More like "+seed.name,result.titles.map{item in
                Choice(item.name+"  ·  "+(item.year.isEmpty ? item.pickReason:item.year),item.type=="show" ? "tv":"film"){self.show(item)}
            })
            self.panel?.titles=result.titles.map(self.safe)
            self.panel?.note="Picked for you from your unwatched library"
        }
    }
    private func pickSettings(){
        guard !restricted else{return}
        let config=pickPrefs
        var list=[Choice]()
        if isRecommended,let kind=libraryKind {
            if pickResult.advisorPrompt != nil && !screen.rails.isEmpty {
                list.append(Choice("Ask Claude or Codex via QR","qrcode"){self.advisor(kind)})
            }
            list.append(Choice("Refresh recommendations","arrow.clockwise"){self.reloadPicks(kind)})
        }
        if isRecommended,pickResult.titles.count>1 {
            for provider in enabledProviders {
                list.append(Choice("Ask "+provider.name,"sparkles"){
                    let options=Array(self.pickResult.titles.prefix(8))
                    self.providerAdvice(provider,options:options,genres:self.pickResult.summary,mood:nil){self.show(options[$0])}
                })
            }
        }
        list.append(Choice("AI providers","sparkles"){self.aiSettings()})
        list.append(Choice("Trakt history","clock.arrow.circlepath"){self.traktMenu()})
        if PickProfile.load(api.server) != nil {
            list.append(Choice("Imported preferences  ·  "+(config.useImport ? "On":"Off"),"heart"){
                var p=self.pickPrefs;p.useImport.toggle();self.savePicks(p);self.pickSettings()
            })
        }
        list.append(Choice("Libraries","folder"){self.pickLibraries()})
        list.append(Choice("Clear my feedback and AI picks","arrow.counterclockwise"){
            self.display("Clear feedback on this Apple TV?",[
                Choice("Cancel","xmark"){},
                Choice("Clear feedback","trash"){var p=self.pickPrefs;p.clearFeedback();self.savePicks(p)}
            ])
            self.panel?.note="Clears likes, dismissals, AI picks and manual streaming status. Plex and Trakt stay unchanged."
        })
        display("Recommendations",list)
        panel?.note=config.useImport ? "Your one-time What to Watch import helps rank picks alongside new viewing on Plex, streaming and Trakt.":"Luma learns from completions, repeat films and ratings. Recent pauses are neutral. Hold a title to give feedback."
    }
    private func pickLibraries(){
        let config=pickPrefs
        let items=ordered.filter{PickPreferences.eligible($0)}.map{s in
            Choice(s.title,config.includes(s) ? "checkmark.circle.fill":"circle"){
                var changed=config
                if !changed.ignored.insert(s.id).inserted {changed.ignored.remove(s.id)}
                self.savePicks(changed);self.pickLibraries()
            }
        }
        display("Libraries",items.isEmpty ? [Choice("Done","checkmark"){}]:items)
        panel?.note="Choose where to find picks. Kids, family and animation are excluded. Imported preferences keep their original exclusions."
    }
    private func advisor(_ kind:String){
        guard !restricted,isRecommended,let text=pickResult.advisorPrompt else{return}
        let options=Array(pickResult.titles.prefix(8)),summary=pickResult.summary
        display("Choose a chat",["Claude","Codex"].map{provider in
            Choice(provider,"qrcode"){
                self.display(provider+"  ·  Pick a number",options.enumerated().map{i,t in
                    Choice(PickResult.numberedLabel(t,index:i),t.type=="show" ? "tv":"film"){
                        var config=self.pickPrefs
                        config.votes[kind+"."+provider]=Picks.id(t)
                        self.savePicks(config);self.showFeedback(provider+" pick saved")
                    }
                })
                self.panel?.advisorPrompt=text
                self.panel?.note="Genres  ·  "+summary.joined(separator:", ")
            }
        })
        panel?.note="The next screen shows a plain text QR code. You decide whether to share your favourite genres and up to eight unwatched titles."
    }
}

extension Catalog {
    // The provider deep link confirms only a successful app launch. Streaming
    // history comes from explicit feedback, synced IDs or a matched Plex copy.
    func streamFeedback(_ t:Title,finished:Bool){
        guard !restricted,t.online,!Picks.family(t.genres) else{return}
        var config=pickPrefs
        config.streaming[t.guid]=ViewingHistory.Event(keys:ViewingHistory.keys(t),kind:t.type,genres:Array(t.genres.prefix(6)),finished:finished,strength:finished ? 1:0)
        savePicks(config);objectWillChange.send()
        showFeedback(finished ? "Watched on streaming · Saved in Luma":"In progress · Saved in Luma")
    }
    private var traktStore:TraktStore {TraktStore(account:(scope+Trakt.clientID).digest)}
    private func cancelHistory(){
        historyGeneration+=1;historyWork?.cancel();historyWork=nil
    }
    private func unlinkHistory()->Bool {
        cancelHistory()
        if Trakt().configured && !traktStore.clear(){error="Couldn’t remove the Trakt sign-in from Keychain.";return false}
        synced=ViewingHistory()
        if isRecommended {refreshPicks()}
        return true
    }
    private func traktMenu(){
        guard !restricted else{return}
        guard Trakt().configured else{
            display("Trakt history",[Choice("Done","checkmark"){}])
            panel?.note="This build needs a registered Trakt app ID before you can sign in. You can still hold Select on a streaming title to record what you watched."
            return
        }
        let linked=(try? traktStore.read()) != nil
        if linked {
            display("Trakt history",[
                Choice("Sync now","arrow.clockwise"){self.startHistory(link:false,manual:true)},
                Choice("Disconnect on this Apple TV","rectangle.portrait.and.arrow.right"){
                    if self.unlinkHistory(){self.showFeedback("Trakt disconnected")}
                }
            ])
            panel?.note="Luma reads watched movies, shows and paused titles. Nothing is posted to Trakt. Disconnecting clears this Apple TV’s Trakt data."
        }else {
            display("Trakt history",[Choice("Sign in to Trakt","person.crop.circle"){self.startHistory(link:true,manual:true)}])
            panel?.note="Use a phone to link Trakt. Luma reads watched movies, episodes and paused titles for recommendations. It never uploads your Plex history."
        }
    }
    func syncIfNeeded(){
        guard !restricted,Trakt().configured,historyWork==nil,Date().timeIntervalSince1970-synced.updated>900,(try? traktStore.read()) != nil else{return}
        startHistory(link:false,manual:false)
    }
    private func startHistory(link:Bool,manual:Bool){
        guard !restricted,Trakt().configured,historyWork==nil else{return}
        cancelHistory()
        let generation=historyGeneration,store=traktStore,client=Trakt()
        if link {
            display("Link Trakt",[Choice("Cancel","xmark"){self.cancelHistory()}])
            panel?.note="Requesting a code from Trakt…"
        }else if manual {showFeedback("Syncing Trakt history…")}
        historyWork=Task { [weak self] in
            defer {if let self,self.historyGeneration==generation {self.historyWork=nil}}
            do {
                var login:TraktLogin
                if link {
                    let code=try await client.begin()
                    guard self?.historyGeneration==generation,self?.panel?.title=="Link Trakt" else{return}
                    self?.panel?.note="Visit "+code.link+" on your phone and enter "+code.user+". Waiting for approval…"
                    login=try await client.poll(code)
                    try Task.checkCancellation()
                    guard self?.historyGeneration==generation,self?.panel?.title=="Link Trakt" else{return}
                    try store.save(login)
                    self?.panel=nil;self?.trail=[]
                    self?.showFeedback("Trakt connected · Importing history")
                }else{
                    guard let existing=try store.read() else{return}
                    login=existing
                    if login.expires<Date().timeIntervalSince1970+300 {
                        login=try await client.renew(login)
                        guard self?.historyGeneration==generation else{return}
                        try store.save(login)
                    }
                }
                let data=try await client.history(login)
                guard let self,self.historyGeneration==generation,!Task.isCancelled else{return}
                self.synced=data
                if self.isRecommended {self.refreshPicks()}
                if manual {self.showFeedback("Synced "+String(data.entries.count)+" titles from Trakt")}
            }catch {
                guard let self,self.historyGeneration==generation,!Task.isCancelled else{return}
                if link && self.panel?.title=="Link Trakt" {self.panel=nil;self.trail=[]}
                let reason:String
                switch error {
                case TraktProblem.denied:reason="Trakt sign-in declined"
                case TraktProblem.expired:reason="Trakt code expired. Request a new one."
                case TraktProblem.signIn:
                    _=self.unlinkHistory();reason="Link Trakt again in Recommendations"
                case TraktProblem.storage:reason="Couldn’t save the Trakt sign-in in Keychain"
                default:reason="Trakt is unavailable. Try again later."
                }
                if manual || (error as? TraktProblem) == .signIn {self.showFeedback(reason)}
            }
        }
    }
}

// Only a remote-driven season change gets a second opportunity to recover
// from a stalled local metadata GET. Cancel the first attempt before retrying.
// All ordinary server responses, including errors and empty seasons, are final.
private extension PlexAPI {
    func seasonSelection(_ id:String) async throws ->[Title] {
        let result=try await withThrowingTaskGroup(of:[Title]?.self){group ->[Title]? in
            group.addTask {
                do {return try await self.children(id)}
                catch let error as URLError where error.code == .networkConnectionLost || error.code == .timedOut {
                    return nil
                }
            }
            group.addTask {
                try await Task.sleep(nanoseconds:1_650_000_000)
                return nil
            }
            defer {group.cancelAll()}
            guard let first=try await group.next() else{throw CancellationError()}
            return first
        }
        try Task.checkCancellation()
        if let result {return result}
        return try await children(id)
    }
}

extension Catalog {
    // A series page can display many episodes. Capture the specific tile
    // when the viewer opens its menu, not whatever is focused on confirmation.
    var canHoldEpisode:Bool {
        guard let d=detail,d.title.type=="show",d.line==2,d.focusedEpisode != nil else{return false}
        return !loadingEpisodes && !savingWatch && !savingRepair && panel==nil && pending==nil &&
            play==nil && error==nil && synopsis==nil && watch==nil && trailers==nil && repair==nil && side==nil
    }
    func episodeOptions(){
        guard canHoldEpisode,let d=detail,let t=d.focusedEpisode else{return}
        var items=[Choice(t.offset>0 ? "Resume":"Play","play.fill"){self.startEpisode(d)},
                   Choice("Playback Options","slider.horizontal.3"){self.startEpisode(d,choose:true)},
                   Choice(t.watched ? "Mark unwatched":"Mark watched","checkmark.circle"){
                       self.confirmWatch(WatchUpdate(target:t,watched:!t.watched))
                   },
                   Choice(personal.contains(t) ? "Remove from My List":"Add to My List","bookmark"){self.toggleList(t)}]
        items+=continueActions(t)
        items+=diskActions(t)
        display(t.badge+"  ·  "+safe(t).name,items)
    }
    private func continueActions(_ t:Title)->[Choice] {
        guard t.playable,!t.online else{return []}
        let rail=isHome ? screen.rails.first{$0.name=="Continue Watching"}:nil
        guard let target=(rail?.titles ?? latest).first(where:{$0.id==t.id && $0.guid==t.guid}),
              !hidden.contains(t.id) else{return []}
        return [Choice("Remove from Continue Watching","minus.circle"){
            if self.restricted {self.hideContinue(target);return}
            self.display("Remove from Continue Watching?",[
                Choice("Remove for my Plex account","minus.circle"){self.dismissContinue(target)},
                Choice("Hide on this Apple TV","eye.slash"){self.hideContinue(target)},
                Choice("Cancel","xmark"){}
            ])
            self.panel?.note=self.itemLabel(target)+"\nThis leaves the file and watched status alone."
        }]
    }
    private func itemLabel(_ t:Title)->String {
        let title=safe(t)
        let parts=title.type=="episode" ? [title.series,title.badge,title.name]:[title.name,title.year]
        return parts.filter{!$0.isEmpty}.joined(separator:"  ·  ")
    }
    private func dismissContinue(_ t:Title) {
        guard !savingWatch,!restricted else{return}
        pauseWarmup();savingWatch=true
        run("Removing from Continue Watching"){
            defer {self.savingWatch=false}
            let rows=try await self.api.removeFromContinueWatching(t)
            self.updateContinue(rows);self.remember()
            self.showFeedback("Removed from Continue Watching")
        }
    }
    private func diskActions(_ t:Title)->[Choice] {
        guard !restricted,DiskSelection.eligible(t) else{return []}
        let name=t.type=="episode" ? "Delete episode from disk…":"Delete movie from disk…"
        return [Choice(name,"trash"){
            guard self.play==nil,!self.restricted,!self.savingWatch else{return}
            self.run("Checking this file in Plex"){
                let selection=try await self.api.diskSelection(t)
                try Task.checkCancellation()
                if selection.versions.count==1 {
                    self.confirmFile(selection.versions[0],selection)
                }else{
                    let choices=selection.versions.enumerated().map{n,file in
                        Choice(String(n+1)+"  ·  "+file.label,"film"){self.confirmFile(file,selection)}
                    }
                    self.display("Which version?",[Choice("Cancel","xmark"){}]+choices)
                    self.panel?.note="Choose one file to review. Other versions will stay in Plex."
                }
            }
        }]
    }
    private func confirmFile(_ file:DiskVersion,_ selection:DiskSelection) {
        let t=selection.title
        guard !restricted,selection.scope==api.server.scope,t.playable,
              let index=selection.versions.firstIndex(of:file) else{return}
        let message=t.type=="episode" ? "Delete this episode from disk?":"Delete this movie from disk?"
        display(message,[
            Choice("Cancel","xmark"){},
            Choice("Delete this file permanently","trash.fill"){
                guard self.play==nil,!self.restricted,!self.savingWatch else{return}
                self.pauseWarmup();self.savingWatch=true
                self.run("Deleting one file through Plex"){
                    defer {self.savingWatch=false}
                    let replacement=try await self.api.deleteVersion(file,from:selection)
                    self.applyDiskChange(t,file:file,replacement:replacement)
                    self.showFeedback(replacement==nil ? "File deleted in Plex":"Version deleted · Other versions kept")
                }
            }
        ])
        let version=selection.versions.count>1 ? "Version "+String(index+1)+" of "+String(selection.versions.count)+"  ·  ":""
        panel?.note=[itemLabel(t),version+file.summary,file.name,"This removes the file from your Plex server for everyone. Luma can’t undo it."].joined(separator:"\n")
    }
    private func applyDiskChange(_ t:Title,file:DiskVersion,replacement:Title?) {
        func update(_ item:Title)->Title? {
            if item.id==t.id && item.guid==t.guid {return replacement}
            // Only deleting the final version removes a counted episode.
            if replacement==nil,t.type=="episode",item.info.total>0,
               (item.type=="show" && item.id==t.seriesID || item.type=="season" && item.id==t.parent) {
                var parent=item
                parent.info.total-=1
                parent.info.completed=min(parent.info.total,max(0,item.info.completed-(t.watched ? 1:0)))
                parent.watched=parent.info.total>0 && parent.info.completed==parent.info.total
                return parent
            }
            return item
        }
        func patch(_ board:inout Browse) {
            if board.isGrid {
                board.grid(board.catalog.compactMap(update),restore:board.selected?.id)
            }else{
                board.set(board.rails.map{Rail($0.name,$0.titles.compactMap(update))})
            }
        }
        stopSeason();pauseWarmup();watchRevision &+= 1
        for batch in batches.values {batch.task?.cancel()}
        batches.removeAll()
        pickWork?.cancel();pickResult=PickResult();stalePicks=["movie","show"]
        for key in Array(library.keys){library[key]=library[key]?.compactMap(update)}
        for key in Array(saved.keys){if var page=saved[key]{patch(&page);saved[key]=page}}
        for i in houseRows.indices {houseRows[i].titles=houseRows[i].titles.compactMap(update)}
        latest=latest.compactMap(update);listed=listed.compactMap(update)
        if prefs.string(forKey:scope+"part."+t.id)==file.part {prefs.removeObject(forKey:scope+"part."+t.id)}
        if previousEpisode?.title.id==t.id {previousEpisode=nil}
        pickParents.removeAll()
        if var d=detail,d.title.type=="show",d.title.id==t.seriesID {
            d.title=update(d.title) ?? d.title
            d.seasons=d.seasons.compactMap(update)
            d.episodes=d.episodes.compactMap(update)
            d.episode=min(d.episode,max(0,d.episodes.count-1));d.episodeAction=0
            d.line=d.episodes.isEmpty ? 1:2
            detail=d
        }else if detail?.title.id==t.id {detail=nil}
        patch(&screen)
        if screen.rails.isEmpty {toolbar=true}
        remember();refreshQueued=true
    }
}

@MainActor extension Catalog {
    private var homeProvider:PickProvider? {
        guard !restricted else{return nil}
        return try? planVault.read().homeProvider
    }
    private var enabledProviders:[PickProvider] {
        guard !restricted else{return []}
        return (try? planVault.read().enabled) ?? []
    }
    private func aiSettings(focus:Int=0) {
        guard !restricted else{return}
        guard let db=try? planVault.read() else{error=PlanError.storage.message;return}
        let primary=db.homeProvider?.name ?? "Luma only"
        let secondary=db.secondProvider?.name ?? "Off"
        let names=db.connections.map{$0.name}.joined(separator:" and ")
        let status=names.isEmpty ? "Connect either service below, or keep everything local." : "Connected to "+names+"."
        let choices=[
            Choice("Primary  ·  "+primary,"1.circle"){self.chooseRole(secondary:false)},
            Choice("Secondary  ·  "+secondary,"2.circle"){self.chooseRole(secondary:true)},
            Choice("ChatGPT accounts","person.crop.circle"){self.planAccounts()},
            Choice("Claude","key"){self.claudeSettings()},
            Choice("Done","checkmark"){}
        ]
        display("AI providers",choices)
        panel?.cursor=focus
        panel?.note=status+" Home asks only your primary. Choose the secondary for a second opinion. Claude API charges may apply."
    }
    private func chooseRole(secondary:Bool) {
        guard !restricted else{return}
        guard let db=try? planVault.read() else{error=PlanError.storage.message;return}
        let owner=scope,primary=db.homeProvider,backup=db.secondProvider
        let selected=secondary ? backup:primary
        func option(_ name:String,_ provider:PickProvider?)->Choice {
            Choice(name,selected==provider ? "checkmark":"circle"){
                guard self.scope==owner,!self.restricted else{return}
                do {
                    try PlanManager.shared.update(self.planVault){profiles in
                        guard profiles.homeProvider==primary,profiles.secondProvider==backup else{throw PlanError.identity}
                        try profiles.assign(provider,asSecondary:secondary)
                    }
                    self.aiSettings(focus:secondary ? 1:0)
                }catch{self.error="Couldn’t save this choice. Reopen AI providers and check your connections."}
            }
        }
        var choices=[option(secondary ? "Off":"Luma only",nil)]
        var note:String
        if secondary && primary==nil {
            choices.append(Choice("Choose primary first","1.circle"){self.chooseRole(secondary:false)})
            note="Choose a primary first. Both services are optional."
        }else{
            for provider in db.connections where !secondary || provider != primary {
                choices.append(option(provider.name,provider))
            }
            if !db.connections.contains(where:{$0.service == .chatGPT}) {
                choices.append(Choice("Connect ChatGPT","person.crop.circle"){self.planAccounts()})
            }
            if db.claude==nil {choices.append(Choice("Set up Claude","key"){self.claudeSettings()})}
            note=secondary ? "Your secondary only gets the shortlist when you ask for another opinion. It never takes over automatically." :
                "Home uses your primary when you confirm a pick. Luma only turns off both services and keeps your connections."
            if !secondary,let backup {note+=" Choosing "+backup.name+" swaps the two roles."}
            note+=" Claude API charges may apply."
        }
        display(secondary ? "Secondary provider":"Primary provider",choices)
        panel?.note=note
    }
    private func claudeSettings(){
        guard !restricted else{return}
        guard let db=try? planVault.read() else{error=PlanError.storage.message;return}
        var choices=[Choice]()
        if let id=db.claude?.id {
            choices.append(Choice("Remove key from this TV","trash"){
                self.display("Remove Claude from this profile?",[
                    Choice("Cancel","xmark"){},
                    Choice("Remove key","trash"){
                        guard !self.restricted else{return}
                        do {
                            try PlanManager.shared.update(self.planVault){db in
                                guard db.claude?.id==id else{throw ClaudeError.changed}
                                db.removeClaude()
                            }
                            self.aiSettings(focus:3)
                        }catch{self.error=PlanError.storage.message}
                    }
                ])
                self.panel?.note="If you use Claude on Home, Home will switch to local picks. To revoke the key everywhere, use Claude Console."
            })
        }
        choices.append(Choice(db.claude==nil ? "Add Claude API key":"Replace Claude API key","key"){
            guard !self.restricted else{return}
            self.claudeSetup=ClaudeSetup(id:self.scope)
        })
        display("Claude",choices)
        panel?.note="Use your own Claude Console developer key. Anyone using this profile can ask. Requests use API credits and may incur charges. Check your balance and billing settings first."
    }
    func storeClaude(_ input:String,owner:String)throws {
        guard !restricted,scope==owner,claudeSetup?.id==owner else{throw ClaudeError.changed}
        let connection=try ClaudeConnection(input)
        try PlanManager.shared.update(planVault){db in
            db.claude=connection
            // Never authorise a replacement credential from an earlier consent.
            db.unassign(.claude)
        }
        claudeSetup=nil
        aiSettings()
    }
    private func providerAdvice(_ provider:PickProvider,options:[Title],genres:[String],mood:String?,open:@escaping(Int)->Void) {
        guard !restricted,(2...8).contains(options.count) else{return}
        let vault=planVault
        guard let db=try? vault.read(),db.matches(provider) else{error=PlanError.identity.message;return}
        let role=db.homeProvider==provider ? "Primary":"Secondary"
        let usage:String
        switch provider {
        case .chatGPT:usage="ChatGPT plan · "+(db.current?.label ?? "ChatGPT")
        case .claude:usage="Claude API charges may apply."
        }
        display("Ask "+provider.name,[
            Choice("Pick for me","sparkles"){
                self.requestPick(provider,options:options,genres:genres,mood:mood,vault:vault,open:open)
            },
            Choice("Cancel","xmark"){}
        ])
        panel?.note=role+"  ·  "+usage+"\nSends mood when available, favourite genres and up to eight titles, years and formats. No dictation or viewing history."
    }
    private func requestPick(_ provider:PickProvider,options:[Title],genres:[String],mood:String?,vault:PlanVault,
                             first:(PickProvider,PlanSuggestion)?=nil,open:@escaping(Int)->Void){
        planRun("Using "+provider.usage,requestingPick:true){
            if let first,self.enabledProviders != [first.0,provider] {return}
            do {
                let pick=try await self.providerChoice(provider,options:options,genres:genres,mood:mood,vault:vault)
                self.presentPick(pick,provider:provider,options:options,genres:genres,mood:mood,comparison:first,open:open)
            }catch {
                // A failed second opinion does not throw away the first answer.
                if let first,!Task.isCancelled,self.planVault.scope==vault.scope,self.homeProvider==first.0 {
                    self.presentPick(first.1,provider:first.0,options:options,genres:genres,mood:mood,open:open)
                }
                throw error
            }
        }
    }
    private func providerChoice(_ provider:PickProvider,options:[Title],genres:[String],mood:String?,vault:PlanVault)async throws->PlanSuggestion {
        guard !restricted,planVault.scope==vault.scope,(2...8).contains(options.count) else{throw PlanError.identity}
        try Task.checkCancellation()
        guard try vault.read().matches(provider) else{throw PlanError.identity}
        let prompt=try PlanSuggestion.prompt(options,genres:genres,mood:mood)
        let pick:PlanSuggestion
        switch provider {
        case .chatGPT(let client):
            #if LOCAL_COMPANION_TEST
            guard let testPlanPick else{throw PlanError.offline}
            pick=try await testPlanPick(prompt,options.count)
            #else
            pick=try await PlanManager.shared.pick(vault,client:client,prompt:prompt,count:options.count)
            #endif
        case .claude(let id):
            guard let connection=try vault.read().claude,connection.id==id else{throw ClaudeError.changed}
            do {
                #if LOCAL_COMPANION_TEST
                guard let testClaudePick else{throw ClaudeError.offline}
                pick=try await testClaudePick(prompt,options.count)
                #else
                pick=try await ClaudeAPI().pick(connection,prompt:prompt,count:options.count)
                #endif
            }catch let failure as ClaudeError {throw failure}
            catch {throw ClaudeError.offline}
        }
        try Task.checkCancellation()
        guard !restricted,planVault.scope==vault.scope,try vault.read().matches(provider),options.indices.contains(pick.index)
            else{throw PlanError.answer}
        return pick
    }
    private func leaveHomePicker(){
        homePicker=nil
        toolbar=screen.rails.isEmpty
    }
    var homeInputActive:Bool {
        isHome && !restricted && toolbar && homePicker != nil && side==nil && ask==nil &&
        panel==nil && detail==nil && error==nil && pending==nil && play==nil &&
        claudeSetup==nil && !keyboard && !switching && !naming && !settingUpRoom && !editingMatch &&
        sidebarEditor==nil && repair==nil && synopsis==nil && watch==nil && trailers==nil &&
        trailerPlayer==nil && sportsCode==nil && sportPlayer==nil
    }
    // No network traffic, including to the recommendation service, while
    // dictation is changing. Only a separate physical OK confirms a pick.
    func updateHomeWords(_ text:String) {
        guard homeInputActive,var picker=homePicker,text != picker.words else{return}
        if !text.isEmpty {
            if picker.cursor==0 {picker=HomePicker(provider:homeProvider)}
            picker.cursor=1
        }
        picker.words=text
        homePicker=picker
    }
    private func confirmHomeRequest(){
        guard homeInputActive,let picker=homePicker,
              let request=try? picker.request(preferred) else{return}
        let provider=picker.provider
        let owner=scope,vault=planVault
        let sources=ordered,config=pickPrefs,history=synced,progress=latest,services=preferred
        run("Finding picks on "+request.source,requestingPick:provider != nil) { [api] in
            let answer=try await AskEngine.find(request,api:api,sections:sources,progress:progress,
                                                prefs:config,history:history,services:services)
            try Task.checkCancellation()
            guard self.isHome,self.scope==owner,!self.restricted,
                  self.homePicker?.words==picker.words,self.homePicker?.cursor==picker.cursor else{return}
            self.ask=AskJourney(step:.results,request:request,answer:answer,fromHome:true)
            let options=Array(answer.titles.prefix(8))
            // A single match needs no tie-breaker. A changed session stays local.
            guard options.count>1,let provider,self.homeProvider==provider else{return}
            self.pending="Asking "+provider.name
            do {
                let pick=try await self.providerChoice(provider,options:options,genres:answer.genres,mood:request.moodLabel,vault:vault)
                guard self.isHome,self.ask != nil else{return}
                self.presentPick(pick,provider:provider,options:options,genres:answer.genres,mood:request.moodLabel){self.show(options[$0])}
            }catch {
                guard !Task.isCancelled,self.scope==owner,!self.restricted else{return}
                self.homePicker=HomePicker(provider:self.homeProvider,cursor:picker.cursor,words:picker.words)
                var message=(error as? ClaudeError)?.message ?? ((error as? PlanError) ?? .offline).message
                if let other=self.enabledProviders.last,other != provider {
                    message+=" Press Right to ask "+other.name+"."
                }
                self.ask?.answer.note=message
            }
        }
    }
    func openAsk() {
        guard isSearch,!restricted else{return}
        toolbar=true;askFocused=true;side=nil
        ask=AskJourney()
    }
    func submitAsk(_ request:AskRequest,words:String?=nil) {
        guard !restricted,isSearch,ask != nil else{return}
        if let words {keyboard=false;ask?.words=words}
        ask?.request=request
        let sources=ordered,config=pickPrefs,history=synced,progress=latest,services=preferred
        run("Finding picks on "+request.source) { [api] in
            let answer=try await AskEngine.find(request,api:api,sections:sources,progress:progress,
                                                prefs:config,history:history,services:services)
            try Task.checkCancellation()
            guard var next=self.ask,self.isSearch,!self.restricted else{return}
            next.step = .results;next.cursor=0;next.answer=answer
            next.fromText=words != nil
            self.ask=next
        }
    }
    private func askOptions(_ flow:AskJourney,_ item:Title) {
        guard !restricted,flow.step == .results else{return}
        var actions=[Choice]()
        if flow.answer.titles.count>1 {
            let options=Array(flow.answer.titles.prefix(8))
            let open:(Int)->Void={n in
                guard self.ask?.answer.titles.indices.contains(n)==true else{return}
                self.ask?.cursor=n
                self.show(options[n])
            }
            for provider in enabledProviders {
                actions.append(Choice("Ask "+provider.name,"sparkles"){
                    self.providerAdvice(provider,options:options,genres:flow.answer.genres,mood:flow.request.moodLabel,open:open)
                })
            }
            if let prompt=flow.answer.advisorPrompt {
                actions.append(Choice("Copy prompt via QR","qrcode"){
                    self.display("Pick a number",options.enumerated().map{n,title in
                        Choice(PickResult.numberedLabel(title,index:n),title.type=="show" ? "tv":"film"){open(n)}
                    })
                    self.panel?.advisorPrompt=prompt
                })
            }
        }
        actions.append(Choice("Not tonight","clock"){self.askFeedback(item,like:nil)})
        actions.append(Choice("Not for me","hand.thumbsdown"){self.askFeedback(item,like:false)})
        actions.append(Choice("I like this","hand.thumbsup"){self.askFeedback(item,like:true)})
        display(AskJourney.label(item),actions)
        panel?.note="Not tonight skips this title once. Not for me hides it and reduces similar suggestions for this profile."
    }
    // A skip only edits this answer. A saved reaction shapes later rankings
    // on this Apple TV. Neither action sends a prompt or updates watch status.
    private func askFeedback(_ item:Title,like:Bool?) {
        guard !restricted,var flow=ask,flow.step == .results,detail==nil,
              let index=flow.answer.titles.firstIndex(where:{Picks.id($0)==Picks.id(item)}) else{return}
        let owner=scope,prior=pickPrefs
        flow.cursor=index
        let original=flow
        if let like {
            var config=prior
            config.respond(to:item,like:like)
            savePicks(config)
        }
        if like != true {flow.remove(item)}
        ask=flow
        let empty=flow.answer.titles.isEmpty
        var actions=[Choice(empty ? (flow.fromHome ? "Back to Home":"Change my choices"):"Back to picks","arrow.uturn.left"){
            if empty {self.back()}
        }]
        var note=like==nil ? "Skipped for this list only." : (like==true ?
            "Similar titles will rank higher for this profile." :
            "Hidden from future picks. Similar titles will rank lower for this profile.")
        if like != true,flow.answer.titles.count>=2,let provider=flow.lastProvider ?? homeProvider,
           (try? planVault.read().matches(provider))==true {
            actions.append(Choice("Ask "+provider.name+" again","sparkles"){
                guard self.scope==owner,!self.restricted,(try? self.planVault.read().matches(provider))==true,
                      let current=self.ask,current.step == .results,
                      current.answer.titles.map(Picks.id)==flow.answer.titles.map(Picks.id) else{return}
                let options=Array(current.answer.titles.prefix(8))
                self.requestPick(provider,options:options,genres:current.answer.genres,mood:current.request.moodLabel,vault:self.planVault){self.show(options[$0])}
            })
            note+=" Ask again uses "+provider.usage+" with the remaining shortlist, mood and favourite genres."
            if case .claude=provider {note+=" API charges may apply."}
        }
        actions.append(Choice("Undo","arrow.uturn.backward"){
            guard self.scope==owner,!self.restricted,self.ask?.step == .results else{return}
            if like != nil {
                var saved=self.pickPrefs
                saved.hidden=prior.hidden;saved.preferred=prior.preferred;saved.reactions=prior.reactions
                self.savePicks(saved)
            }
            self.ask=original
        })
        display(like==nil ? "Skipped for now":"Feedback saved",actions)
        panel?.replacesTrail=true
        panel?.note=note
    }

    private func chooseAsk(_ flow:AskJourney) {
        let i=flow.cursor
        guard flow.options(preferred).indices.contains(i) else{return}
        var next=flow
        switch flow.step {
        case .mood:
            if i==AskJourney.describe {keyboard=true;return}
            if i==AskJourney.source {
                next.step = .source
                next.cursor=flow.request.service.flatMap{preferred.firstIndex(of:$0)}.map{$0+1} ?? 0
            }else{
                next.request=AskRequest(mood:AskMood.allCases[i],service:flow.request.service)
                next.step = .time;next.cursor=0
            }
        case .source:
            next.request.service=i==0 ? nil:preferred[i-1]
            next.step = .mood;next.cursor=0
        case .time:
            if i>=AskJourney.lengths.count {
                let kind=i==AskJourney.lengths.count ? "movie":"show"
                next.request.kind=next.request.kind==kind ? nil:kind
            }else{
                next.request.minutes=AskJourney.lengths[i];next.step = .seen;next.cursor=0
            }
        case .seen:
            next.request.seen=AskSeen.allCases[i];submitAsk(next.request);return
        case .results:
            if let title=flow.selected {show(title);return}
            if flow.answer.titles.isEmpty {
                if isHome {ask=nil;return}
                next=AskJourney();next.request.service=flow.request.service
            }
        }
        ask=next
    }
}

@MainActor extension Catalog {
    private var planVault:PlanVault {PlanVault(scope:scope.digest)}
    private func planRun(_ message:String,requestingPick:Bool=false,_ work:@escaping ()async throws->Void) {
        let owner=scope
        run(message,requestingPick:requestingPick) {
            do{try await work()}
            catch {
                guard !Task.isCancelled,self.scope==owner,!self.restricted else{return}
                self.error=(error as? ClaudeError)?.message ?? ((error as? PlanError) ?? .offline).message
            }
        }
    }
    private func planUsage() {
        display("Manage ChatGPT usage",[Choice("Done","checkmark"){}])
        panel?.note="Open ChatGPT → Settings → Usage to set a cap for Luma. Leave credit use off for included plan usage only. Luma has no API billing fallback."
    }
    private func planConnect(_ existing:PlanAccount?=nil) {
        guard !restricted else{return}
        let vault=planVault
        planRun("On your paired Mac, open Connect ChatGPT.command in the Luma folder. Approve Luma in the browser within five minutes.") {
            let first=try await PlanManager.shared.connect(vault,previous:existing)
            try Task.checkCancellation()
            guard !self.restricted,self.planVault.scope==vault.scope else{return}
            self.display(first ? "ChatGPT plan connected":"ChatGPT connected",[
                Choice("Choose providers","sparkles"){self.aiSettings()},Choice("Done","checkmark"){},Choice("Manage usage","slider.horizontal.3"){self.planUsage()}
            ])
            self.panel?.note="Choose ChatGPT as primary or secondary to use it. Connecting alone never requests a pick. Your Mac can sleep."
        }
    }
    private func planAccounts() {
        guard !restricted else{return}
        let vault=planVault
        guard let db=try? vault.read() else{error=PlanError.storage.message;return}
        var choices=db.accounts.map{account in
            let active=db.active==account.client && account.linked
            return Choice(account.label+(active ? "  ·  Active":account.linked ? "":"  ·  Reconnect"),active ? "checkmark.circle.fill":"person.circle"){
                var actions=[Choice]()
                if account.linked && !active {
                    actions.append(Choice("Use this account","checkmark"){
                        do{try PlanManager.shared.select(account.client,vault:vault);self.aiSettings(focus:2)}
                        catch{self.error=PlanError.storage.message}
                    })
                }
                actions.append(Choice(account.linked ? "Reconnect":"Continue with ChatGPT","person.crop.circle"){self.planConnect(account)})
                if !account.access.isEmpty {
                    actions.append(Choice("Sign out","rectangle.portrait.and.arrow.right"){
                        self.planRun("Signing out of ChatGPT"){
                            let revoked=try await PlanManager.shared.signOut(account.client,vault:vault)
                            try Task.checkCancellation()
                            self.display("Signed out on this Apple TV",[Choice("AI providers","sparkles"){self.aiSettings(focus:2)},Choice("Done","checkmark"){}])
                            self.panel?.note=revoked ? "The renewable session has ended.":"Remote sign-out wasn’t confirmed. Disconnect Luma in ChatGPT settings."
                        }
                    })
                }
                self.display(account.label,actions)
                self.panel?.note=account.linked ? "This account can use its ChatGPT plan in Luma.":"Reconnect this registration to enable ChatGPT plan usage."
            }
        }
        choices.append(Choice(db.accounts.isEmpty ? "Continue with ChatGPT":"Add another account","person.badge.plus"){self.planConnect()})
        choices.append(Choice("Manage usage","slider.horizontal.3"){self.planUsage()})
        display("ChatGPT accounts",choices)
        panel?.note="Use your ChatGPT plan for picks. Anyone using this Luma profile can ask. Only send a shortlist when you choose. For included usage only, keep credits off in ChatGPT settings."
    }
    private func presentPick(_ pick:PlanSuggestion,provider:PickProvider,options:[Title],genres:[String],mood:String?,
                             comparison:(PickProvider,PlanSuggestion)?=nil,open:@escaping(Int)->Void){
        let item=options[pick.index]
        var actions=[Choice("View "+AskJourney.label(item),"info.circle"){open(pick.index)}]
        var note=pick.reason
        let providers=enabledProviders
        if let comparison {
            let previous=AskJourney.label(options[comparison.1.index])
            note+="\n"+comparison.0.name+" picked "+String(previous.prefix(60))+"."
            actions.append(Choice("View "+comparison.0.name+"’s pick","arrow.uturn.backward"){
                guard self.enabledProviders==providers,providers.contains(provider),providers.contains(comparison.0) else{return}
                self.presentPick(comparison.1,provider:comparison.0,options:options,genres:genres,mood:mood,comparison:(provider,pick),open:open)
                self.panel?.replacesTrail=true
            })
        }else if providers.count==2,providers.first==provider {
            let other=providers[1],vault=planVault
            actions.append(Choice("Ask "+other.name+" too","sparkles"){
                guard self.enabledProviders==providers,self.planVault.scope==vault.scope else{return}
                self.requestPick(other,options:options,genres:genres,mood:mood,vault:vault,first:(provider,pick),open:open)
            })
            note+="\nA second opinion sends the same shortlist to "+other.name+"."
            if case .claude=other {note+=" API charges may apply."}
        }
        if let flow=ask,flow.step == .results,detail==nil,
           let position=flow.answer.titles.firstIndex(where:{Picks.id($0)==Picks.id(item)}) {
            ask?.cursor=position;ask?.lastProvider=provider
            actions.append(Choice("Not tonight","clock"){self.askFeedback(item,like:nil)})
            actions.append(Choice("Not for me","hand.thumbsdown"){self.askFeedback(item,like:false)})
            note+="\nNot tonight skips once. Not for me hides it and reduces similar picks."
        }else if isRecommended {
            actions.append(Choice("Not for me","hand.thumbsdown"){self.feedbackForPick(item,like:false)})
            note+="\nNot for me hides it and reduces similar picks."
        }
        actions.append(Choice("Back to picks","arrow.uturn.left"){})
        display(provider.name+"’s pick",actions)
        panel?.note=note
    }
}

extension PlanSuggestion {
    static func prompt(_ options:[Title],genres:[String],mood:String?)throws->String {
        struct Candidate:Encodable {let number:Int;let title,year,format:String}
        struct Input:Encodable {let mood:String?;let genres:[String];let titles:[Candidate]}
        let titles=options.prefix(8).enumerated().map{index,t in
            Candidate(number:index+1,title:String(AskJourney.label(t).prefix(96)),
                      year:String(t.year.filter(\.isNumber).prefix(4)),format:t.type=="show" ? "series":"film")
        }
        let input=Input(mood:mood,genres:genres.prefix(6).map{String($0.prefix(32))},titles:titles)
        return String(decoding:try JSONEncoder().encode(input),as:UTF8.self)
    }
}
