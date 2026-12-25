import Foundation
import MapKit

// MARK: - Coordenada (Codable)

struct Coordinate: Codable, Hashable {
    var latitude: Double
    var longitude: Double
}

extension Coordinate {
    init(_ coordinate: CLLocationCoordinate2D) {
        self.init(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }

    var clCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

// MARK: - Ruta guardada

struct SavedRoute: Identifiable, Codable, Hashable {
    /// Ritmo medio usado solo para el tiempo estimado de la ruta (min/km).
    static let paceMinutesPerKm = 6.0

    var id = UUID()
    var name: String
    var path: [Coordinate]
    var distance: Double          // metros
    var createdAt = Date()
    /// Altimetría y desnivel. Es opcional: las rutas antiguas no lo tienen y se calcula al abrirlas.
    var elevation: ElevationStats?
    var sourceRunID: UUID? = nil

    var startCoordinate: CLLocationCoordinate2D {
        path.first?.clCoordinate ?? CLLocationCoordinate2D(latitude: 0, longitude: 0)
    }

    var endCoordinate: CLLocationCoordinate2D {
        path.last?.clCoordinate ?? CLLocationCoordinate2D(latitude: 0, longitude: 0)
    }

    var estimatedMinutes: Double {
        (distance / 1000) * Self.paceMinutesPerKm
    }

    /// Distancia en km redondeada a 2 decimales.
    var distanceKmRounded: Double {
        ((distance / 1000) * 100).rounded() / 100
    }

    /// Rectángulo que encuadra toda la ruta con un margen.
    var cameraRect: MKMapRect {
        let points = path.map { MKMapPoint($0.clCoordinate) }
        guard let minX = points.map(\.x).min(),
              let maxX = points.map(\.x).max(),
              let minY = points.map(\.y).min(),
              let maxY = points.map(\.y).max() else {
            return .world
        }
        let minSide = 800 * MKMapPointsPerMeterAtLatitude(path[0].latitude)
        let width = max(maxX - minX, minSide) * 1.4
        let height = max(maxY - minY, minSide) * 1.4
        let midX = (minX + maxX) / 2
        let midY = (minY + maxY) / 2
        return MKMapRect(x: midX - width / 2, y: midY - height / 2, width: width, height: height)
    }
}

// MARK: - Evento planificado (entrenamiento o carrera)

enum EventKind: String, Codable, CaseIterable, Identifiable {
    case workout, race

    var id: String { rawValue }

    var title: String {
        self == .workout ? "Entrenamiento" : "Carrera"
    }

    var icon: String {
        self == .workout ? "figure.run" : "flag.checkered"
    }
}

struct PlannedEvent: Identifiable, Codable, Hashable {
    var id = UUID()
    var title: String
    var kind: EventKind
    var date: Date
    var notes: String = ""
    var routeID: UUID?
    /// Entrenamiento: distancia recomendada. Carrera: distancia total (km).
    var distanceKm: Double?
    var addedToCalendar: Bool = false
    var intervals: IntervalPlan? = nil
}
