import SwiftUI
import WidgetKit

struct UpcomingEntry: TimelineEntry {
    let date: Date
    let event: WidgetEvent?
}

struct UpcomingProvider: TimelineProvider {
    let race: Bool
    func placeholder(in context: Context) -> UpcomingEntry {
        UpcomingEntry(date: Date(), event: nil)
    }
    func getSnapshot(in context: Context, completion: @escaping (UpcomingEntry) -> Void) {
        completion(entry(at: Date()))
    }
    private func entry(at date: Date) -> UpcomingEntry {
        let next = WidgetEvents.load().filter { $0.isRace == race && $0.date >= date }.min { $0.date < $1.date }
        return UpcomingEntry(date: date, event: next)
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<UpcomingEntry>) -> Void) {
        let now = Date()
        let calendar = Calendar.current
        var dates = [now]
        for day in 1...60 {
            if let date = calendar.date(byAdding: .day, value: day, to: calendar.startOfDay(for: now)) {
                dates.append(date)
            }
        }
        dates += WidgetEvents.load().filter { $0.isRace == race && $0.date > now }
            .map { $0.date.addingTimeInterval(1) }
        let entries = Set(dates).sorted().map { entry(at: $0) }
        let refresh = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(86400)
        completion(Timeline(entries: entries, policy: .after(refresh)))
    }
}

struct UpcomingWidgetView: View {
    let entry: UpcomingEntry
    let race: Bool
    @Environment(\.widgetFamily) private var family
    private var days: Int {
        guard let event = entry.event else { return 0 }
        let cal = Calendar.current
        return max(0, cal.dateComponents([.day], from: cal.startOfDay(for: entry.date), to: cal.startOfDay(for: event.date)).day ?? 0)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(race ? "Próxima carrera" : "Próximo entreno", systemImage: race ? "flag.checkered" : "figure.run")
                .font(.caption.bold()).foregroundStyle(.green)
            if let event = entry.event {
                Text(event.title).font(.headline).lineLimit(2)
                Text(event.date.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption).foregroundStyle(.secondary)
                if let km = event.distanceKm {
                    Text(km.formatted() + " km").font(.caption)
                }
                if race {
                    Text(days == 0 ? "Hoy" : "Faltan \(days) días").font(.caption.bold())
                }
            } else {
                Text(WidgetEvents.sharedContainerAvailable ? "Sin próximos eventos" : "Abre Trazo y revisa la firma")
                    .font(.subheadline)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .widgetURL(entry.event.flatMap { URL(string: "trazo-events://event/\($0.id.uuidString)") })
        .containerBackground(.background, for: .widget)
    }
}

struct UpcomingWorkoutWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TrazoUpcomingWorkout", provider: UpcomingProvider(race: false)) {
            UpcomingWidgetView(entry: $0, race: false)
        }
        .configurationDisplayName("Próximo entreno")
        .description("Consulta tu próximo entrenamiento.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

struct UpcomingRaceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TrazoUpcomingRace", provider: UpcomingProvider(race: true)) {
            UpcomingWidgetView(entry: $0, race: true)
        }
        .configurationDisplayName("Próxima carrera")
        .description("Consulta tu próxima carrera y los días restantes.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

struct WeeklyEntry: TimelineEntry {
    let date: Date
    let kilometers: Double
}

struct WeeklyProvider: TimelineProvider {
    private func entry(_ date: Date) -> WeeklyEntry {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .current
        let start = calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: 7, to: start) ?? start
        let meters = WidgetEvents.loadRuns().filter { $0.date >= start && $0.date < end && $0.date <= date }
            .reduce(0.0) { $0 + $1.meters }
        return WeeklyEntry(date: date, kilometers: meters / 1000)
    }
    func placeholder(in context: Context) -> WeeklyEntry {
        WeeklyEntry(date: Date(), kilometers: 0)
    }
    func getSnapshot(in context: Context, completion: @escaping (WeeklyEntry) -> Void) {
        completion(entry(Date()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<WeeklyEntry>) -> Void) {
        let now = Date()
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(86400)
        completion(Timeline(entries: [entry(now), entry(tomorrow)], policy: .after(tomorrow)))
    }
}

struct WeeklyDistanceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TrazoWeeklyDistance", provider: WeeklyProvider()) { entry in
            VStack(alignment: .leading, spacing: 6) {
                Label("Esta semana", systemImage: "figure.run").font(.caption.bold())
                Text(entry.kilometers.formatted(.number.precision(.fractionLength(1))) + " km")
                    .font(.title.bold().monospacedDigit())
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Kilómetros de la semana")
        .description("Distancia acumulada de lunes a domingo.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}
