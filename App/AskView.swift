import SwiftUI
import UIKit

// The surrounding RemoteSurface owns directional input, including HDMI remotes.
// Only an explicit request for free text presents a native tvOS text field.
struct AskView:View {
    let flow:AskJourney
    let api:PlexAPI
    let services:[Service]

    private var help:String {
        let q=flow.request
        switch flow.step {
        case .mood:return "Choose a mood or use your own words."
        case .source:return "Streaming uses Plex Discover highlights and Australian availability. Choose services in Streaming."
        case .time:return [q.mood.rawValue,q.typeLabel,q.source].joined(separator:"   ·   ")
        case .seen:return [q.mood.rawValue,q.typeLabel,q.timeLabel,q.source].joined(separator:"   ·   ")
        case .results:return flow.summary
        }
    }
    private var foot:String {
        if flow.step == .results && !flow.answer.note.isEmpty {return flow.answer.note}
        if flow.step == .results {
            if flow.answer.titles.isEmpty {return "Press OK to change your choices."}
            return "OK for details    ·    Right for options"+(flow.fromHome ? "    ·    Back to Home":"    ·    Back to change your choices")
        }
        if flow.step == .time {return "Time is per episode for a series. Select a format again to include both."}
        if flow.step == .seen || flow.request.service != nil {
            return "Based on Plex, linked Trakt history and what you’ve marked in Luma."
        }
        return "Use the arrows to move, OK to choose and Back to change a choice."
    }
    var body:some View {
        ZStack {
            Color.ink
            RadialGradient(colors:[Color(red:0.10,green:0.22,blue:0.25),.ink],
                           center:.topTrailing,startRadius:10,endRadius:1430)
            VStack(alignment:.leading,spacing:0) {
                HStack(spacing:19) {
                    Image(systemName:"sparkles")
                    Text("ASK LUMA").tracking(5)
                    Spacer()
                    if flow.step != .source {
                        Image(systemName:flow.request.service==nil ? "play.rectangle":"tv")
                        Text(flow.request.source)
                    }
                }.foregroundStyle(Color.amber).font(.system(size:27,weight:.bold)).frame(height:46)
                Text(flow.heading).font(.system(size:61,weight:.bold)).lineLimit(1)
                    .minimumScaleFactor(0.78).padding(.top,32)
                Text(help).font(.system(size:29,weight:.medium)).foregroundStyle(.white.opacity(0.78))
                    .lineLimit(2).frame(height:78,alignment:.topLeading).padding(.top,12)
                if flow.step == .results {results}
                else {choices}
                Spacer(minLength:12)
                Text(foot).font(.system(size:24,weight:.medium)).foregroundStyle(.white.opacity(0.72)).lineLimit(2)
            }.frame(width:1540,height:884,alignment:.topLeading)
        }.frame(width:1920,height:1080)
    }
    private var choices:some View {
        let items=flow.options(services)
        let cols=Array(repeating:GridItem(.flexible(),spacing:24),count:flow.step == .seen ? 1:2)
        return LazyVGrid(columns:cols,spacing:14) {
            ForEach(items.indices,id:\.self){i in
                let hot=flow.cursor==i
                HStack(spacing:20) {
                    if flow.step == .mood && i>=AskJourney.describe {
                        Image(systemName:i==AskJourney.describe ? "keyboard":"rectangle.stack")
                    }
                    if flow.step == .time && i>=AskJourney.lengths.count {
                        Image(systemName:flow.request.kind==(i==AskJourney.lengths.count ? "movie":"show") ? "checkmark.circle.fill":"circle")
                    }
                    Text(items[i]).font(.system(size:32,weight:.semibold)).lineLimit(1)
                    Spacer()
                    if hot && !(flow.step == .time && i>=AskJourney.lengths.count) {Image(systemName:"chevron.right").font(.system(size:24,weight:.bold))}
                }.padding(.horizontal,32).frame(height:82)
                    .foregroundStyle(hot ? Color.ink:Color.white)
                    .background(hot ? Color.white:Color.white.opacity(0.09),in:RoundedRectangle(cornerRadius:18))
            }
        }
    }
    private var results:some View {
        let rows=flow.visible
        let first=flow.firstVisible
        return HStack(alignment:.top,spacing:52) {
            if let item=flow.selected {
                Artwork(api:api,key:item.libraryPoster,online:item.online)
                    .frame(width:378,height:567).clipShape(RoundedRectangle(cornerRadius:22))
                    .overlay(RoundedRectangle(cornerRadius:22).strokeBorder(.white.opacity(0.15)))
            }
            VStack(alignment:.leading,spacing:11) {
                if rows.isEmpty {
                    Text("Try a different mood, a longer time or another source.")
                        .font(.system(size:34,weight:.medium)).padding(.vertical,30)
                    Text("Change my choices").font(.system(size:27,weight:.semibold)).padding(.horizontal,27)
                        .frame(height:60).foregroundStyle(Color.ink).background(Color.white,in:Capsule())
                }
                ForEach(rows.indices,id:\.self){i in
                    resultRow(rows[i],hot:flow.cursor==first+i)
                }
            }.frame(maxWidth:.infinity,alignment:.leading)
            if flow.answer.titles.count>AskJourney.window {
                let scale=567.0/CGFloat(flow.answer.titles.count)
                ZStack(alignment:.top) {
                    Capsule().fill(Color.white.opacity(0.13)).frame(width:6,height:567)
                    Capsule().fill(Color.amber).frame(width:6,height:scale*CGFloat(rows.count))
                        .offset(y:scale*CGFloat(first))
                }
            }
        }
    }
    private func resultRow(_ row:Title,hot:Bool)->some View {
        HStack(spacing:16) {
            VStack(alignment:.leading,spacing:3) {
                Text(AskJourney.label(row)).font(.system(size:31,weight:.bold))
                    .lineLimit(1).minimumScaleFactor(0.78)
                HStack(spacing:19) {
                    Text(details(row)).foregroundStyle(hot ? Color.ink.opacity(0.82):Color.white.opacity(0.78))
                        .layoutPriority(1)
                    Text(row.pickReason).foregroundStyle(hot ? Color.ink:Color.amber)
                }.font(.system(size:23,weight:.medium)).lineLimit(1)
            }
            Spacer(minLength:0)
            if hot {
                Label("Options",systemImage:"ellipsis.circle").font(.system(size:23,weight:.semibold))
                    .fixedSize()
                Image(systemName:"chevron.right").font(.system(size:21,weight:.bold))
            }
        }.padding(.horizontal,26).frame(height:85)
            .foregroundStyle(hot ? Color.ink:Color.white)
            .background(hot ? Color.white:Color.white.opacity(0.09),in:RoundedRectangle(cornerRadius:17))
    }

