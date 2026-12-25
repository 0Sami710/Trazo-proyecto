import Foundation
import Observation

/// Guarda rutas y eventos en un archivo JSON dentro de Documents.
@MainActor
@Observable
final class DataStore {
    private(set) var routes: [SavedRoute] = []
    private(set) var events: [PlannedEvent] = []
    private(set) var runs: [RunRecord] = []

    private(set) var workouts: [SavedWorkout] = []

    func saveWorkout(_ workout: SavedWorkout) {
        guard workout.valid else { return }
        workouts.removeAll { $0.id == workout.id }
        workouts.insert(workout, at: 0)
        save()
    }

    func deleteWorkout(_ workout: SavedWorkout) {
        workouts.removeAll { $0.id == workout.id }
        save()
    }

    func ghosts(for id: UUID?) -> [RunRecord] {
        guard let route = route(withID: id) else { return [] }
        return runs.filter { run in
            guard run.points.count > 1 else { return false }
            if run.routeID == route.id || run.id == route.sourceRunID { return true }
            return route.sourceRunID == nil && run.matchesSavedPath(route.path, distance: route.distance)
        }
    }

    func intervalPlan(for id: UUID?) -> IntervalPlan? {
        workouts.first { $0.id == id }?.plan ?? events.first { $0.id == id }?.intervals
    }

    private(set) var medals = MedalBook()

    private func rebuildMedals() {
        var book = MedalBook()
        for run in runs.sorted(by: { $0.startDate < $1.startDate }) { book.add(run) }
        medals = book
    }

    private let fileURL: URL
    private let runsURL: URL

    private struct Payload: Codable {
        var routes: [SavedRoute]
        var events: [PlannedEvent]
        var workouts: [SavedWorkout]?
    }

    init() {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        fileURL = base.appendingPathComponent("trazo-data.json")
        // Las carreras van en su propio archivo para no tocar el formato de los datos existentes.
        runsURL = base.appendingPathComponent("trazo-runs.json")
        load()
        loadRuns()
        rebuildMedals()
    }

    // MARK: Carreras grabadas

    func addRun(_ run: RunRecord) {
        runs.insert(run, at: 0)
        medals.add(run)
        saveRuns()
    }

    func deleteRun(_ run: RunRecord) {
        runs.removeAll { $0.id == run.id }
        rebuildMedals()
        saveRuns()
    }

    func setRPE(_ rpe: Int?, for id: UUID) {
        guard rpe == nil || (1...10).contains(rpe ?? 0),
              let index = runs.firstIndex(where: { $0.id == id }) else { return }
        runs[index].rpe = rpe
        saveRuns()
    }

    /// Guarda la altimetría calculada de una ruta que no la tenía.
    func setElevation(_ stats: ElevationStats, forRouteID id: UUID) {
        guard let index = routes.firstIndex(where: { $0.id == id }) else { return }
        routes[index].elevation = stats
        save()
    }

    private func loadRuns() {
        guard let data = try? Data(contentsOf: runsURL) else { return }
        do {
            runs = try JSONDecoder().decode([RunRecord].self, from: data)
        } catch {
            print("Error cargando carreras: \(error)")
        }
    }

    private func saveRuns() {
        do {
            let data = try JSONEncoder().encode(runs)
            try data.write(to: runsURL, options: .atomic)
        } catch {
            print("Error guardando carreras: \(error)")
        }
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

    func restore(_ backup: RunArchive) throws {
        guard backup.valid else { throw CocoaError(.fileReadCorruptFile) }
        func merge<T: Identifiable>(_ saved: [T], _ additions: [T]) -> [T] {
            var ids = Set(saved.map(\.id))
            return saved + additions.filter { ids.insert($0.id).inserted }
        }
        let allRoutes = merge(routes, backup.routes)
        let allEvents = merge(events, backup.events).sorted { $0.date < $1.date }
        let allRuns = merge(runs, backup.runs).sorted { $0.startDate > $1.startDate }
        let allWorkouts = merge(workouts, backup.workouts ?? [])
        let encoder = JSONEncoder()
        let plan = try encoder.encode(Payload(routes: allRoutes, events: allEvents, workouts: allWorkouts))
        let history = try encoder.encode(allRuns)
        try plan.write(to: fileURL, options: .atomic)
        routes = allRoutes
        events = allEvents
        workouts = allWorkouts
        try history.write(to: runsURL, options: .atomic)
        runs = allRuns
        rebuildMedals()
        if let goal = backup.goal, goal > 0 { UserDefaults.standard.set(goal, forKey: "weeklyGoal") }
    }

    // MARK: Persistencia

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        do {
            let payload = try JSONDecoder().decode(Payload.self, from: data)
            routes = payload.routes
            events = payload.events
            workouts = payload.workouts ?? []
        } catch {
            print("Error cargando datos: \(error)")
        }
    }

    private func save() {
        do {
            let data = try JSONEncoder().encode(Payload(routes: routes, events: events, workouts: workouts))
            try data.write(to: fileURL, options: .atomic)
        } catch {
            print("Error guardando datos: \(error)")
        }
    }
}
