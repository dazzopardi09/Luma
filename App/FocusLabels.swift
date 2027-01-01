import Foundation

// The Siri Remote drives one focus surface. Read its active choice and the
// context needed to act on it, without reading every sibling button.
enum FocusLabels {
    private static func phrase(_ parts:[String])->String {
        parts.filter{!$0.isEmpty}.joined(separator:", ")
    }

    static func menu(_ menu:SheetMenu)->String {
        guard menu.items.indices.contains(menu.cursor) else{return menu.title}
        let entry=menu.items[menu.cursor]
        if let group=menu.currentGroup {
            if menu.onGroups {
                return phrase([menu.title,group.name,"Group","Press Right for settings"])
            }
            let position="\(menu.cursor-group.rows.lowerBound+1) of \(group.rows.count)"
            return phrase([menu.title,group.name,entry.name,entry.value ?? "",position])
        }
        let hint=menu.isIndex ? menu.indexTitles[menu.cursor]:menu.isPosters ? menu.titles[menu.cursor].summary:""
        let state=entry.icon=="checkmark" && entry.name != "Done" ? "Selected":""
        let position=menu.items.count>1 ? "\(menu.cursor+1) of \(menu.items.count)":""
        return phrase([menu.title,entry.name,state,hint,position,menu.note ?? ""])
    }

    static func about(_ content:Synopsis)->String {
        let position=content.pages.count>1 ? "Page \(content.index+1) of \(content.pages.count)":""
        return phrase([content.title,content.original,position,content.pages[content.index],content.source])
    }

    static func card(_ visible:Title)->String {
        // Only accept the caller's spoiler-filtered title. Never inspect the
        // original raw title to reconstruct hidden episode information.
        if visible.type=="episode" {
            return phrase([visible.series,visible.badge,visible.name])
        }
        return phrase([visible.display,visible.year])
    }

    static func control(_ choices:[String],selected:Int)->String {
        guard choices.indices.contains(selected) else{return "Playback controls"}
        return phrase([choices[selected],"\(selected+1) of \(choices.count)"])
    }

    static func setting(_ scene:SceneDetail,_ index:Int)->(name:String,value:String) {
        let tracks=scene.file?.streams ?? []
        switch index {
        case 0:return ("Audio",scene.audio?.menuLabel(in:tracks) ?? "Automatic · Original language preferred")
        case 1:return ("Subtitles",(scene.automaticSubtitles ? "Auto · ":"")+(scene.subtitle?.menuLabel(in:tracks) ?? "Off"))
        default:return ("About",scene.title.info.director.isEmpty ? "Full synopsis and cast":"Directed by "+scene.title.info.director)
        }
    }
}
