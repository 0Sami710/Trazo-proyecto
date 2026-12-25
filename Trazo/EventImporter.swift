import Foundation

struct ImportResult {
    var events: [PlannedEvent] = []
    var errors: [String] = []
}

private struct ImportError: Error {
    let message: String

    init(_ message: String) {
        self.message = message
    }
}

/// Convierte un JSON pegado (p. ej. generado por otra IA) en eventos del calendario.
///
/// Formato aceptado:
/// {
///   "events": [
///     { "title": "...", "type": "workout" | "race", "date": "AAAA-MM-DD",
///       "time": "HH:mm" (opcional), "distance_km": 8, "notes": "..." (opcional) }
///   ]
/// }
/// También se acepta una lista directa [ {...}, {...} ].
enum EventImporter {

    static let exampleJSON = """
    {
      "events": [
        {
          "title": "Rodaje suave",
          "type": "workout",
          "date": "2026-12-20",
          "time": "07:00",
          "distance_km": 8,
          "notes": "Ritmo cómodo"
        },
        {
          "title": "Carrera 10K",
          "type": "race",
          "date": "2027-03-14",
          "time": "06:00",
          "distance_km": 10
        }
      ]
    }
    """

    static let formatHelp = """
    Series opcionales en entrenamientos (tiempos de ritmo en segundos por km):
    "intervals": {"warmupMinutes":10,"repeats":6,"meters":800,"paceSeconds":270,"recoverySeconds":120,"cooldownMinutes":5}
    type: "workout" (entrenamiento) o "race" (carrera). \
    date: AAAA-MM-DD. time: HH:mm (opcional, por defecto 07:00). \
    distance_km: distancia recomendada (entrenamiento) o total (carrera). \
    notes: opcional.
    """

    // MARK: - Análisis

    static func parse(_ raw: String) -> ImportResult {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ImportResult() }

        var object: Any?
        for candidate in candidates(from: trimmed) {
            if let data = candidate.data(using: .utf8),
               let parsed = try? JSONSerialization.jsonObject(with: data, options: [.json5Allowed]) {
                object = parsed
                break
            }
        }

        guard let object else {
            return ImportResult(errors: ["El texto no es un JSON válido."])
        }

        let items: [Any]
        if let array = object as? [Any] {
            items = array
        } else if let dictionary = object as? [String: Any], let array = dictionary["events"] as? [Any] {
            items = array
        } else {
            return ImportResult(errors: ["Se esperaba una lista o un objeto con la clave \"events\"."])
        }

        var result = ImportResult()

        if items.isEmpty {
            result.errors.append("La lista de eventos está vacía.")
            return result
        }

        for (index, item) in items.enumerated() {
            let label = "Evento \(index + 1)"
            guard let dictionary = item as? [String: Any] else {
                result.errors.append("\(label): no es un objeto JSON.")
                continue
            }
            switch parseEvent(dictionary) {
            case .success(let event):
                result.events.append(event)
            case .failure(let error):
                result.errors.append("\(label): \(error.message)")
            }
        }

        result.events.sort { $0.date < $1.date }
        return result
    }

    // MARK: - Limpieza del texto

    /// Quita vallas de markdown (```json) y recorta al primer { o [ y al último } o ].
    private static func candidates(from raw: String) -> [String] {
        let lines = raw.components(separatedBy: .newlines).filter {
            !$0.trimmingCharacters(in: .whitespaces).hasPrefix("```")
        }
        let text = lines.joined(separator: "\n")

        guard let start = text.firstIndex(where: { $0 == "{" || $0 == "[" }),
              let end = text.lastIndex(where: { $0 == "}" || $0 == "]" }),
              start <= end else {
            return [text]
        }

        let sliced = String(text[start...end])
        let straightened = sliced
            .replacingOccurrences(of: "\u{201C}", with: "\"")
            .replacingOccurrences(of: "\u{201D}", with: "\"")

        return sliced == straightened ? [sliced] : [sliced, straightened]
    }

    // MARK: - Un evento

    private static func parseEvent(_ dictionary: [String: Any]) -> Result<PlannedEvent, ImportError> {
        // Título
        guard let title = (dictionary["title"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else {
            return .failure(ImportError("falta \"title\"."))
        }

        // Tipo
        guard let typeText = (dictionary["type"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            return .failure(ImportError("falta \"type\" (\"workout\" o \"race\")."))
        }
        let kind: EventKind
        switch typeText {
        case "workout", "entrenamiento":
            kind = .workout
        case "race", "carrera":
            kind = .race
        default:
            return .failure(ImportError("\"type\" debe ser \"workout\" o \"race\" (recibido \"\(typeText)\")."))
        }

        // Fecha y hora
        guard let dateText = (dictionary["date"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !dateText.isEmpty else {
            return .failure(ImportError("falta \"date\" (AAAA-MM-DD)."))
        }
        let timeText = (dictionary["time"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let date = parseDate(dateText, time: timeText) else {
            return .failure(ImportError("fecha u hora no válida (\"\(dateText)\"). Usa AAAA-MM-DD y HH:mm."))
        }

        // Distancia
        var distanceKm: Double?
        if let rawDistance = dictionary["distance_km"], !(rawDistance is NSNull) {
            if let number = rawDistance as? Double {
                distanceKm = number
            } else if let text = rawDistance as? String, let parsed = Formatters.parseKm(text) {
                distanceKm = parsed
            } else {
                return .failure(ImportError("\"distance_km\" debe ser un número."))
            }
            if let value = distanceKm, !(value > 0 && value < 1000) {
                return .failure(ImportError("\"distance_km\" debe ser mayor que 0 y menor que 1000."))
            }
        }

        // Notas
        let notes = (dictionary["notes"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        var plan: IntervalPlan?
        if let raw = dictionary["intervals"], !(raw is NSNull) {
            guard kind == .workout, let object = raw as? [String: Any],
                  let data = try? JSONSerialization.data(withJSONObject: object),
                  let value = try? JSONDecoder().decode(IntervalPlan.self, from: data), value.valid else {
                return .failure(ImportError("Intervalos inválidos. Revisa el formato y el tipo de entrenamiento."))
            }
            plan = value
        }
        return .success(
            PlannedEvent(
                title: title,
                kind: kind,
                date: date,
                notes: notes,
                distanceKm: distanceKm, intervals: plan
            )
        )
    }

    // MARK: - Fechas

    private static func parseDate(_ dateText: String, time: String?) -> Date? {
        // 1) Fecha con hora y zona (ISO 8601 completo)
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: dateText) { return date }
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: dateText) { return date }

        // 2) Fecha con hora, sin zona
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone.current

        let withTimeFormats = [
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy-MM-dd'T'HH:mm",
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd HH:mm"
        ]
        for format in withTimeFormats {
            formatter.dateFormat = format
            if let date = formatter.date(from: dateText) { return date }
        }

        // 3) Solo fecha + hora opcional ("time")
        formatter.dateFormat = "yyyy-MM-dd"
        guard let day = formatter.date(from: dateText) else { return nil }

        var hour = 7
        var minute = 0
        if let time, !time.isEmpty {
            let parts = time.split(separator: ":")
            guard parts.count >= 2,
                  let parsedHour = Int(parts[0]),
                  let parsedMinute = Int(parts[1]),
                  (0..<24).contains(parsedHour),
                  (0..<60).contains(parsedMinute) else {
                return nil
            }
            hour = parsedHour
            minute = parsedMinute
        }

        return Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: day)
    }
}