    private func details(_ row:Title)->String {
        let series=row.type=="show"
        let length=row.duration>0 ? "\(Int(row.duration/60)) min"+(series ? " per episode":""):""
        return [series ? "Series":"Film",row.year,length].filter{!$0.isEmpty}.joined(separator:"   ·   ")
    }
}

struct AskField:View {
    @Environment(\.dismiss) var dismiss
    @State var words:String
    let source:Service?
    let services:[Service]
    let submit:(AskRequest,String)->Void
    @FocusState private var focused:Bool
    private var parsed:Result<AskRequest,Error> {Result{try AskRequest.parse(words,source:source,services:services)}}
    var body:some View {
        ZStack {
            Color.ink.ignoresSafeArea()
            VStack(alignment:.leading,spacing:32) {
                Brand()
                Text("Ask Luma").font(.system(size:56,weight:.bold))
                Text("Try “a funny film under 90 minutes” or “a thriller under two hours”.")
                TextField("Describe what you feel like watching",text:$words).focused($focused)
                    .onSubmit{if let query=try? parsed.get(){submit(query,words)}}
                if case let .success(query)=parsed {
                    Text(query.summary).foregroundStyle(Color.amber).lineLimit(2)
                }else if !words.isEmpty,case let .failure(error)=parsed {
                    Text((error as? AskRequest.Problem)?.message ?? "Try a different request.").foregroundStyle(Color.amber)
                }
                HStack(spacing:34) {
                    Button("Find picks"){if let query=try? parsed.get(){submit(query,words)}}
                        .disabled((try? parsed.get())==nil)
                    Button("Cancel"){dismiss()}
                }
                Text("You can also use the Apple TV Keyboard notification on your iPhone. Luma matches your words on this Apple TV.")
                    .font(.system(size:25)).foregroundStyle(.secondary).lineSpacing(4)
            }.frame(width:1230)
        }.onAppear{focused=true}
    }
}

