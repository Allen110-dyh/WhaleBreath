import Foundation

/// Lead with one item per topic. More coverage and read stories stay accessible.
struct NewsSelection {
    struct Item:Identifiable {
        var id:String { story.id }
        let channel:BriefChannel
        let story:StoredStory
        var label:String {
            switch channel.id {
            case "ai":return "AI"
            case "finance":return "财经"
            case "technology":return "科技"
            case "science":return "科研"
            case "business":return "商业"
            case "world":return "国际"
            default:return String(channel.title.prefix(4))
            }
        }
    }
    let highlights:[Item]
    let additional:[Item]
    let read:[Item]
    static func featured(_ sections:[BriefSection])->[Item] {
        NewsSelection(sections:sections,readIDs:[]).highlights
    }
    init(sections:[BriefSection],readIDs:Set<String>) {
        var known=Set<String>()
        let buckets=sections.map{group in
            group.stories.filter{known.insert($0.id).inserted}.map{Item(channel:group.channel,story:$0)}
        }
        let fresh=buckets.map{$0.filter{!readIDs.contains($0.story.id)}}
        let items=fresh.flatMap{$0}
        var first=Array(fresh.compactMap(\.first).prefix(3))
        for item in items where first.count<3 && !first.contains(where:{$0.id==item.id}) {first.append(item)}
        let selected=Set(first.map(\.id))
        highlights=first;additional=items.filter{!selected.contains($0.id)}
        read=buckets.flatMap{$0}.filter{readIDs.contains($0.id)}
    }
}
