import SwiftUI

// MARK: - Tema

extension Color {
    /// Naranja estilo Strava.
    static let brand = Color(red: 252 / 255, green: 76 / 255, blue: 2 / 255)
}

extension EventKind {
    var color: Color {
        self == .workout ? Color.blue : Color.red
    }
}

// MARK: - Formatos

enum Formatters {
    static func distance(_ meters: Double) -> String {
        let km = meters / 1000
        return km.formatted(.number.precision(.fractionLength(2))) + " km"
    }

    /// Número de km sin unidad, p. ej. "42.195" (según el idioma del dispositivo).
    static func kmText(_ value: Double, maxDecimals: Int = 2) -> String {
        value.formatted(.number.grouping(.never).precision(.fractionLength(0...maxDecimals)))
    }

    /// Distancia de un entrenamiento o carrera, p. ej. "10 km".
    static func km(_ value: Double) -> String {
        kmText(value) + " km"
    }

    /// Acepta "10", "10.5", "10,5" o "10 km".
    static func parseKm(_ text: String) -> Double? {
        let cleaned = text
            .lowercased()
            .replacingOccurrences(of: "km", with: "")
            .replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        return Double(cleaned)
    }

    /// Metros enteros, p. ej. "125 m".
    static func meters(_ value: Double) -> String {
        guard value.isFinite else { return "— m" }
        return "\(Int(value.rounded())) m"
    }

    /// Ritmo en min/km a partir de segundos por km, p. ej. "5:32". Devuelve "--:--" si no hay dato.
    static func pace(_ secondsPerKm: Double?) -> String {
        guard let seconds = secondsPerKm, seconds.isFinite, seconds > 0 else { return "--:--" }
        let total = Int(seconds.rounded())
        return "\(total / 60):" + twoDigits(total % 60)
    }

    /// Cronómetro, p. ej. "42:07" o "1:05:30".
    static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "00:00" }
        let total = max(0, Int(seconds.rounded(.down)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return "\(hours):" + twoDigits(minutes) + ":" + twoDigits(secs)
        }
        return twoDigits(minutes) + ":" + twoDigits(secs)
    }

    private static func twoDigits(_ value: Int) -> String {
        value < 10 ? "0\(value)" : "\(value)"
    }

    static func duration(minutes: Double) -> String {
        let total = Int(minutes.rounded())
        let hours = total / 60
        let mins = total % 60
        return hours > 0 ? "\(hours) h \(mins) min" : "\(mins) min"
    }
}

extension Date {
    /// Misma fecha con la hora indicada.
    func at(hour: Int, minute: Int = 0) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: self) ?? self
    }
}

// MARK: - Pin de ruta

struct WaypointPin: View {
    enum Kind {
        case start, middle, end
    }

    let kind: Kind

    private var color: Color {
        switch kind {
        case .start: return Color.green
        case .middle: return Color.brand
        case .end: return Color.red
        }
    }

    private var size: CGFloat {
        kind == .middle ? 12 : 20
    }

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .overlay(Circle().stroke(Color.white, lineWidth: 2))
            .shadow(radius: 2)
    }
}

// MARK: - Tarjeta de estadística

struct StatTile: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