// Keep the system text field in SwiftUI's focus graph, outside the Home
// button. A focused field is a dictation target even with the keyboard shut.
struct HomeVoiceControl:View {
    @ObservedObject var model:Catalog
    let picker:HomePicker
    @FocusState private var focused:Bool
    @Namespace private var scope
    @StateObject private var confirm=VoiceController()
    var body:some View {
        TextField("Hold Siri and speak, or press Up again to type",text:Binding(
            get:{model.homePicker?.words ?? ""},set:model.updateHomeWords))
            .font(.system(size:30,weight:.medium))
            .autocorrectionDisabled()
            .submitLabel(.done)
            .accessibilityLabel("Ask Luma. Hold Siri to dictate or press Up to type.")
            .accessibilityHint((picker.hasWords ? picker.preview(model.preferred):(picker.mood?.rawValue ?? "Home options"))+". "+picker.hint)
            .focused($focused)
            .prefersDefaultFocus(true,in:scope)
            .onMoveCommand { direction in
                guard model.homeInputActive,focused else{return}
                switch direction {
                case .up:confirm.edit()
                case .down:model.move(.down)
                case .left:model.move(.left)
                case .right:model.move(.right)
                default:break
                }
            }
            .onExitCommand {if model.homeInputActive {model.back()}}
            .onPlayPauseCommand {}
            .background(VoiceAttachment(handler:confirm,model:model,words:picker.words,focused:focused))
            .focusScope(scope)
            .onAppear{focused=true}
    }
}

// OK normally opens the keyboard. Reserve it for the existing one-click
// Home shortcut, and leave all presses in the keyboard itself to tvOS.
@MainActor final class VoiceController:NSObject,ObservableObject,UIGestureRecognizerDelegate {
    weak var model:Catalog?
    private weak var window:UIWindow?
    private var tap:UITapGestureRecognizer?
    var rendered=""
    var focused=false
    private var field:UITextField? {
        guard let window else{return nil}
        return UIFocusSystem.focusSystem(for:window)?.focusedItem as? UITextField
    }
    func edit(){field?.becomeFirstResponder()}
    func attach(_ target:UIWindow?) {
        guard window !== target else{return}
        if let tap {window?.removeGestureRecognizer(tap)}
        window=target;tap=nil
        guard let target else{return}
        let select=UITapGestureRecognizer(target:self,action:#selector(selected(_:)))
        select.allowedTouchTypes=[]
        select.allowedPressTypes=[NSNumber(value:UIPress.PressType.select.rawValue)]
        select.delegate=self;select.cancelsTouchesInView=true;select.delaysTouchesBegan=true
        target.addGestureRecognizer(select);tap=select
    }
    private var canConfirm:Bool {
        guard model?.homeInputActive==true,focused,let field else{return false}
        return field.window===window && !field.isEditing && field.markedTextRange==nil
    }
    func gestureRecognizer(_ gestureRecognizer:UIGestureRecognizer,shouldReceive press:UIPress)->Bool {
        canConfirm
    }
    func gestureRecognizerShouldBegin(_ gestureRecognizer:UIGestureRecognizer)->Bool {canConfirm}
    func gestureRecognizer(_ gestureRecognizer:UIGestureRecognizer,shouldBeRequiredToFailBy other:UIGestureRecognizer)->Bool {
        other.view === field && other.allowedPressTypes.contains(NSNumber(value:UIPress.PressType.select.rawValue))
    }
    @objc private func selected(_ gesture:UITapGestureRecognizer){
        guard gesture.state == .ended,canConfirm,let model,let field,
              (field.text ?? "")==rendered,model.homePicker?.words==rendered else{return}
        model.select()
    }
}

private struct VoiceAttachment:UIViewRepresentable {
    let handler:VoiceController
    let model:Catalog
    let words:String
    let focused:Bool
    final class Anchor:UIView {
        weak var handler:VoiceController?
        override func didMoveToWindow(){
            super.didMoveToWindow();handler?.attach(window)
        }
    }
    func makeUIView(context:Context)->Anchor {
        let v=Anchor();v.isUserInteractionEnabled=false;v.handler=handler;return v
    }
    func updateUIView(_ v:Anchor,context:Context){
        handler.model=model;handler.focused=focused;handler.rendered=words;handler.attach(v.window)
    }
    static func dismantleUIView(_ v:Anchor,coordinator:()){
        v.handler?.attach(nil);v.handler?.model=nil;v.handler=nil
    }
}
