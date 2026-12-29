import SwiftUI

struct SidebarEditorView:View {
    let editor:SidebarEditor
    private var accent:Color {editor.moving || editor.confirming ? .amber:.white}

    var body:some View {
        ZStack {
            Color.black.opacity(0.74)
            HStack(alignment:.top,spacing:74) {
                VStack(alignment:.leading,spacing:0) {
                    Brand()
                    Text("Edit sidebar").font(.system(size:58,weight:.bold)).padding(.top,42)
                    Text("Changes apply to this profile on this Apple TV.")
                        .font(.system(size:26)).foregroundStyle(.white.opacity(0.72))
                        .fixedSize(horizontal:false,vertical:true).padding(.top,12)
                    Spacer()
                    instructions
                    Spacer()
                    Text("Home stays visible.\nSettings stays at the bottom.")
                        .font(.system(size:24,weight:.medium)).lineSpacing(5)
                        .foregroundStyle(.white.opacity(0.68))
                }.frame(width:465,alignment:.leading).padding(.vertical,10)
                VStack(spacing:10) {
                    ForEach(Array(editor.rows.enumerated()),id:\.element.id) { i,item in
                        row(item,at:i)
                    }
                    Divider().background(.white.opacity(0.25)).padding(.vertical,10)
                    resetButton
                }.frame(width:702,alignment:.leading)
            }
            .fixedSize(horizontal:false,vertical:true)
            .padding(.horizontal,64).padding(.vertical,52)
            .background(Color.ink,in:RoundedRectangle(cornerRadius:36))
            .overlay(RoundedRectangle(cornerRadius:36).strokeBorder(.white.opacity(0.16),lineWidth:1))
        }.frame(width:1920,height:1080).foregroundStyle(.white)
    }
    @ViewBuilder private var instructions:some View {
        VStack(alignment:.leading,spacing:21) {
            if editor.confirming {
                hint("circle.circle","Select again to reset")
                hint("chevron.backward","Back to cancel")
            } else if editor.moving {
                hint("arrow.up.arrow.down","Move up or down")
                hint("circle.circle","Select to place")
                hint("chevron.backward","Back to cancel move")
            } else {
                hint("circle.circle",editor.selected==nil ? "Select to reset":"Select to move")
                if editor.canHide {
                    hint("playpause.fill",editor.selectionHidden ? "Play/Pause to show":"Play/Pause to hide")
                }
                hint("chevron.backward","Back to save and close")
            }
        }
    }
    private func hint(_ icon:String,_ label:String)->some View {
        HStack(spacing:17) {
            Image(systemName:icon).frame(width:42).foregroundStyle(Color.amber)
            Text(label).lineLimit(1).minimumScaleFactor(0.85)
        }.font(.system(size:29,weight:.semibold))
    }
    private func row(_ item:SidebarItem,at index:Int)->some View {
        let focused=editor.cursor==index
        let hidden=editor.hidden.contains(item.id)
        let picked=editor.moving && focused
        return HStack(spacing:18) {
            Image(systemName:picked ? "arrow.up.arrow.down":item.icon).frame(width:40)
            Text(item.label).fontWeight(.semibold)
            Spacer()
            if picked {
                Text("Moving").font(.system(size:23,weight:.semibold))
            } else if hidden {
                Label("Hidden",systemImage:"eye.slash").font(.system(size:23,weight:.medium))
            } else {
                Image(systemName:"line.3.horizontal").opacity(0.65)
            }
        }.font(.system(size:29,weight:.medium))
        .padding(.horizontal,25).frame(height:68)
        .foregroundStyle(focused ? Color.ink:Color.white.opacity(hidden ? 0.60:0.95))
        .background(focused ? accent:Color.white.opacity(0.075),in:RoundedRectangle(cornerRadius:16))
    }
    private var resetButton:some View {
        let focused=editor.selected==nil
        return Label(editor.confirming ? "Select again to restore defaults":"Restore defaults",systemImage:"arrow.counterclockwise")
            .font(.system(size:27,weight:.semibold)).padding(.horizontal,27)
            .frame(maxWidth:.infinity,minHeight:68,alignment:.leading)
            .foregroundStyle(focused ? Color.ink:.white.opacity(0.85))
            .background(focused ? accent:.clear,in:RoundedRectangle(cornerRadius:16))
    }
}
