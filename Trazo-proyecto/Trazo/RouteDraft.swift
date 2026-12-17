import MapKit
import Observation

/// Estado de la ruta que se está dibujando.
/// Invariante: segments.count == max(waypoints.count - 1, 0)
@MainActor
@Observable
final class RouteDraft {
    var waypoints: [Coordinate] = []
    var segments: [[Coordinate]] = []
    var snapToRoads = true
    var isLoading = false
    var notice: String?

    /// Altimetría de la ruta dibujada (se calcula en segundo plano, con un pequeño retraso).
    var elevation: ElevationStats?
    var elevationUnavailable = false
    /// Número de tramos que tenía la ruta cuando se calculó `elevation`.
    private(set) var elevationSegmentCount = -1

    /// Trazado completo que se dibuja en el mapa.
    var path: [Coordinate] {
        segments.isEmpty ? waypoints : segments.flatMap { $0 }
    }

    /// Distancia total en metros.
    var distance: CLLocationDistance {
        let points = path
        guard points.count > 1 else { return 0 }
        var total: CLLocationDistance = 0
        for index in 1..<points.count {
            let a = CLLocation(latitude: points[index - 1].latitude, longitude: points[index - 1].longitude)
            let b = CLLocation(latitude: points[index].latitude, longitude: points[index].longitude)
            total += a.distance(from: b)
        }
        return total
    }

    func addPoint(_ coordinate: CLLocationCoordinate2D) async {
        guard !isLoading else { return }
        let newPoint = Coordinate(coordinate)

        guard let lastWaypoint = waypoints.last else {
            waypoints.append(newPoint)
            return
        }

        // El nuevo tramo continúa donde terminó el anterior.
        let start = segments.last?.last ?? lastWaypoint
        var segment = [start, newPoint]

        if snapToRoads {
            isLoading = true
            if let snapped = await Self.roadSegment(from: start, to: newPoint) {
                segment = snapped
                notice = nil
            } else {
                notice = "No se encontró camino aquí; se usó línea recta."
            }
            isLoading = false
        }

        waypoints.append(newPoint)
        segments.append(segment)
    }

    func undo() {
        guard !isLoading, !waypoints.isEmpty else { return }
        waypoints.removeLast()
        if !segments.isEmpty {
            segments.removeLast()
        }
        notice = nil
    }

    func clear() {
        guard !isLoading else { return }
        waypoints = []
        segments = []
        notice = nil
        elevation = nil
        elevationUnavailable = false
    }

    /// Calcula la altimetría de la ruta actual. Se llama con `.task(id:)`, así que
    /// si la ruta cambia mientras espera, esta llamada se cancela y empieza otra.
    func refreshElevation() async {
        let points = path
        let segmentCount = segments.count

        guard points.count > 1 else {
            elevation = nil
            elevationUnavailable = false
            return
        }

        // Pausa corta para no consultar con cada toque en el mapa.
        try? await Task.sleep(nanoseconds: 800_000_000)
        guard !Task.isCancelled else { return }

        elevationUnavailable = false
        do {
            let stats = try await ElevationService.stats(for: points)
            guard !Task.isCancelled else { return }
            elevation = stats
            elevationSegmentCount = segmentCount
        } catch {
            guard !Task.isCancelled else { return }
            elevationUnavailable = true
        }
    }

    // MARK: - Direcciones de MapKit

    private static func roadSegment(from start: Coordinate, to end: Coordinate) async -> [Coordinate]? {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: start.clCoordinate))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: end.clCoordinate))
        request.transportType = .walking
        request.requestsAlternateRoutes = false

        do {
            let response = try await MKDirections(request: request).calculate()
            guard let route = response.routes.first else { return nil }
            let coordinates = route.polyline.coordinates.map { Coordinate($0) }
            return coordinates.count >= 2 ? coordinates : nil
        } catch {
            return nil
        }
    }
}

extension MKMultiPoint {
    var coordinates: [CLLocationCoordinate2D] {
        var result = [CLLocationCoordinate2D](
            repeating: CLLocationCoordinate2D(latitude: 0, longitude: 0),
            count: pointCount
        )
        getCoordinates(&result, range: NSRange(location: 0, length: pointCount))
        return result
    }
}
