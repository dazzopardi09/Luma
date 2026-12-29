import SwiftUI
import UIKit

struct RepairPreview:View {
    let api:PlexAPI,item:Title,option:RepairOption
    static func decode(_ bytes:Data)->CGImage? {
        guard bytes.count<=16_000_000,let image=CGImageSourceCreateWithData(bytes as CFData,nil) else{return nil}
        return CGImageSourceCreateThumbnailAtIndex(image,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceThumbnailMaxPixelSize:880,kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary)
    }
    @State private var loaded:(String,UIImage)?
    @State private var failed=false
    var body:some View {
        GeometryReader{box in
            ZStack {
                Color.white.opacity(0.065)
                if let loaded,loaded.0==option.id {
                    Image(uiImage:loaded.1).resizable().scaledToFit()
                }else if failed || option.preview.isEmpty {
                    VStack(spacing:14){
                        Image(systemName:"photo").font(.system(size:49))
                        Text("No preview").font(.system(size:24,weight:.medium))
                    }.foregroundStyle(.white.opacity(0.68))
                }else{ProgressView()}
            }.frame(width:box.size.width,height:box.size.height)
        }.task(id:option.id){
            failed=false
            guard !option.preview.isEmpty else{return}
            guard let bytes=try? await LibraryRepair(api:api).preview(option,for:item),!Task.isCancelled,
                  let small=Self.decode(bytes)
            else{if !Task.isCancelled {failed=true};return}
            loaded=(option.id,UIImage(cgImage:small))
        }
    }
}

struct RepairView:View {
    let menu:RepairMenu,api:PlexAPI
    var body:some View{
        ZStack{
            Color.black.opacity(0.94)
            LinearGradient(colors:[Color.ink,Color(red:0.095,green:0.115,blue:0.17)],startPoint:.bottomLeading,endPoint:.topTrailing)
            if menu.confirming,let option=menu.option {
                confirmation(option)
            }else {
                VStack(alignment:.leading,spacing:0){
                    HStack{
                        Brand()
                        Spacer()
                        if !menu.options.isEmpty {
                            Text(menu.search ? "\(menu.options.count) results":"\(menu.cursor+1) / \(menu.options.count)")
                                .font(.system(size:26,weight:.semibold)).monospacedDigit().foregroundStyle(Color.amber)
                        }
                    }.padding(.bottom,40)
                    Text(menu.kind.rawValue).font(.system(size:57,weight:.bold)).padding(.bottom,10)
                    Text(menu.kind == .match ? "Results for “"+menu.query+"”  ·  "+movie:movie)
                        .font(.system(size:29,weight:.medium)).foregroundStyle(.white.opacity(0.78)).lineLimit(1)
                    if menu.options.isEmpty {
                        VStack(spacing:26) {
                            Image(systemName:menu.kind == .poster ? "photo":"magnifyingglass").font(.system(size:65,weight:.medium))
                            Text(menu.kind == .poster ? "No posters available for this title.":"No matches found. Try another title.")
                                .font(.system(size:33,weight:.medium))
                        }.frame(width:1680,height:486)
                    }else{choices.padding(.top,42)}
                    if menu.kind == .match {
                        if let choice=menu.option,!choice.description.isEmpty {
                            Text(choice.description).font(.system(size:28)).foregroundStyle(.white.opacity(0.85)).lineLimit(2).lineSpacing(4).frame(height:77,alignment:.topLeading)
                        }
                        Spacer(minLength:14)
                        HStack(spacing:30){
                            Label("Search another title",systemImage:"magnifyingglass").font(.system(size:26,weight:.semibold))
                                .padding(.horizontal,24).frame(height:62)
                                .foregroundStyle(menu.search ? Color.ink:Color.white)
                                .background(menu.search ? .white:Color.white.opacity(0.11),in:Capsule())
                            Text(menu.search ? "Select to edit the search":"Down to edit the search").font(.system(size:24)).opacity(0.74)
                        }
                    }else{
                        Spacer(minLength:14)
                        Text(menu.options.isEmpty ? "Press Back to return.":"Choose a poster to preview the change. Back keeps your current artwork.")
                            .font(.system(size:27,weight:.medium)).foregroundStyle(.white.opacity(0.76))
                    }
                }.frame(width:1680,height:930,alignment:.topLeading)
            }
        }.frame(width:1920,height:1080)
    }
    var movie:String {menu.item.name+(menu.item.year.isEmpty ? "":" ("+menu.item.year+")")}
    var choices:some View {
        let start=max(0,min(menu.visibleCursor-2,menu.options.count-5))
        return HStack(alignment:.top,spacing:30){
            ForEach(Array(menu.options.dropFirst(start).prefix(5))){option in
                let hot=menu.option?.id==option.id
                VStack(alignment:.leading,spacing:17){
                    RepairPreview(api:api,item:menu.item,option:option)
                        .frame(width:312,height:462)
                        .clipShape(RoundedRectangle(cornerRadius:17))
                        .overlay(alignment:.topLeading){
                            if option.selected {
                                Label("Current",systemImage:"checkmark.circle.fill").font(.system(size:21,weight:.bold))
                                    .foregroundStyle(Color.ink).padding(.horizontal,14).padding(.vertical,8)
                                    .background(Color.amber,in:Capsule()).padding(12)
                            }
                        }
                        .overlay(RoundedRectangle(cornerRadius:17).stroke(hot ? Color.white:.white.opacity(0.12),lineWidth:hot ? 6:1))
                    Text(option.label).font(.system(size:26,weight:hot ? .bold:.medium)).foregroundStyle(hot ? Color.amber:.white)
                        .lineLimit(1).minimumScaleFactor(0.78)
                }.frame(width:312,alignment:.leading)
            }
        }.padding(.bottom,21)
    }
    func confirmation(_ option:RepairOption)->some View {
        HStack(spacing:90){
            RepairPreview(api:api,item:menu.item,option:option).frame(width:450,height:675)
                .clipShape(RoundedRectangle(cornerRadius:23))
            VStack(alignment:.leading,spacing:28) {
                Text("PLEX LIBRARY").font(.system(size:24,weight:.bold)).tracking(3).foregroundStyle(Color.amber)
                Text(menu.kind == .match ? "Change this match?":"Use this poster?").font(.system(size:55,weight:.bold))
                Text(menu.kind == .match ? movie+"  →  "+option.label:movie).font(.system(size:34,weight:.semibold)).lineLimit(3)
                Text(menu.kind == .match ? "Plex will update the title, details and unlocked artwork for everyone on this server. The video file stays the same.":"This changes the artwork for everyone on this Plex server. The video file stays the same.")
                    .font(.system(size:29)).lineSpacing(7).foregroundStyle(.white.opacity(0.82))
                HStack(spacing:20){
                    button("Cancel",hot:!menu.apply)
                    button(menu.kind == .match ? "Update Match":"Use Poster",hot:menu.apply)
                }.padding(.top,20)
            }.frame(width:824,alignment:.leading)
        }
    }
    func button(_ label:String,hot:Bool)->some View {
        Text(label).font(.system(size:29,weight:.semibold)).padding(.horizontal,34).frame(height:78)
            .foregroundStyle(hot ? Color.ink:Color.white).background(hot ? .white:Color.white.opacity(0.11),in:Capsule())
    }
}
