import Foundation
import Observation

/// Guarda rutas y eventos en un archivo JSON dentro de Documents.
@MainActor
@Observable
final class DataStore {
    private(set) var routes: [SavedRoute] = []
    private(set) var events: [PlannedEvent] = []

    private let fileURL: URL

    private struct Payload: Codable {
        var routes: [SavedRoute]
        var events: [PlannedEvent]
    }

    init() {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        fileURL = base.appendingPathComponent("trazo-data.json")
        load()
    }

    // MARK: Rutas

    func addRoute(_ route: SavedRoute) {
        routes.insert(route, at: 0)
        save()
    }

    func deleteRoute(_ route: SavedRoute) {
        routes.removeAll { $0.id == route.id }
        save()
    }

    func route(withID id: UUID?) -> SavedRoute? {
        guard let id else { return nil }
        return routes.first { $0.id == id }
    }

    // MARK: Eventos

    func upsert(_ event: PlannedEvent) {
        if let index = events.firstIndex(where: { $0.id == event.id }) {
            events[index] = event
        } else {
            events.append(event)
        }
        events.sort { $0.date < $1.date }
        save()
    }

    func deleteEvent(_ event: PlannedEvent) {
        events.removeAll { $0.id == event.id }
        save()
    }

    /// Separa los eventos nuevos de los que ya existen (mismo tipo, título y hora).
    func filterNew(_ candidates: [PlannedEvent]) -> (fresh: [PlannedEvent], duplicates: Int) {
        var fresh: [PlannedEvent] = []
        var duplicates = 0
        for candidate in candidates {
            if isDuplicate(candidate, in: events) || isDuplicate(candidate, in: fresh) {
                duplicates += 1
            } else {
                fresh.append(candidate)
            }
        }
        return (fresh, duplicates)
    }

    func addEvents(_ newEvents: [PlannedEvent]) {
        guard !newEvents.isEmpty else { return }
        events.append(contentsOf: newEvents)
        events.sort { $0.date < $1.date }
        save()
    }

    private func isDuplicate(_ event: PlannedEvent, in list: [PlannedEvent]) -> Bool {
        list.contains {
            $0.kind == event.kind
            && $0.title.caseInsensitiveCompare(event.title) == .orderedSame
            && abs($0.date.timeIntervalSince(event.date)) < 60
        }
    }

    func events(on day: Date) -> [PlannedEvent] {
        events.filter { Calendar.current.isDate($0.date, inSameDayAs: day) }
    }

    func upcomingRaces() -> [PlannedEvent] {
        let startOfToday = Calendar.current.startOfDay(for: Date())
        return events.filter { $0.kind == .race && $0.date >= startOfToday }
    }

    // MARK: Persistencia

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        do {
            let payload = try JSONDecoder().decode(Payload.self, from: data)
            routes = payload.routes
            events = payload.events
        } catch {
            print("Error cargando datos: \(error)")
        }
    }

    private func save() {
        do {
            let data = try JSONEncoder().encode(Payload(routes: routes, events: events))
            try data.write(to: fileURL, options: .atomic)
        } catch {
            print("Error guardando datos: \(error)")
        }
    }
}
