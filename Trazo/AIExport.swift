import SwiftUI
import UIKit

// MARK: - Formato exportado

private struct AIExportDocument: Encodable {
    let app = "Trazo (running)"
    let explanation = "completed_runs son carreras ya realizadas y grabadas con GPS. scheduled_events son entrenamientos (workout) y competiciones (race) del calendario; que una fecha haya pasado no significa que se hiciera. Distancias en km, ritmos en min:seg por km, desnivel en metros, fechas AAAA-MM-DD en hora local. Si una lista está vacía, no hay datos en el rango."
    let howToReply = "Solo si la persona pide planificar, responde con JSON así para que pueda importarlo: {\"events\":[{\"title\":\"...\",\"type\":\"workout o race\",\"date\":\"AAAA-MM-DD\",\"time\":\"HH:mm\",\"distance_km\":8,\"notes\":\"...\"}]}"
    let from: String
    let to: String
    let completedRuns: [AIExportRun]
    let scheduledEvents: [AIExportEvent]

    enum CodingKeys: String, CodingKey {
        case app, explanation, from, to
        case howToReply = "how_to_reply"
        case completedRuns = "completed_runs"
        case scheduledEvents = "scheduled_events"
    }
}

private struct AIExportRun: Encodable {
    let date: String
    let time: String
    let distance_km: Double
    let duration: String
    let average_pace_per_km: String
    let elevation_gain_m: Int?
    let route: String?
    let splits: [AIExportSplit]
}

private struct AIExportSplit: Encodable {
    let distance_km: Double
    let pace_per_km: String
}

private struct AIExportEvent: Encodable {
    let title: String
    let type: String
    let date: String
    let time: String
    let distance_km: Double?
    let notes: String?
    let route: String?
}

// MARK: - Generación

@MainActor
enum AIExporter {
    /// Incluye los dos días de los extremos completos.
    static func interval(from: Date, to: Date) -> Range<Date> {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: from)
        let lastDay = calendar.startOfDay(for: max(from, to))
        let end = calendar.date(byAdding: .day, value: 1, to: lastDay) ?? lastDay
        return start..<end
    }

    static func json(store: DataStore, from: Date, to: Date) -> String {
        let range = interval(from: from, to: to)
        let dayFormatter = formatter("yyyy-MM-dd")
        let timeFormatter = formatter("HH:mm")

        let runs: [AIExportRun] = store.runs
            .filter { range.contains($0.startDate) }
            .sorted { $0.startDate < $1.startDate }
            .map { run in
                AIExportRun(
                    date: dayFormatter.string(from: run.startDate),
                    time: timeFormatter.string(from: run.startDate),
                    distance_km: twoDecimals(run.distance / 1000),
                    duration: Formatters.clock(run.duration),
                    average_pace_per_km: Formatters.pace(run.averagePaceSecondsPerKm),
                    elevation_gain_m: run.elevation.map { Int($0.gain.rounded()) },
                    route: store.route(withID: run.routeID)?.name,
                    splits: run.splits.map {
                        AIExportSplit(
                            distance_km: twoDecimals($0.distance / 1000),
                            pace_per_km: Formatters.pace($0.paceSecondsPerKm)
                        )
                    }
                )
            }

        let events: [AIExportEvent] = store.events
            .filter { range.contains($0.date) }
            .map { event in
                AIExportEvent(
                    title: event.title,
                    type: event.kind.rawValue,
                    date: dayFormatter.string(from: event.date),
                    time: timeFormatter.string(from: event.date),
                    distance_km: event.distanceKm,
                    notes: event.notes.isEmpty ? nil : event.notes,
                    route: store.route(withID: event.routeID)?.name
                )
            }

        let document = AIExportDocument(
            from: dayFormatter.string(from: from),
            to: dayFormatter.string(from: max(from, to)),
            completedRuns: runs,
            scheduledEvents: events
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(document),
              let text = String(data: data, encoding: .utf8) else {
            return ""
        }
        return text
    }

    private static func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = format
        return formatter
    }

    private static func twoDecimals(_ value: Double) -> Double {
        (value * 100).rounded() / 100
    }
}

// MARK: - Pantalla

struct AIExportView: View {
    @Environment(DataStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var from = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
    @State private var to = Calendar.current.date(byAdding: .day, value: 30, to: Date()) ?? Date()
    @State private var copied = false

    var body: some View {
        let range = AIExporter.interval(from: from, to: to)
        let runCount = store.runs.filter { range.contains($0.startDate) }.count
        let eventCount = store.events.filter { range.contains($0.date) }.count
        let text = AIExporter.json(store: store, from: from, to: to)

        NavigationStack {
            Form {
                Section("Intervalo") {
                    DatePicker("Desde", selection: $from, displayedComponents: .date)
                    DatePicker("Hasta", selection: $to, displayedComponents: .date)
                }

                Section {
                    LabeledContent("Carreras hechas", value: "\(runCount)")
                    LabeledContent("Eventos programados", value: "\(eventCount)")
                }

                Section {
                    Button {
                        UIPasteboard.general.string = text
                        copied = true
                    } label: {
                        Label(copied ? "Copiado" : "Copiar para la IA",
                              systemImage: copied ? "checkmark" : "doc.on.doc")
                    }

                    ShareLink(item: text) {
                        Label("Compartir", systemImage: "square.and.arrow.up")
                    }
                } footer: {
                    Text("Incluye títulos y notas de tus eventos y nombres de rutas. No incluye coordenadas GPS.")
                }
                .disabled(runCount == 0 && eventCount == 0)
            }
            .navigationTitle("Exportar para IA")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
            .onChange(of: from) {
                if to < from { to = from }
                copied = false
            }
            .onChange(of: to) {
                if to < from { from = to }
                copied = false
            }
        }
    }
}
