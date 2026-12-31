import SwiftUI
import UIKit

// SwiftUI supplies single steps and trackpad swipes. Monitor physical holds
// separately since onMoveCommand doesn't carry a release event.
@MainActor final class RemoteHold: NSObject, ObservableObject, UIGestureRecognizerDelegate {
    private weak var window:UIWindow?
    private var recognizers=[UILongPressGestureRecognizer]()
    private var repeating:Task<Void,Never>?
    private var active:UILongPressGestureRecognizer?
    private var pan:UIPanGestureRecognizer?
    private var selectGesture:UILongPressGestureRecognizer?
    var options:(()->Void)?
    private var suppressed=false
    private var until=0.0
    var canSelect:Bool {!suppressed && ProcessInfo.processInfo.systemUptime>=until}
    @objc private func heldSelect(_ gesture:UILongPressGestureRecognizer){
        if gesture.state == .began,let action=options {
            suppressed=true
            action()
        }else if suppressed && [.cancelled,.ended,.failed].contains(gesture.state){
            suppressed=false;until=ProcessInfo.processInfo.systemUptime+0.17
        }
    }
    private var dragging=false
    var slide:((Double,Double,Double)->Void)?
    private var ignoreUntil=0.0
    private let arrows:[(UIPress.PressType,Direction)]=[(.leftArrow,.left),(.rightArrow,.right),(.upArrow,.up),(.downArrow,.down)]
    var step:((Direction,Int)->Void)?
    var holdEnded:((Direction,Bool)->Void)?
    var singleAllowed:Bool {!dragging && active==nil && ProcessInfo.processInfo.systemUptime>=ignoreUntil}
    func attach(_ target:UIWindow?) {
        guard target !== window else{return}
        stop()
        for g in recognizers {window?.removeGestureRecognizer(g)}
        if let pan {window?.removeGestureRecognizer(pan)}
        if let selectGesture {window?.removeGestureRecognizer(selectGesture)}
        selectGesture=nil;suppressed=false
        window=target;recognizers=[];pan=nil;dragging=false
        guard let target else{return}
        do {
            let pick=UILongPressGestureRecognizer(target:self,action:#selector(heldSelect(_:)))
            pick.allowedTouchTypes=[];pick.allowedPressTypes=[NSNumber(value:UIPress.PressType.select.rawValue)]
            pick.minimumPressDuration=0.48;pick.cancelsTouchesInView=false
            pick.delaysTouchesBegan=false;pick.delaysTouchesEnded=false;pick.delegate=self
            target.addGestureRecognizer(pick);selectGesture=pick
        }
        let drag=UIPanGestureRecognizer(target:self,action:#selector(dragged(_:)))
        drag.allowedTouchTypes=[NSNumber(value:UITouch.TouchType.indirect.rawValue)]
        drag.allowedPressTypes=[];drag.cancelsTouchesInView=false;drag.delegate=self
        pan=drag;target.addGestureRecognizer(drag)
        for (kind,_) in arrows {
            let g=UILongPressGestureRecognizer(target:self,action:#selector(hold(_:)))
            g.allowedTouchTypes=[];g.allowedPressTypes=[NSNumber(value:kind.rawValue)]
            let seeking=holdEnded != nil && (kind == .leftArrow || kind == .rightArrow)
            g.minimumPressDuration=seeking ? SeekGesture.holdThreshold:0.32
            g.cancelsTouchesInView=false
            g.delaysTouchesBegan=false;g.delaysTouchesEnded=false;g.delegate=self
            recognizers.append(g);target.addGestureRecognizer(g)
        }
    }
    func gestureRecognizer(_ gestureRecognizer:UIGestureRecognizer,shouldRecognizeSimultaneouslyWith otherGestureRecognizer:UIGestureRecognizer)->Bool {true}
    func gestureRecognizerShouldBegin(_ gestureRecognizer:UIGestureRecognizer)->Bool {
        if gestureRecognizer===selectGesture {return options != nil}
        guard let pan,gestureRecognizer===pan else{return true}
        let v=pan.velocity(in:window)
        return slide != nil && active==nil && abs(v.x)>abs(v.y)
    }
    @objc private func dragged(_ g:UIPanGestureRecognizer) {
        guard let window else{return}
        switch g.state {
        case .began,.changed,.ended:
            dragging=g.state != .ended
            let dx=g.translation(in:window).x
            let v=g.velocity(in:window).x
            g.setTranslation(.zero,in:window)
            ignoreUntil=ProcessInfo.processInfo.systemUptime+0.16
            let width=window.bounds.width
            if let speed=ScrubSample.velocity(points:dx,velocity:v,width:width) {
                slide?(dx,speed,width)
            }
        default:dragging=false
        }
    }
    func stop() {
        repeating?.cancel();repeating=nil
        if active != nil {ignoreUntil=ProcessInfo.processInfo.systemUptime+0.09}
        active=nil
    }
    @objc private func hold(_ g:UILongPressGestureRecognizer) {
        guard let i=recognizers.firstIndex(of:g) else{return}
        if g.state == .began {
            guard !dragging else{return}
            stop();active=g
            let direction=arrows[i].1
            repeating=Task { [weak self,weak g] in
                for count in 1...240 {
                    guard !Task.isCancelled,let g, g.state == .began || g.state == .changed,
                          self?.active === g, UIApplication.shared.applicationState == .active else{return}
                    self?.step?(direction,count)
                    do {try await Task.sleep(nanoseconds:count<5 ? 160_000_000:125_000_000)} catch{return}
                }
            }
        } else if g===active && g.state != .changed {
            let cancelled=g.state != .ended
            stop()
            holdEnded?(arrows[i].1,cancelled)
        }
    }
}
struct HoldAttachment:UIViewRepresentable {
    let handler:RemoteHold,enabled:Bool,step:(Direction,Int)->Void
    let slide:((Double,Double,Double)->Void)?
    var options:(()->Void)?=nil
    var holdEnded:((Direction,Bool)->Void)?=nil
    final class Anchor:UIView {
        weak var handler:RemoteHold?
        var enabled=false
        override func didMoveToWindow() {
            super.didMoveToWindow()
            handler?.attach(enabled ? window:nil)
        }
    }
    func makeUIView(context:Context)->Anchor {
        let v=Anchor();v.isUserInteractionEnabled=false;handler.options=options;handler.holdEnded=holdEnded;v.handler=handler;return v
    }
    func updateUIView(_ v:Anchor,context:Context){
        v.enabled=enabled;handler.step=step;handler.slide=slide;handler.options=options;handler.holdEnded=holdEnded
        handler.attach(enabled ? v.window:nil)
    }
    static func dismantleUIView(_ v:Anchor,coordinator:()) {
        v.handler?.attach(nil);v.handler?.step=nil;v.handler?.slide=nil;v.handler?.options=nil;v.handler?.holdEnded=nil;v.handler=nil
    }
}
