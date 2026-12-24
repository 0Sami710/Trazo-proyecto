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
    static let runsKey = "weeklyRuns"

    struct WeeklyRun: Codable {
        let date: Date
        let meters: Double
    }

    private static var container: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
    }

    private static func read<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let url = container?.appendingPathComponent(key + ".json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    #if TRAZO_APP
    private static func write<T: Encodable>(_ value: T, key: String) {
        guard let url = container?.appendingPathComponent(key + ".json") else { return }
        do {
            try JSONEncoder().encode(value).write(to: url, options: .atomic)
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            print("No se pudieron actualizar los widgets: \(error)")
        }
    }
    #endif

    #if TRAZO_APP
    static func publish(_ events: [PlannedEvent]) {
        let items = events.map {
            WidgetEvent(id: $0.id, title: $0.title, date: $0.date, isRace: $0.kind == .race, distanceKm: $0.distanceKm)
        }
        write(items, key: key)
    }

    static func publishRuns(_ runs: [RunRecord]) {
        let values = runs.map { WeeklyRun(date: $0.startDate, meters: $0.distance) }
        write(values, key: runsKey)
    }
    #endif

    static var sharedContainerAvailable: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil
    }

    static func loadRuns() -> [WeeklyRun] {
        read([WeeklyRun].self, key: runsKey) ?? []
    }

    static func load() -> [WidgetEvent] {
        read([WidgetEvent].self, key: key) ?? []
    }
}
