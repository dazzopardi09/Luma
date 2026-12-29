import SwiftUI
import UIKit

extension Catalog {
    var canSaveSport:Bool {
        isSports && side==nil && sports.area == .stations && sports.station != nil &&
        sportPlayer==nil && sportsCode==nil && pending==nil && error==nil && panel==nil && !switching
    }
    func saveSport(){
        guard canSaveSport,let added=sports.toggle() else{return}
        prefs.set(sports.stars.sorted(),forKey:scope+"sports.v1")
        showFeedback(added ? "Channel saved":"Channel removed from Saved")
    }
    func selectSport(quick:Bool) {
        guard isSports else{return}
        if sports.area == .filters {
            sports.enter()
            if !quick || sports.area != .stations {return}
        }
        if sports.area == .links {
            guard let app=SportsApp(rawValue:sports.link) else{sportsRefresh+=1;return}
            run("Opening "+app.title) {
                let opened=await UIApplication.shared.open(app.url,options:[.universalLinksOnly:true])
                if !opened && !Task.isCancelled && self.isSports {self.sportsCode=app}
            }
            return
        }
        guard let channel=sports.station else{return}
        let now=Int(Date().timeIntervalSince1970)
        guard channel.available(now) else{
            if let show=channel.next(now) {showFeedback("Starts at "+show.time(show.start))}
            else {showFeedback(sports.guideMissing ? "The guide is unavailable. Try Refresh guide.":"This channel is off air")}
            return
        }
        navigationSound.stop()
        sportPlayer=channel
    }
    func readSports()async {
        guard isSports else{return}
        sports.loading=true
        do {
            let (_,items,missing)=try await SportsFeed(api:api).load(time:Int(Date().timeIntervalSince1970))
            guard !Task.isCancelled,isSports else{return}
            sports.refresh(items,time:Int(Date().timeIntervalSince1970),guideMissing:missing)
        }catch {
            guard !Task.isCancelled,isSports else{return}
            sports.refresh([],time:Int(Date().timeIntervalSince1970))
            sports.failed=true
        }
    }
}

