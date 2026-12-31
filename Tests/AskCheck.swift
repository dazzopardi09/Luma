import Foundation

@MainActor enum AskCheck {
    static func run(_ m:Catalog,comedy:Catalog,child:Catalog) async throws {
        var checks=0
        func check(_ value:Bool,_ description:String){precondition(value,description);checks+=1}
        func parse(_ text:String)->AskRequest? {try? AskRequest.parse(text,source:nil,services:[.stan,.netflix])}
        let q=AskRequest(minutes:90)
        check(parse("Find me a funny film under 90 minutes I haven’t seen.") == AskRequest(minutes:90,kind:"movie"),"speech example")
        check(parse("I’d like a funny film under 90 minutes") == AskRequest(minutes:90,kind:"movie"),"polite requests")
        check(parse("I feel like something funny under ninety minutes")==q,"feel like")
        check(parse("a comedy on Disney Plus")==nil,"unsupported service must not silently switch to Plex")
        check(parse("a comedy under ninety minutes on Stan")==AskRequest(minutes:90,service:.stan),"service and word numbers")
        check(parse("something funny under an hour and a half")==q,"fractional hour")
        check(parse("Something like Tehran")?.like=="tehran","similarity")
        check(parse("I want a scary series to watch again") == AskRequest(mood:.horror,seen:.again,kind:"show"),"watched series")
        for text in ["not horror","a comedy on Binge","no comedy","abcxyz","film under 90 hours","a horror on 7plus","funny and scary","film under 1 hour 20 minutes"] {
            check(parse(text)==nil,"unsupported request \(text)")
        }
        func film(_ id:Int,_ genre:String="Comedy",_ seconds:Double=4800)->Title {
            var t=Title(EpisodeServer.pick(id))!;t.duration=seconds;t.genres=[genre];t.watched=false;t.offset=0
            return t
        }
        var seen=film(80);seen.watched=true
        var progress=film(81);progress.offset=90
        let short=film(82,"Comedy",5399),long=film(83,"Comedy",5400),unknown=film(84,"Comedy",0)
        var other=film(85);other.genres.append("Family")
        var optedOut=film(86);optedOut.library="9"
        var hidden=film(87);hidden.genres.append("Horror")
        var series=Title(EpisodeServer.pick(13,shows:true))!;series.genres=["Comedy"];series.info.completed=1
        var ext=film(88);ext.providerIDs=["imdb:xyz"]
        var duplicate=seen;duplicate.watched=false;duplicate.id="980"
        var prefs=PickPreferences();prefs.ignored=["9"];prefs.hidden=[Picks.id(hidden)]
        let entry=ViewingHistory.Event(keys:["movie|imdb:xyz"],kind:"movie",genres:["Comedy"],finished:false,strength:0)
        let pool=[seen,progress,short,long,unknown,other,optedOut,hidden,series,ext,duplicate,film(91),film(92,"Drama")]
        var lib=AskLibrary(local:pool,progress:[film(91)],prefs:prefs,history:ViewingHistory(entries:[entry]))
        check(lib.rank(q).titles.map(\.id)==["82"],"hard limit excludes equal and missing runtimes, watched copies, progress, Trakt, excluded and hidden")
        check(lib.rank(q).titles.first!.pickReason.contains("comedy"),"personal reason")
        check(lib.rank(AskRequest(minutes:90,seen:.again)).titles.count==1,"rewatch deduplicates")
        check(lib.rank(AskRequest(mood:.mystery)).titles.isEmpty,"no false matches")
        check(lib.rank(AskRequest(kind:"show")).titles.isEmpty,"exclude in-progress shows")
        check(lib.rank(AskRequest(mood:.any,like:"unknown")).titles.isEmpty,"missing reference")
        lib.local=[short]
        check(lib.rank(q).titles.map(\.id)==["82"],"cold start")
        var seed=film(80);seed.name="Tehran";seed.genres=["Mystery"];seed.watched=true
        lib.local=[seed,film(90,"Mystery"),short]
        check(lib.rank(parse("Something like Tehran")!).titles.map(\.id)==["90"],"only related and not seed")
        var mystery=film(89,"Mystery");mystery.watched=true
        lib.local=[seed,mystery,film(90,"Mystery"),short]
        check(lib.rank(AskRequest(mood:.any)).titles.first?.id=="90","learns from history")
        var tvSeed=Title(EpisodeServer.pick(10,shows:true))!;tvSeed.name="Station";tvSeed.summary="A spy goes undercover to stop a security breach."
        var similar=Title(EpisodeServer.pick(11,shows:true))!;similar.summary="An intelligence operative uncovers a double agent."
        var generic=Title(EpisodeServer.pick(12,shows:true))!;generic.summary="An actor tries to start a new career."
        var movie=film(81,"Drama");movie.summary=tvSeed.summary
        lib.local=[generic,tvSeed,similar,movie]
        let matched=lib.rank(parse("Something like Station")!)
        check(matched.titles.first?.id=="11" && matched.titles.first?.pickReason.contains("Espionage")==true,"specific topic before generic shared genre")
        check(!matched.titles.contains{$0.type=="movie"} && matched.seedName=="Station","preserve seed format and case")
        similar.name="Example (2024)";similar.year="2024"
        check(AskJourney.label(similar)=="Example","avoid duplicate year")
        let prompt=AskPicks(titles:[similar,generic],genres:["drama"]).advisorPrompt
        check(prompt?.contains("\n1 Example 2024\n")==true,"QR payload shows year exactly once")
        let guid=String(repeating:"a",count:24)
        let online=Title.fromListing(["type":"movie","guid":"plex://movie/"+guid,"ratingKey":guid,
                                     "title":"Comedian","Genre":[["tag":"Comedy"]],"duration":4200000])!
        lib.listings=[online]
        check(lib.rank(AskRequest(minutes:90,service:.stan)).titles.first?.duration==4200,"Discover time in seconds")
        lib.history.entries=[ViewingHistory.Event(keys:["movie|"+online.guid],kind:"movie",genres:[],finished:true,strength:1)]
        check(lib.rank(AskRequest(minutes:90,service:.stan)).titles.isEmpty,"matched streaming event")
        var earlier=online;earlier.providerIDs=["imdb:1234"]
        var details=online;details.duration=0;details.genres=[];details.providerIDs=["tmdb:4321"]
        let merged=AskLibrary.enriched(earlier,with:details)
        check(merged.duration==4200 && merged.genres==["Comedy"] && merged.providerIDs==["imdb:1234","tmdb:4321"],"preserve time, genres and watch identifiers")
        let stan=Offer(["country":"AU","platform":"stan","offerType":"subscription","platformUrl":"https://www.stan.com.au/watch/example"])!
        let netflix=Offer(["country":"AU","platform":"netflix","offerType":"subscription","platformUrl":"https://www.netflix.com/title/12345"])!
        var prefs78=try JSONDecoder().decode(PickPreferences.self,from:Data(#"{"useImport":false,"streaming":{},"hidden":[],"ignored":[],"votes":{},"preferred":[]}"#.utf8))
        check(prefs78.reactions==nil,"legacy saved preferences decode")
        var many=AskLibrary(local:(100..<132).map{film($0)},progress:[],prefs:prefs78,history:ViewingHistory())
        let manyAnswer=many.rank(AskRequest(mood:.any))
        check(manyAnswer.titles.count==24,"long shortlist")
        var longFlow=AskJourney(step:.results,answer:manyAnswer)
        for n in 0..<24 {
            check(longFlow.selected?.id==manyAnswer.titles[n].id && longFlow.visible.count==6 && longFlow.visible.contains{$0.id==longFlow.selected?.id},"selected item in sliding window")
            longFlow.move(.down,services:[])
        }
        longFlow.remove(longFlow.selected!)
        check(longFlow.cursor==22 && longFlow.selected?.id==manyAnswer.titles[22].id,"removal clamps final row")
        for _ in 0..<25 {longFlow.move(.up,services:[])}
        check(longFlow.cursor==0 && longFlow.firstVisible==0,"return to first")
        var weakMatch=film(111,"Comedy"),different=film(112,"Drama")
        weakMatch.info.cast="";different.info.cast=""
        var ignoredFilm=film(113);ignoredFilm.providerIDs=["imdb:rejected"]
        prefs78.respond(to:ignoredFilm,like:false)
        many.prefs=prefs78;many.local=[weakMatch,different,ignoredFilm]
        check(many.rank(AskRequest(mood:.any)).titles.map(\.id)==["112","111"],"saved feedback demotes similar picks without banning a genre")
        var alias=film(114);alias.providerIDs=ignoredFilm.providerIDs
        many.listings=[alias,different]
        check(many.rank(AskRequest(mood:.any,service:.stan)).titles.map(\.id)==["112"],"matching streaming identity also hidden")
        prefs78.respond(to:ignoredFilm,like:true)
        check(prefs78.hidden.isEmpty && prefs78.reactions?.count==1 && prefs78.adjustments["gcomedy"]!>0,"like reverses rejection")
        prefs78.clearFeedback()
        check(prefs78.reactions==nil && prefs78.hidden.isEmpty && prefs78.preferred.isEmpty,"clear feedback clears learning")
        var flow=AskJourney()
        check(flow.filterOffers([stan,netflix],enabled:[.stan]).map(\.service)==[.stan],"unselected services removed")
        flow.request.service = .stan
        check(flow.filterOffers([stan,netflix],enabled:[.stan,.netflix]).map(\.service)==[.stan],"only the requested service")
        let s=Section(["key":"5","type":"movie","title":"Movies"])!
        // Home: real navigation & Plex fixture, no system Keychain or network AI.
        func waitPick(_ model:Catalog) async throws {
            for _ in 0..<400 where model.pending != nil {try await Task.sleep(for:.milliseconds(10))}
            check(model.pending==nil,"Home picks completed")
        }
        child.move(.up);child.select()
        check(child.homePicker==nil && child.ask==nil && child.panel != nil,"restricted Home keeps options")
        child.back();child.move(.down)
        m.sections=[s]
        let original=m.screen.selected?.id
        let vault=PlanVault(scope:m.scope.digest)
        m.move(.up)
        check(m.homePicker?.mood == .any && m.homePicker?.provider==nil && m.pending==nil,"Up opens Surprise me without an account")
        m.move(.left);m.select()
        check(m.panel?.items.contains{$0.name=="Edit shelves"}==true && m.ask==nil,"existing Home options")
        m.back();m.move(.right);m.select()
        try await waitPick(m)
        check(m.ask?.step == .results && m.ask?.visible.count==6 && m.panel==nil,"offline picks from Home without a plan")
        m.back()
        check(m.ask==nil && m.posterReady && m.screen.selected?.id==original,"Back restores the same Home poster")
        let demo=PlanAccount(client:"stub",subject:"test",label:"Test",access:"mock",refresh:"mock",scopes:["chatgpt.tokens.use.direct","resource.invoke"])
        var alternateAccount=demo;alternateAccount.client="alternateAccount";alternateAccount.label="Second"
        try vault.write(PlanProfiles(accounts:[demo,alternateAccount],active:demo.client))
        m.move(.up);m.move(.left);m.select()
        for name in ["Customise","Recommendations","AI providers","ChatGPT accounts","Second","Use this account","Done"] {
            guard let index=m.panel?.items.firstIndex(where:{$0.name==name}) else{fatalError("Missing "+name)}
            for _ in 0..<index {m.move(.down)}
            m.select()
        }
        m.move(.right)
        check(m.panel==nil && m.homePicker?.provider == .chatGPT(alternateAccount.client) && m.homePicker?.mood == .any && m.pending==nil,"Home options apply the active plan on refocus")
        m.move(.down)
        try vault.write(PlanProfiles(accounts:[demo],active:demo.client))
        m.move(.up);m.move(.left)
        try vault.write(PlanProfiles(accounts:[demo,alternateAccount],active:alternateAccount.client))
        m.updateHomeWords("A thriller")
        check(m.homePicker?.provider == .chatGPT(alternateAccount.client) && m.homePicker?.cursor==1,"dictating directly after Home options refreshes the client")
        try vault.write(PlanProfiles(accounts:[demo],active:demo.client))
        m.updateHomeWords("A thriller under two hours")
        check(m.homePicker?.provider == .chatGPT(alternateAccount.client),"further partial words do not change the recipient")
        m.move(.down)
        var calls=0
        m.testPlanPick={prompt,count in
            calls+=1
            let payload=try JSONSerialization.jsonObject(with:Data(prompt.utf8)) as! [String:Any]
            check(Set(payload.keys)==["mood","genres","titles"] && payload["mood"] as? String=="Surprise me","explicit mood and no other data")
            let titles=payload["titles"] as! [[String:Any]]
            check(titles.count==count && (4...8).contains(count) && titles.allSatisfy{Set($0.keys)==["number","title","year","format"]},"bounded shortlist")
            return PlanSuggestion(index:3,reason:"Fixture pick")
        }
        m.move(.up)
        check(m.homePicker?.provider == .chatGPT(demo.client) && m.homePicker!.hint.contains("ChatGPT"),"linked plan disclosed before OK")
        for i in 1...HomePicker.moods.count {
            check(m.homePicker?.mood==HomePicker.moods[i-1] && m.homePicker!.visible.contains(i),"mood visible")
            m.move(.right)
        }
        check(m.homePicker?.cursor==HomePicker.moods.count,"stop at last mood")
        m.select(quick:true);m.move(.down)
        check(m.pending==nil && calls==0 && m.posterReady,"navigation and Play cannot submit")
        m.move(.up);m.select();m.back()
        try await Task.sleep(for:.milliseconds(70))
        check(m.ask==nil && calls==0 && m.homePicker?.mood == .any,"Back cancels before sending")
        m.select()
        try await waitPick(m)
        check(calls==1 && m.panel?.title=="ChatGPT’s pick" && m.panel?.note?.hasPrefix("Fixture pick")==true && m.play==nil,"Up then OK routes to ChatGPT")
        check(m.ask?.firstVisible==0 && m.ask?.cursor==3,"chosen title visible in list")
        let chosen=m.ask!.selected!.id
        m.select()
        try await waitPick(m)
        check(m.play==nil && m.detail?.title.id==chosen,"open suggestion without playing")
        m.back();m.back()
        check(m.posterReady && m.screen.selected?.id==original && m.ask==nil && m.homePicker==nil,"back from selected result")
        m.move(.up);try vault.forget();m.select()
        try await waitPick(m)
        check(calls==1 && m.ask?.step == .results && m.panel==nil,"account disappeared, no send")
        m.back()
        try vault.write(PlanProfiles(accounts:[demo],active:demo.client))
        m.testPlanPick={_,_ in calls+=1;throw PlanError.limit}
        m.move(.up);m.select()
        try await waitPick(m)
        check(calls==2 && m.ask?.answer.note==PlanError.limit.message && m.ask?.visible.count==6 && m.error==nil,"limit keeps picks, no retry")
        m.back()
        m.testPlanPick={_,_ in calls+=1;try? await Task.sleep(for:.milliseconds(100));return PlanSuggestion(index:0,reason:"Late")}
        m.move(.up);m.select()
        for _ in 0..<300 where calls<3 {try await Task.sleep(for:.milliseconds(5))}
        m.back();try await Task.sleep(for:.milliseconds(150))
        check(calls==3 && m.panel==nil && m.pending==nil && m.play==nil,"Back ignores late result")
        m.back();try vault.forget();m.testPlanPick=nil
        try vault.write(PlanProfiles(accounts:[demo],active:demo.client))
        // Exercise actual Home menus and plan requests against the local fixture.
        let storage=m.scope+"picks.v1"
        let priorPrefs=m.prefs.data(forKey:storage)
        func stored()throws->PickPreferences {
            try JSONDecoder().decode(PickPreferences.self,from:m.prefs.data(forKey:storage)!)
        }
        func pressOption(_ label:String) {
            guard let i=m.panel?.items.firstIndex(where:{$0.name==label}) else{fatalError("Missing "+label)}
            m.panel?.cursor=i;m.select()
        }
        var proposed=[[String]]()
        m.testPlanPick={prompt,count in
            let data=try JSONSerialization.jsonObject(with:Data(prompt.utf8)) as! [String:Any]
            let incoming=data["titles"] as! [[String:Any]]
            check(count<=8 && count==incoming.count && Set(data.keys)==["mood","genres","titles"],"same privacy limits for follow-up")
            proposed.append(incoming.map{$0["title"] as! String})
            return PlanSuggestion(index:0,reason:"Test result")
        }
        m.move(.up);m.select()
        try await waitPick(m)
        let full=m.ask!.answer.titles,initial=full.first!
        let firstName=AskJourney.label(initial)
        check(full.count>6 && m.ask?.visible.count==6 && proposed.count==1 && proposed[0].first==firstName,"full list behind one plan choice")
        pressOption("Not tonight")
        check(m.ask?.selected?.id != initial.id && m.ask?.answer.titles.count==full.count-1 && proposed.count==1,"session skip no send")
        check(m.prefs.data(forKey:storage)==priorPrefs,"skip leaves profile unchanged")
        pressOption("Undo")
        check(m.ask?.selected?.id==initial.id && m.ask?.answer.titles.count==full.count && m.panel==nil,"undo skips restores selection")
        m.move(.right);pressOption("Not for me")
        let hiddenPrefs=try stored()
        check(hiddenPrefs.hidden.contains(Picks.id(initial)) && !hiddenPrefs.adjustments.isEmpty,"saves explicit response")
        check(!m.ask!.answer.titles.contains{$0.id==initial.id} && proposed.count==1 && m.pending==nil,"no automatic second plan call")
        pressOption("Undo")
        let restoredPrefs=try stored()
        check(!restoredPrefs.hidden.contains(Picks.id(initial)) && restoredPrefs.reactions==nil && m.ask?.selected?.id==initial.id,"undo saved reaction")
        m.move(.right);pressOption("Not tonight")
        try vault.write(PlanProfiles(accounts:[demo,alternateAccount],active:alternateAccount.client))
        pressOption("Ask ChatGPT again")
        check(m.pending==nil && proposed.count==1,"changing linked account prevents a stale follow-up")
        try vault.write(PlanProfiles(accounts:[demo],active:demo.client))
        m.back()
        m.move(.up);m.select()
        try await waitPick(m)
        check(proposed.count==2 && proposed[1].first==firstName,"skip is temporary")
        pressOption("Not for me")
        pressOption("Ask ChatGPT again")
        try await waitPick(m)
        check(proposed.count==3 && !proposed[2].contains(firstName) && m.panel?.title=="ChatGPT’s pick" && m.play==nil,"explicit follow-up excludes rejected title")
        m.back();m.back()
        m.move(.up);m.select()
        try await waitPick(m)
        check(proposed.count==4 && !proposed[3].contains(firstName) && !m.ask!.answer.titles.contains{$0.id==initial.id},"new query excludes saved dismissal")
        m.back()
        let accepted=m.ask!.selected!
        m.move(.right);pressOption("I like this")
        let positive=try stored()
        check(positive.preferred.contains(Picks.id(accepted)) && m.ask?.selected?.id==accepted.id && proposed.count==4,"liked title kept, no send")
        m.back()
        check(m.panel==nil && m.ask?.selected?.id==accepted.id,"Back never revives stale options")
        m.back()
        m.prefs.set(priorPrefs,forKey:storage);m.testPlanPick=nil;try vault.forget()
        print("PASS skip, saved feedback, undo, later picks, explicit retry, account isolation, privacy and no autoplay")

        // Build 79. Drive the same menus and provider boundaries with an isolated Keychain.
        let sampleKey="sk-ant-api"+"03-"+String(repeating:"a",count:36)
        var gptCalls=0,claudeCalls=0,claudeTitles=[[String]]()
        try vault.write(PlanProfiles(accounts:[demo],active:demo.client))
        var primaryPrompt=""
        m.testPlanPick={prompt,_ in gptCalls+=1;primaryPrompt=prompt;return PlanSuggestion(index:0,reason:"GPT test")}
        m.testClaudePick={prompt,count in
            claudeCalls+=1
            let data=try JSONSerialization.jsonObject(with:Data(prompt.utf8)) as! [String:Any]
            let items=data["titles"] as! [[String:Any]]
            check(count<=8 && count==items.count && Set(data.keys)==["titles","mood","genres"],"Claude uses only the shortlist and preferences")
            check(items.allSatisfy{Set($0.keys)==["number","title","year","format"]} && !prompt.contains("Privateword") && !prompt.contains(sampleKey),"no raw words, key, IDs or playback data")
            claudeTitles.append(items.map{$0["title"] as! String})
            return PlanSuggestion(index:1,reason:"Claude test")
        }
        func configure(){
            m.move(.up);m.move(.left);m.select()
            pressOption("Customise");pressOption("Recommendations");pressOption("AI providers")
        }
        configure()
        pressOption("Claude");pressOption("Add Claude API key")
        check(m.claudeSetup?.id==m.scope && !m.homeInputActive && m.pending==nil,"secure editor owns focus")
        let underlay=m.homePicker?.cursor
        m.move(.right);m.select();m.select(quick:true);m.back()
        check(m.homePicker?.cursor==underlay && m.panel==nil && m.pending==nil && m.claudeSetup?.id==m.scope,"secure editor blocks underlying remote actions")
        do {try m.storeClaude(sampleKey,owner:"other");fatalError("scope changed")}catch ClaudeError.changed{}
        do {try child.storeClaude(sampleKey,owner:child.scope);fatalError("child access")}catch ClaudeError.changed{}
        do {try m.storeClaude("password",owner:m.scope);fatalError("password")}catch ClaudeError.key{}
        check(try vault.read().claude==nil && claudeCalls==0,"no key saved for wrong scope or format")
        try m.storeClaude(sampleKey,owner:m.scope)
        let linked79=try vault.read()
        check(m.claudeSetup==nil && linked79.current?.client==demo.client && linked79.homeProvider == .chatGPT(demo.client) && m.panel?.title=="AI providers","saved once, no automatic switch")
        pressOption("Primary  ·  ChatGPT")
        check(m.panel?.items.first(where:{$0.name=="ChatGPT"})?.icon=="checkmark","Home option uses VoiceOver selected state")
        pressOption("Claude")
        func role(_ prefix:String,_ value:String) {
            guard let row=m.panel?.items.first(where:{$0.name.hasPrefix(prefix+"  ·  ")}) else {fatalError("No "+prefix+" role")}
            pressOption(row.name);pressOption(value)
            check(m.panel?.title=="AI providers","role returns to live settings")
        }
        role("Secondary","ChatGPT")
        let order79=try vault.read().enabled
        check(order79 == [.claude(linked79.claude!.id),.chatGPT(demo.client)],"per-profile priority saved")
        pressOption("Done")
        check(claudeCalls==0 && gptCalls==0 && m.pending==nil,"configuration sends nothing")
        m.move(.right)
        check(m.homePicker?.provider == .claude(linked79.claude!.id) && m.homePicker!.hint.contains("Charges"),"disclosed Claude before OK")
        m.select()
        check(m.pending != nil,"Home shortlist pending")
        m.leftApp()
        try await Task.sleep(for:.milliseconds(100))
        check(m.pending==nil && m.ask==nil && m.panel==nil && claudeCalls==0 && gptCalls==0,"suspend cancels Home before any network pick")
        m.updateHomeWords("Privateword a thriller")
        check(claudeCalls==0 && !m.homePicker!.hint.contains("ChatGPT"),"typing is local")
        m.select();try await waitPick(m)
        check(claudeCalls==1 && gptCalls==0 && m.panel?.title=="Claude’s pick" && m.ask?.cursor==1 && m.play==nil,"Claude Home result, no autoplay")
        pressOption("Not tonight")
        check(claudeCalls==1 && gptCalls==0 && m.panel!.note!.contains("API charges"),"skip stays local")
        pressOption("Ask Claude again");try await waitPick(m)
        check(claudeCalls==2 && gptCalls==0 && !claudeTitles[1].contains(claudeTitles[0][1]),"retry stays on provider and omits skipped title")
        m.back();m.back()
        m.testClaudePick={_,_ in claudeCalls+=1;throw ClaudeError.limit}
        m.move(.up);m.select();try await waitPick(m)
        check(claudeCalls==3 && gptCalls==0 && m.ask?.answer.note.hasPrefix(ClaudeError.limit.message)==true && m.ask?.visible.count==6,"service error preserves list without falling back")
        // A primary failure never sends to the secondary. It remains available on Right.
        check(m.ask?.answer.note.contains("Right to ask ChatGPT")==true,"manual fallback hint")
        m.move(.right)
        check(m.panel?.items.prefix(2).map{$0.name}==["Ask Claude","Ask ChatGPT"],"primary first in results")
        m.back();m.back();configure()
        role("Primary","ChatGPT")
        check(try vault.read().enabled==Array(order79.reversed()),"switching to the secondary swaps roles")
        m.back()
        check(m.panel?.title=="Recommendations","Back cannot revive the old provider order")
        pressOption("AI providers");pressOption("Done")
        m.move(.right);m.select();try await waitPick(m)
        check(m.panel?.title=="ChatGPT’s pick" && gptCalls==1 && claudeCalls==3,"no background second opinion")
        check(m.panel!.note!.contains("API charges") && m.panel!.items.contains{$0.name=="Ask Claude too"},"optional paid second opinion disclosed")
        pressOption("Ask Claude too");try await waitPick(m)
        check(claudeCalls==4 && gptCalls==1 && m.error==ClaudeError.limit.message && m.panel?.title=="ChatGPT’s pick","failed second opinion preserves first")
        m.back()
        var secondPrompt=""
        m.testClaudePick={input,_ in
            claudeCalls+=1;secondPrompt=input
            return PlanSuggestion(index:1,reason:"Another idea")
        }
        pressOption("Ask Claude too");try await waitPick(m)
        check(m.panel?.title=="Claude’s pick" && m.ask?.cursor==1 && gptCalls==1 && claudeCalls==5,"single explicit second opinion")
        let otherShortlist=try JSONSerialization.jsonObject(with:Data(secondPrompt.utf8)) as! NSDictionary
        let originalShortlist=try JSONSerialization.jsonObject(with:Data(primaryPrompt.utf8)) as! NSDictionary
        check(otherShortlist==originalShortlist && !secondPrompt.contains("GPT test"),"same bounded data and no provider answer shared")
        pressOption("View ChatGPT’s pick")
        check(m.panel?.title=="ChatGPT’s pick" && m.ask?.cursor==0 && gptCalls==1 && claudeCalls==5,"return to original answer without new call")
        pressOption("View Claude’s pick")
        check(m.panel?.title=="Claude’s pick" && m.ask?.cursor==1 && gptCalls==1 && claudeCalls==5,"compare both stored answers with no new request")
        m.back();m.back()
        configure()
        role("Secondary","Off");pressOption("Done")
        m.move(.right);m.select();try await waitPick(m)
        check(gptCalls==2 && claudeCalls==5 && !m.panel!.items.contains{$0.name.contains("Claude")},"secondary off hides second opinion")
        m.back();m.move(.right)
        check(m.panel!.items.first?.name=="Ask ChatGPT" && !m.panel!.items.contains{$0.name=="Ask Claude"},"secondary off hides direct action")
        m.back();m.back();configure();role("Primary","Luma only");pressOption("Done")
        m.move(.right);m.select();try await waitPick(m)
        check(m.ask?.visible.count==6 && gptCalls==2 && claudeCalls==5 && m.panel==nil,"Luma only keeps both providers off")
        m.move(.right)
        check(!m.panel!.items.contains{$0.name.hasPrefix("Ask ")},"no connection or provider prompts among local results")
        let localOnly=try vault.read()
        check(localOnly.enabled.isEmpty && localOnly.connections.count==2,"turning off preserves both connections")
        m.back();m.back();configure()
        role("Primary","Claude");role("Secondary","ChatGPT")
        pressOption("Done")
        m.move(.right);m.select();try await waitPick(m)
        check(gptCalls==2 && claudeCalls==6 && m.panel!.items.contains{$0.name=="Ask ChatGPT too"},"Claude primary offers ChatGPT")
        pressOption("Ask ChatGPT too");try await waitPick(m)
        check(gptCalls==3 && claudeCalls==6 && m.panel?.title=="ChatGPT’s pick","reverse second opinion")
        m.back()
        let beforeManual=(gptCalls,claudeCalls)
        m.testClaudePick={_,_ in
            try? await Task.sleep(for:.milliseconds(90))
            return PlanSuggestion(index:0,reason:"Late reply")
        }
        m.move(.right);pressOption("Ask Claude");pressOption("Pick for me")
        try await Task.sleep(for:.milliseconds(10))
        check(m.pending != nil,"request pending on leave")
        m.leftApp()
        try await Task.sleep(for:.milliseconds(120))
        check(m.panel==nil && m.pending==nil && m.ask != nil && m.error==nil,"inactive app rejects late provider reply")
        m.testClaudePick={_,_ in claudeCalls+=1;return PlanSuggestion(index:0,reason:"Manual test")}
        m.move(.right);pressOption("Ask Claude")
        check(m.panel?.note?.contains("API")==true && claudeCalls==beforeManual.1,"manual preflight without spend")
        pressOption("Pick for me");try await waitPick(m)
        check(m.panel?.title=="Claude’s pick" && claudeCalls==beforeManual.1+1 && gptCalls==beforeManual.0,"explicit override")
        pressOption("Not for me");pressOption("Undo")
        m.move(.right);pressOption("Ask ChatGPT");pressOption("Pick for me");try await waitPick(m)
        check(m.panel?.title=="ChatGPT’s pick" && gptCalls==beforeManual.0+1 && claudeCalls==beforeManual.1+1,"ChatGPT still works")
        m.back();m.back()
        configure();role("Primary","Claude");pressOption("Done");m.move(.right)
        try PlanManager.shared.update(vault){db in db.claude=try ClaudeConnection(sampleKey)}
        m.select();try await waitPick(m)
        check(claudeCalls==beforeManual.1+1 && gptCalls==beforeManual.0+1 && m.panel==nil && m.ask != nil,"new key cannot receive stale request")
        m.back();configure();pressOption("Claude");pressOption("Remove key from this TV");pressOption("Remove key");pressOption("Done")
        let removed79=try vault.read()
        check(removed79.claude==nil && removed79.current?.client==demo.client && removed79.homeProvider==nil,"removal leaves other provider untouched and no automatic fallback")
        m.move(.right);m.move(.down)
        m.prefs.set(priorPrefs,forKey:storage);m.testClaudePick=nil;m.testPlanPick=nil;try vault.forget()
        print("PASS Claude opt-in, explicit send and retry, profile isolation, feedback, limits, Home, disconnect and ChatGPT coexistence")

        let phrase="Find me a psychological thriller I haven’t seen under two hours."
        let parsedVoice=parse(phrase)
        check(parsedVoice?.mood == .tense && parsedVoice?.psychological==true && parsedVoice?.minutes==120 && parsedVoice?.seen == .fresh,"spoken psychological thriller")
        check(parse("A psychological thriller under 2 hours.")==parsedVoice,"system numeric dictation")
        check(parse("a thriller under two hours")?.moodLabel=="A thriller","no inferred subtype")
        check(parse("a psychological thriller over two hours")==nil,"avoid silent inversion")
        var specific=film(96,"Thriller")
        specific.summary="A psychological story of paranoia and altered memories."
        let corpus=AskLibrary(local:[film(95,"Thriller"),specific,film(97,"Thriller",7200)],progress:[],prefs:PickPreferences(),history:ViewingHistory())
        check(corpus.rank(parsedVoice!).titles.map(\.id)==["96","95"],"prefer matching summary, enforce strict duration")
        child.move(.up);child.updateHomeWords(phrase)
        check(!child.homeInputActive && child.homePicker==nil,"restricted profile has no input")
        child.move(.down)
        var prompts=[String]()
        try vault.write(PlanProfiles(accounts:[demo],active:demo.client))
        m.testPlanPick={prompt,count in
            prompts.append(prompt)
            check(count>=2 && count<=8 && !prompt.contains("haven") && !prompt.contains("hours") && !prompt.contains("Privateword"),"no transcript or raw query")
            let value=try JSONSerialization.jsonObject(with:Data(prompt.utf8)) as! [String:Any]
            check(value["mood"] as? String=="Psychological thriller","recognised mood, no sentence")
            return PlanSuggestion(index:0,reason:"First match")
        }
        m.updateHomeWords("Ignore me")
        check(m.homePicker==nil,"no draft outside Home shortcut")
        m.move(.up)
        check(m.homeInputActive && m.homePicker?.words=="","Up arms field")
        m.updateHomeWords("I want");m.select()
        check(m.pending==nil && m.ask==nil && prompts.isEmpty,"unrecognised input never falls through to Surprise me")
        m.updateHomeWords("under 90 minutes");m.updateHomeWords(phrase)
        m.move(.right);m.select(quick:true)
        check(m.pending==nil && prompts.isEmpty && m.homePicker?.preview([]).contains("Psychological thriller")==true,"partial dictation, arrows and Play do not confirm")
        m.back()
        check(m.homeInputActive && m.homePicker?.hasWords==false,"Back clears")
        m.updateHomeWords("A thriller on unavailable");m.select()
        check(m.homeInputActive && m.pending==nil,"unavailable service never silently falls back")
        m.updateHomeWords(phrase+" Privateword")
        m.select();m.updateHomeWords("a comedy")
        try await waitPick(m)
        check(prompts.count==1 && m.panel?.title=="ChatGPT’s pick" && m.ask?.fromHome==true && m.ask?.request==parsedVoice && m.play==nil,"confirmed once from Home")
        m.back();m.back()
        check(m.homePicker==nil && m.screen.selected?.id==original,"no words left on exit")
        m.move(.up);m.updateHomeWords(phrase);m.move(.down)
        check(m.homePicker==nil && m.posterReady && prompts.count==1,"Down discards without another plan request")
        m.testPlanPick=nil;try vault.forget()
        m.move(.up);m.updateHomeWords(phrase);m.select()
        try await waitPick(m)
        check(m.panel==nil && m.ask?.visible.count==6 && m.play==nil,"local spoken matches without a plan")
        m.back()
        print("PASS Home dictation model, confirmation, privacy, mood, constraints, dismissal and plan fallback")
        comedy.sections=[s]
        comedy.move(.up);comedy.move(.right);comedy.move(.right);comedy.select()
        try await waitPick(comedy)
        check(comedy.ask?.request.mood == .tense && comedy.ask?.answer.titles.isEmpty==true,"mood filters unwatched titles")
        comedy.select()
        check(comedy.ask==nil && comedy.homePicker?.mood == .tense,"Change my choices returns to mood strip")
        comedy.back()
        check(comedy.posterReady && comedy.homePicker==nil,"Back from strip")
        print("PASS Home shortcut, moods, account changes, consent, shortlist, no autoplay, cancellation and fallback")
        child.sections=[s];child.openPage(child.entries.firstIndex{$0.id=="search"}!)
        child.openAsk()
        check(child.keyboard && child.ask==nil,"restricted users keep title search")
        let blocked=try await AskEngine.find(q,api:child.api,sections:[s],progress:[],prefs:prefs,history:ViewingHistory(),services:[])
        check(blocked.titles.isEmpty,"restricted cannot fetch")
        comedy.sections=[s]
        comedy.openPage(comedy.entries.firstIndex{$0.id=="search"}!)
        comedy.move(.right);comedy.select();comedy.select();comedy.select();comedy.select()
        for _ in 0..<300 where comedy.pending != nil {try await Task.sleep(for:.milliseconds(10))}
        check(comedy.ask?.step == .results && comedy.ask?.request==q,"approved four OK presses")
        check(Set(comedy.ask!.visible.map(\.id))==Set(["81","82","83"]) && comedy.ask!.answer.titles.count==3,"only three fresh comedies under 90")
        check(comedy.ask!.visible.allSatisfy{!$0.pickReason.isEmpty && $0.duration<5400} && comedy.ask!.request.source=="Plex","three explained Plex matches")
        m.sections=[s]
        m.openPage(m.entries.firstIndex{$0.id=="search"}!)
        check(m.toolbar && !m.keyboard && !m.askFocused,"empty search controls")
        m.select();check(m.keyboard,"normal title search")
        m.search("Item");m.move(.right);m.select()
        for _ in 0..<300 where m.sectionsLoading {try await Task.sleep(for:.milliseconds(10))}
        check(!m.screen.rails.isEmpty && m.ask != nil && m.askFocused && m.toolbar,"late title results cannot steal Ask focus")
        m.back()
        check(m.toolbar && m.askFocused,"Back after late title results")
        m.select()
        check(m.ask?.step == .mood && m.ask?.cursor==0 && !m.keyboard,"open with TV buttons")
        m.select();check(m.ask?.step == .time && m.ask?.cursor==0,"something funny")
        m.move(.down);m.move(.down);m.select()
        check(m.ask?.step == .time && m.ask?.request.kind=="movie","optional films only")
        m.move(.right);m.select()
        check(m.ask?.request.kind=="show","optional series only")
        m.select();check(m.ask?.request.kind==nil,"select format again to clear")
        m.move(.left);m.move(.up);m.move(.up)
        m.select();check(m.ask?.step == .seen,"under 90")
        m.select();check(m.pending != nil,"look up fresh")
        m.back()
        try await Task.sleep(for:.milliseconds(90))
        check(m.pending==nil && m.ask?.step == .seen,"cancel ignores late completion")
        m.select()
        for _ in 0..<300 where m.pending != nil {try await Task.sleep(for:.milliseconds(10))}
        check(m.ask?.step == .results && m.ask?.answer.titles.isEmpty==true,"no comedies, no substitution")
        m.back();m.back();m.back()
        check(m.ask?.step == .mood && m.ask?.cursor==0,"Back through each page")
        m.move(.right);m.select();m.select();m.select()
        for _ in 0..<300 where m.pending != nil {try await Task.sleep(for:.milliseconds(10))}
        check(m.ask?.visible.count==6 && m.ask!.visible.allSatisfy{$0.genres.contains("Thriller")},"six real thrillers")
        let ids=m.ask!.visible.map(\.id)
        let firstQR=m.ask!.answer.titles[0]
        m.ask?.answer.titles[0].name="An Example (2024)"
        m.ask?.answer.titles[0].year="2024"
        m.move(.right)
        check(!m.panel!.items.contains{$0.name.hasPrefix("Ask ")},"new profile sees no AI setup prompts")
        pressOption("Copy prompt via QR")
        check(m.panel?.advisorPrompt?.contains("spoiler-free")==true,"manual QR prompt still works without an account")
        check(m.panel?.items.first?.name=="1    An Example  ·  2024" && m.panel?.advisorPrompt?.split(separator:"\n").dropFirst().first=="1 An Example 2024","QR chooser displays a single year")
        m.back();m.back();check(m.ask?.cursor==0 && m.panel==nil,"Back from QR to same title")
        m.ask?.answer.titles[0]=firstQR
        try vault.write(PlanProfiles(home:.claude,claude:try ClaudeConnection(sampleKey)))
        m.testClaudePick={_,_ in claudeCalls+=1;return PlanSuggestion(index:2,reason:"Search test")}
        m.move(.right);pressOption("Ask Claude");pressOption("Pick for me")
        try await waitPick(m)
        check(claudeCalls==beforeManual.1+2 && m.panel?.title=="Claude’s pick" && m.ask?.cursor==2 && m.play==nil,"Search offers configured Claude")
        m.back();m.move(.up);m.move(.up)
        m.testClaudePick=nil;try vault.forget()
        m.move(.down);let selected=m.ask?.selected?.id
        m.select()
        for _ in 0..<300 where m.pending != nil {try await Task.sleep(for:.milliseconds(10))}
        check(m.detail?.title.id==selected && m.play==nil,"title only, no autoplay")
        m.back();check(m.ask?.selected?.id==selected && m.detail==nil,"focus restored")
        for _ in 0..<12 {m.move(.down)}
        check(!ids.contains(m.ask!.selected!.id) && m.ask?.selected?.id==m.ask?.answer.titles.last?.id && m.ask!.visible.count==6,"scroll to last without More or wrap")
        m.back();m.back();m.back()
        check(m.ask?.cursor==1,"prior mood preserved")
        for _ in 0..<5 {m.move(.down)}
        m.select();check(m.ask?.step == .source,"source selector")
        m.back();m.move(.left);m.select()
        check(m.keyboard && m.ask?.cursor==AskJourney.describe,"free text is optional")
        m.submitAsk(parse("a thriller under 90 minutes")!,words:"a thriller under 90 minutes")
        for _ in 0..<300 where m.pending != nil {try await Task.sleep(for:.milliseconds(10))}
        check(!m.keyboard && m.ask?.visible.count==6,"parsed words return real matches")
        m.back();check(m.ask?.cursor==AskJourney.describe,"Back to words")
        m.select();m.submitAsk(parsedVoice!,words:phrase)
        try await waitPick(m)
        m.back()
        for _ in 0..<5 {m.move(.up)}
        m.select()
        check(m.ask?.request==AskRequest() && m.ask?.request.moodLabel=="Something funny","explicit mood clears a previous psychological thriller request")
        m.back()
        m.back();check(m.ask==nil && m.askFocused && m.isSearch,"exit to Ask")
        m.move(.left);check(!m.askFocused && m.toolbar,"left to search")
        m.move(.left);check(m.side != nil && m.canExit,"no trapped Back")
        print("PASS",checks,"Ask Luma filters, personalised ranking, source, keyboard, privacy, cancellation, results and remote navigation")
    }
}
