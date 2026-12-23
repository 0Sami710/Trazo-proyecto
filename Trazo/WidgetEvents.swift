import Foundation
import WidgetKit

struct WidgetEvent: Codable, Identifiable {
    var id: UUID
    var title: String
    var date: Date
    var isRace: Bool
    var distanceKm: Double?
}

enum WidgetEvents {
    static let group = "group.com.trazo.app"
    static let key = "upcomingEvents"

    #if TRAZO_APP
    static func publish(_ events: [PlannedEvent]) {
        let items = events.map {
            WidgetEvent(id: $0.id, title: $0.title, date: $0.date, isRace: $0.kind == .race, distanceKm: $0.distanceKm)
        }
        guard let data = try? JSONEncoder().encode(items),
              let defaults = UserDefaults(suiteName: group) else { return }
        defaults.set(data, forKey: key)
        WidgetCenter.shared.reloadAllTimelines()
    }
    #endif

    static func load() -> [WidgetEvent] {
        guard let data = UserDefaults(suiteName: group)?.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([WidgetEvent].self, from: data)) ?? []
    }
}