struct SportsPage:View {
    @ObservedObject var model:Catalog
    @Environment(\.scenePhase) private var phase
    private var board:SportsBoard {model.sports}
    private var refreshSelected:Bool {board.link == SportsApp.allCases.count}
    private var focused:Bool {model.side==nil}
    private var tint:Color {Color(red:0.46,green:0.94,blue:0.77)}
    private var active:Bool {phase == .active && model.sportPlayer==nil && !model.switching}
    private var empty:String {
        if board.loading {return "Checking your channel guide…"}
        if board.failed || board.all.isEmpty {return "No sports channels found. Check Plex Live TV and your Dispatcharr tuner."}
        if board.tab == .stars {return "Hold Select on any channel to save it here."}
        if board.guideMissing {return "Guide unavailable. Open Plex Live TV to browse channels or refresh the guide."}
        if board.tab == .stan {return "No Stan events listed in the next six hours. Open Stan Sport for its full schedule."}
        if board.tab == .now {return "No programmes listed now. Choose Plex Live TV to browse your channels."}
        return "No channels match this filter."
    }
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(alignment:.center) {
                Text("Sports").font(.system(size:58,weight:.bold))
                Spacer()
                if board.loading || board.guideMissing {Text(board.loading ? "Updating…":"Guide unavailable").font(.system(size:23)).foregroundStyle(.white.opacity(0.78)).padding(.trailing,16)}
                Text(Date(timeIntervalSince1970:Double(board.now)),style:.time)
                    .font(.system(size:29,weight:.semibold)).monospacedDigit().foregroundStyle(tint)
            }.frame(height:82).padding(.bottom,22)
            filters.padding(.bottom,36)
            HStack(alignment:.top,spacing:36){
                stations.frame(width:990)
                services.frame(width:376)
            }
            Spacer(minLength:8)
            HStack(spacing:44) {
                if board.area == .stations,let channel=board.station {
                    Label(board.guideMissing && !channel.available(board.now) ? "Guide unavailable":channel.action(board.now),systemImage:channel.available(board.now) ? "play.fill":"clock")
                    Label(board.stars.contains(channel.id) ? "Hold Select to remove":"Hold Select to save",systemImage:"star")
                }else if board.area == .links {
                    Label(refreshSelected ? "Select to refresh":"Select to open app",systemImage:refreshSelected ? "arrow.clockwise":"arrow.up.right")
                }else {
                    Label("Choose a filter",systemImage:"arrow.left.arrow.right")
                    Label(board.rows.isEmpty ? "Sports app":"Browse channels",systemImage:"arrow.down")
                }
                Label(board.area == .filters ? "Back to menu":"Back to filters",systemImage:"chevron.backward")
            }.font(.system(size:23,weight:.medium)).foregroundStyle(.white.opacity(0.74))
        }
        .padding(.leading,52).padding(.trailing,66).padding(.top,58).padding(.bottom,56)
        .frame(width:1520,height:1080,alignment:.topLeading)
        .background(RadialGradient(colors:[Color(red:0.04,green:0.23,blue:0.22),Color.ink],center:.topTrailing,startRadius:10,endRadius:1130))
        .task(id:"\(model.sportsRefresh)-\(active)"){
            guard active else{return}
            while !Task.isCancelled {
                await model.readSports()
                try? await Task.sleep(nanoseconds:60_000_000_000)
            }
        }
    }
    var filters:some View {
        HStack(spacing:12) {
            ForEach(SportGroup.allCases,id:\.self){tab in
                let selected=board.tab==tab
                let hot=focused && selected && board.area == .filters
                Text(tab.rawValue).font(.system(size:26,weight:.semibold)).lineLimit(1)
                    .padding(.horizontal,25).frame(height:62)
                    .background(hot ? Color.white:selected ? Color.amber.opacity(0.16):Color.white.opacity(0.08),in:Capsule())
                    .foregroundStyle(hot ? Color.ink:selected ? Color.amber:.white)
            }
        }
    }
    var stations:some View {
        let list=board.rows,start=max(0,min(board.index-2,list.count-5))
        return VStack(alignment:.leading,spacing:12){
            HStack(spacing:23) {
                Text("CHANNEL").frame(width:250,alignment:.leading)
                Text("NOW & NEXT")
                Spacer()
            }.padding(.horizontal,25).tracking(2)
                .font(.system(size:20,weight:.bold)).foregroundStyle(tint).frame(height:35)
            if list.isEmpty {
                VStack(spacing:27) {
                    Image(systemName:board.tab == .stars ? "star":"sportscourt").font(.system(size:63)).foregroundStyle(tint)
                    Text(empty).font(.system(size:29,weight:.medium)).multilineTextAlignment(.center).lineLimit(4).frame(width:660)
                }.frame(width:990,height:410).background(.white.opacity(0.055),in:RoundedRectangle(cornerRadius:24))
            }else{
                ForEach(start..<min(start+5,list.count),id:\.self){i in
                    station(list[i],hot:focused && board.area == .stations && board.index==i)
                }
            }
        }
    }
    func station(_ channel:SportChannel,hot:Bool)->some View {
        let current=channel.current(board.now),next=channel.next(board.now)
        let on=channel.available(board.now),event=on ? current:next
        let info=on ? (event?.interval ?? "Guide unavailable"):(event.map{"Starts "+$0.time($0.start)} ?? (board.guideMissing ? "Check guide":"No broadcast"))
        return HStack(spacing:23) {
            VStack(alignment:.leading,spacing:9) {
                HStack(spacing:6){
                    if board.stars.contains(channel.id) {Image(systemName:"star.fill").font(.system(size:18))}
                    Text(channel.label).font(.system(size:25,weight:.bold)).minimumScaleFactor(0.68).lineLimit(1)
                }
                Text(channel.channelInfo).font(.system(size:21,weight:.medium)).foregroundStyle(hot ? Color.ink.opacity(0.78):tint).lineLimit(1)
            }.frame(width:226,alignment:.leading)
            Rectangle().fill(hot ? Color.ink.opacity(0.14):.white.opacity(0.15)).frame(width:1,height:72)
            VStack(alignment:.leading,spacing:9) {
                HStack(spacing:10) {
                    if on && event?.live==true {
                        Text("LIVE").font(.system(size:17,weight:.heavy)).padding(.horizontal,9).padding(.vertical,4)
                            .background(Color(red:0.73,green:0.08,blue:0.13),in:RoundedRectangle(cornerRadius:5)).foregroundStyle(.white)
                    }
                    Text(event.map{ $0.live && on ? String($0.title.dropFirst($0.title.uppercased().hasPrefix("LIVE:") ? 5:6)).trimmingCharacters(in:.whitespaces):$0.title } ?? (on ? "Watch channel":board.guideMissing ? "Schedule unavailable":"Off air"))
                        .lineLimit(1).minimumScaleFactor(0.79).font(.system(size:28,weight:.bold))
                }
                Text(on ? info+(next.map{"   ·   Next  "+$0.title} ?? ""):info+"   ·   "+channel.offAirNote(board.now,guideMissing:board.guideMissing))
                    .lineLimit(1).font(.system(size:22)).opacity(0.78)
            }
            Spacer(minLength:0)
            Image(systemName:on ? "play.fill":"clock").font(.system(size:23,weight:.bold)).foregroundStyle(hot ? Color.ink:tint)
        }.padding(.horizontal,25).frame(height:123)
        .background(hot ? Color.white:Color.white.opacity(0.08),in:RoundedRectangle(cornerRadius:18))
        .foregroundStyle(hot ? Color.ink:.white)
    }
    var services:some View {
        VStack(alignment:.leading,spacing:12) {
            Text("SPORTS APP").tracking(2).font(.system(size:21,weight:.bold)).foregroundStyle(tint).frame(height:35)
            ForEach(SportsApp.allCases){app in
                let hot=focused && board.area == .links && board.link==app.id
                VStack(alignment:.leading,spacing:12){
                    HStack{
                        Image(systemName:"figure.soccer").font(.system(size:34,weight:.medium))
                        Spacer()
                        Image(systemName:"arrow.up.right").font(.system(size:25,weight:.semibold))
                    }.padding(.bottom,12)
                    Text(app.title).font(.system(size:36,weight:.bold))
                    Text("Open sport in Stan").font(.system(size:23,weight:.medium)).opacity(0.86)
                }.padding(.horizontal,26).frame(width:376,height:191,alignment:.leading)
                .background(hot ? Color.white:Color(red:0.08,green:0.26,blue:0.53),in:RoundedRectangle(cornerRadius:20))
                .foregroundStyle(hot ? Color.ink:.white)
            }
            Text("Watch your Plex Live TV channels in Luma. Stan Sport opens in Stan.")
                .font(.system(size:23)).lineSpacing(4).fixedSize(horizontal:false,vertical:true).foregroundStyle(.white.opacity(0.78)).padding(.vertical,12)
            let hot=focused && board.area == .links && refreshSelected
            Label("Refresh guide",systemImage:"arrow.clockwise").font(.system(size:25,weight:.semibold))
                .frame(width:376,height:68)
                .background(hot ? Color.white:.white.opacity(0.09),in:RoundedRectangle(cornerRadius:16))
                .foregroundStyle(hot ? Color.ink:.white)
            if let note=model.feedback {
                Text(note).font(.system(size:24,weight:.semibold))
                    .multilineTextAlignment(.center).lineLimit(3)
                    .padding(.horizontal,14).padding(.vertical,16).frame(width:376)
                    .background(Color.ink,in:RoundedRectangle(cornerRadius:16))
                    .overlay(RoundedRectangle(cornerRadius:16).stroke(Color.amber,lineWidth:2))
                    .padding(.top,14)
            }
        }
    }
}

struct SportScan:View {
    let provider:SportsApp
    var body:some View {
        ZStack {
            Color.black.opacity(0.86)
            VStack(spacing:26){
                Text(provider.title).font(.system(size:48,weight:.bold))
                Text("This Apple TV couldn’t open the link. Scan to view it on your phone.").font(.system(size:28))
                if let qr=WatchView.code(provider.web) {
                    Image(uiImage:qr).interpolation(.none).resizable().frame(width:348,height:348)
                        .padding(32).background(.white,in:RoundedRectangle(cornerRadius:18))
                }
                Text("Press Back to return to Sports").font(.system(size:24,weight:.semibold)).foregroundStyle(Color.amber)
            }
        }
    }
}
