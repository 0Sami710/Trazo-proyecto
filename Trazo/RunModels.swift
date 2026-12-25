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
    var intervalReport: IntervalReport? = nil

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

struct IntervalPlan: Codable, Hashable {
    var warmupMinutes = 10
    var repeats = 6
    var meters = 800
    var paceSeconds = 270
    var recoverySeconds = 120
    var cooldownMinutes = 5
    var valid: Bool {
        (0...90).contains(warmupMinutes) && (1...50).contains(repeats) &&
        (50...20000).contains(meters) && (90...1800).contains(paceSeconds) &&
        (0...1800).contains(recoverySeconds) && (0...90).contains(cooldownMinutes)
    }
}

struct SessionGuide: Codable {
    var plan: IntervalPlan?
    var ghostID: UUID?
    var workoutName: String? = nil
    var phase = 0
    var began = 0.0
    var origin = 0.0
    var lastTime = 0.0
    var lastMeters = 0.0

    mutating func advance(_ time: Double, _ meters: Double) -> Bool {
        guard stopped != true, let p = plan, p.valid, time >= lastTime else { return false }
        let old = phase
        let end = p.repeats * 2
        while phase <= end {
            if phase % 2 == 1 {
                let limit = origin + Double(p.meters)
                guard meters >= limit else { break }
                let f = (limit - lastMeters) / max(0.001,meters-lastMeters)
                began = max(began, lastTime + (time-lastTime)*max(0,min(1,f)))
                origin = limit
            } else {
                let seconds = phase == 0 ? p.warmupMinutes * 60 : (phase == end ? p.cooldownMinutes * 60 : p.recoverySeconds)
                let limit = began + Double(seconds)
                guard time >= limit else { break }
                let f = (limit-lastTime) / max(0.001,time-lastTime)
                origin = max(origin,lastMeters + (meters-lastMeters)*max(0,min(1,f)))
                began = limit
            }
            phase += 1
        }
        lastTime = time
        lastMeters = meters
        return old != phase
    }

    // Opcionales para recuperar sesiones anteriores a los controles manuales.
    var skipped: [Int]? = nil
    var stopped: Bool? = nil

    var report: IntervalReport? {
        guard let plan else { return nil }
        return IntervalReport(plan: plan, phase: phase, skipped: skipped ?? [], stopped: stopped == true, name: workoutName)
    }

    mutating func skip(at time: Double, meters: Double, expected: Int, finish: Bool) -> Bool {
        guard stopped != true, let plan, plan.valid, time >= lastTime, phase == expected,
              phase <= plan.endIndex else { return false }
        // Si el reloj acaba de pasar a otra fase, no saltarla por accidente.
        if advance(time, meters) && !finish { return true }
        if finish {
            stopped = true
            // Conserva la fase en curso para distinguir las pendientes en el resumen.
        } else {
            skipped = (skipped ?? []) + [phase]
            phase += 1
            began = time
            origin = meters
            _ = advance(time, meters)
        }
        return true
    }
}

extension IntervalPlan {
    var endIndex: Int { repeats * 2 }

    func target(_ index: Int) -> Double {
        if index % 2 == 1 { return Double(meters) }
        if index == 0 { return Double(warmupMinutes * 60) }
        if index == endIndex { return Double(cooldownMinutes * 60) }
        return Double(recoverySeconds)
    }

    var stages: [Int] { (0...endIndex).filter { target($0) > 0 } }
}

struct IntervalReport: Codable {
    let plan: IntervalPlan
    let phase: Int
    let skipped: [Int]
    let stopped: Bool
    let name: String?
}

enum GhostGap {
    case outside, finished, delta(Double)

    var ahead: Bool? {
        guard case let .delta(seconds) = self, abs(seconds) >= 1 else { return nil }
        return seconds < 0
    }
}

extension RunRecord {
    // Las rutas antiguas creadas desde el historial guardaban el trazado reducido a 8 m.
    func matchesSavedPath(_ path: [Coordinate], distance saved: Double) -> Bool {
        guard path.count > 1, abs(saved - distance) < 0.01,
              let first = points.first, first.latitude == path[0].latitude,
              first.longitude == path[0].longitude else { return false }
        return path == PathSimplifier.decimate(self.path, minSpacing: 8) || path == self.path
    }

    // La posición usa tiempo activo. La ventaja compara tiempos a igual distancia.
    private func interpolate(_ key: KeyPath<RunPoint, Double>, value: Double) -> (CLLocationCoordinate2D, Double)? {
        guard points.count > 1 else { return nil }
        var low = 0, high = points.count - 1
        while high - low > 1 {
            let mid = (low + high) / 2
            if points[mid][keyPath: key] < value { low = mid } else { high = mid }
        }
        let a = points[low], b = points[high]
        let span = b[keyPath: key] - a[keyPath: key]
        let fraction = min(1, max(0, (value - a[keyPath: key]) / max(0.001, span)))
        let position = CLLocationCoordinate2D(latitude: a.latitude + fraction * (b.latitude - a.latitude),
                                              longitude: a.longitude + fraction * (b.longitude - a.longitude))
        return (position, a.time + fraction * (b.time - a.time))
    }

    func position(at seconds: Double) -> CLLocationCoordinate2D? {
        interpolate(\.time, value: seconds)?.0
    }

    func comparison(time: Double, meters: Double, point: RunPoint?) -> GhostGap? {
        guard let point, let (coordinate, expected) = interpolate(\.distance, value: meters) else { return nil }
        if meters > distance { return .finished }
        let reference = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        if reference.distance(from: CLLocation(latitude: point.latitude, longitude: point.longitude)) > 100 {
            return .outside
        }
        return .delta(time - expected)
    }
}
