import Foundation
import EventKit
import CoreLocation

// MARK: - Calendario del iPhone (EventKit, acceso solo de escritura)

enum CalendarError: LocalizedError {
    case accessDenied
    case noDefaultCalendar

    var errorDescription: String? {
        switch self {
        case .accessDenied:
            return "No hay permiso para añadir eventos. Actívalo en Ajustes > Trazo > Calendarios."
        case .noDefaultCalendar:
            return "No hay un calendario predeterminado para eventos nuevos."
        }
    }
}

struct CalendarEntry {
    let event: PlannedEvent
    let routeName: String?
}

enum CalendarService {
    /// Crea uno o varios eventos en el calendario predeterminado del iPhone.
    /// Si algo falla, no se guarda ninguno.
    static func add(_ entries: [CalendarEntry]) async throws {
        guard !entries.isEmpty else { return }

        let store = EKEventStore()

        let granted = try await store.requestWriteOnlyAccessToEvents()
        guard granted else { throw CalendarError.accessDenied }
        guard let calendar = store.defaultCalendarForNewEvents else {
            throw CalendarError.noDefaultCalendar
        }

        do {
            for entry in entries {
                let ekEvent = makeEvent(from: entry, store: store, calendar: calendar)
                try store.save(ekEvent, span: .thisEvent, commit: false)
            }
            try store.commit()
        } catch {
            store.reset()
            throw error
        }
    }

    private static func makeEvent(from entry: CalendarEntry, store: EKEventStore, calendar: EKCalendar) -> EKEvent {
        let event = entry.event
        let ekEvent = EKEvent(eventStore: store)
        ekEvent.calendar = calendar
        ekEvent.title = event.title
        ekEvent.startDate = event.date
        ekEvent.endDate = event.date.addingTimeInterval(event.kind == .race ? 3 * 3600 : 3600)

        var lines: [String] = []
        if let distanceKm = event.distanceKm {
            let label = event.kind == .race ? "Distancia total" : "Distancia recomendada"
            lines.append("\(label): \(Formatters.km(distanceKm))")
        }
        if let routeName = entry.routeName {
            lines.append("Ruta: \(routeName)")
        }
        if !event.notes.isEmpty {
            lines.append(event.notes)
        }
        ekEvent.notes = lines.isEmpty ? nil : lines.joined(separator: "\n")

        // Aviso: 1 día antes para carreras, 1 hora antes para entrenamientos.
        let offset: TimeInterval = event.kind == .race ? -86_400 : -3_600
        ekEvent.addAlarm(EKAlarm(relativeOffset: offset))

        return ekEvent
    }
}

// MARK: - Permiso de ubicación

/// Solicita el permiso de ubicación "al usar la app" para mostrar tu posición en el mapa.
final class LocationPermission {
    private let manager = CLLocationManager()

    func request() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
    }
}
