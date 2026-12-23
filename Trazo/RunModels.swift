import Foundation
import CoreLocation

/// Un punto del recorrido. Las claves del JSON son cortas para que los archivos pesen menos.
struct RunPoint: Codable {
    var latitude: Double
    var longitude: Double
    var altitude: Double?       // metros, nil si no hay dato fiable
    var distance: Double        // metros acumulados
    var time: Double            // segundos activos (sin pausas) desde el inicio
    var elapsed: Double? = nil  // segundos desde el inicio, incluidas las pausas

    enum CodingKeys: String, CodingKey {
        case latitude = "lat"
        case longitude = "lon"
        case altitude = "alt"
        case distance = "d"
        case time = "t"
        case elapsed = "e"
    }
}

/// Parcial por kilómetro. El último puede ser más corto que 1 km.
struct RunSplit: Codable, Identifiable {
    var index: Int
    var distance: Double        // metros
    var duration: TimeInterval  // segundos

    var id: Int { index }

    var paceSecondsPerKm: Double {
        distance > 0 ? duration / distance * 1000 : 0
    }
}

struct RunRecord: Identifiable, Codable {
    var id = UUID()
    var startDate: Date
    var duration: TimeInterval      // tiempo activo, sin pausas (segundos)
    var distance: Double            // metros
    var points: [RunPoint]
    var splits: [RunSplit]
    var elevation: ElevationStats?
    var routeID: UUID?              // ruta planificada que se siguió, si había
    var usedBarometer: Bool
    var elapsedDuration: TimeInterval? = nil
    var rpe: Int? = nil

    var averagePaceSecondsPerKm: Double? {
        distance > 0 ? duration / distance * 1000 : nil
    }

    var path: [Coordinate] {
        points.map { Coordinate(latitude: $0.latitude, longitude: $0.longitude) }
    }
}

enum PathSimplifier {
    /// Elimina puntos demasiado cercanos entre sí (conserva siempre el primero y el último).
    static func decimate(_ path: [Coordinate], minSpacing: Double) -> [Coordinate] {
        guard var last = path.first else { return [] }
        var result = [last]

        for coordinate in path.dropFirst() {
            let a = CLLocation(latitude: last.latitude, longitude: last.longitude)
            let b = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
            if a.distance(from: b) >= minSpacing {
                result.append(coordinate)
                last = coordinate
            }
        }

        if let endPoint = path.last, endPoint != last {
            result.append(endPoint)
        }
        return result
    }
}
