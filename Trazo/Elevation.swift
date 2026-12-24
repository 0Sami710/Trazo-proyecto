import SwiftUI
import CoreLocation

// MARK: - Modelos

struct ElevationPoint: Codable, Hashable {
    var distance: Double      // metros desde el inicio
    var elevation: Double     // metros sobre el nivel del mar
}

struct ElevationStats: Codable, Hashable {
    var gain: Double          // desnivel positivo acumulado (m)
    var loss: Double          // desnivel negativo acumulado (m)
    var minElevation: Double
    var maxElevation: Double
    var profile: [ElevationPoint]
    /// true si viene de los sensores del iPhone (carrera grabada);
    /// false si viene del modelo de terreno (ruta planificada).
    var fromSensors: Bool = false
}

// MARK: - Cálculo de desnivel

enum ElevationAnalyzer {

    /// Promedio móvil con ventana centrada.
    static func smooth(_ values: [Double], window: Int) -> [Double] {
        guard window > 1, values.count > 2 else { return values }
        let half = window / 2
        var result: [Double] = []
        result.reserveCapacity(values.count)
        for index in values.indices {
            let lower = max(0, index - half)
            let upper = min(values.count - 1, index + half)
            var sum = 0.0
            for position in lower...upper {
                sum += values[position]
            }
            result.append(sum / Double(upper - lower + 1))
        }
        return result
    }

    /// Desnivel acumulado ignorando variaciones menores que el umbral (reduce el ruido).
    static func gainAndLoss(_ values: [Double], threshold: Double) -> (gain: Double, loss: Double) {
        guard var reference = values.first else { return (0, 0) }
        var gain = 0.0
        var loss = 0.0
        for value in values.dropFirst() {
            let difference = value - reference
            if difference >= threshold {
                gain += difference
                reference = value
            } else if difference <= -threshold {
                loss += -difference
                reference = value
            }
        }
        return (gain, loss)
    }

    static func makeStats(
        distances: [Double],
        elevations: [Double],
        threshold: Double,
        smoothingWindow: Int,
        fromSensors: Bool
    ) -> ElevationStats? {
        guard distances.count == elevations.count, elevations.count >= 2 else { return nil }

        let smoothed = smooth(elevations, window: smoothingWindow)
        let totals = gainAndLoss(smoothed, threshold: threshold)
        let lowest = smoothed.min() ?? 0
        let highest = smoothed.max() ?? 0

        return ElevationStats(
            gain: totals.gain,
            loss: totals.loss,
            minElevation: lowest,
            maxElevation: highest,
            profile: downsample(distances: distances, elevations: smoothed, maxPoints: 200),
            fromSensors: fromSensors
        )
    }

    private static func downsample(distances: [Double], elevations: [Double], maxPoints: Int) -> [ElevationPoint] {
        let count = elevations.count
        if count <= maxPoints {
            return (0..<count).map { ElevationPoint(distance: distances[$0], elevation: elevations[$0]) }
        }
        let step = Double(count - 1) / Double(maxPoints - 1)
        var result: [ElevationPoint] = []
        result.reserveCapacity(maxPoints)
        for index in 0..<maxPoints {
            let source = min(count - 1, Int((Double(index) * step).rounded()))
            result.append(ElevationPoint(distance: distances[source], elevation: elevations[source]))
        }
        return result
    }
}

// MARK: - Muestreo de una ruta

enum RouteSampler {

    /// Puntos repartidos a lo largo de la ruta (con su distancia acumulada), pensados para consultar elevaciones.
    static func sample(
        path: [Coordinate],
        maxPoints: Int = 400,
        minSpacing: Double = 60
    ) -> (coordinates: [Coordinate], distances: [Double]) {
        guard path.count >= 2 else {
            return (path, path.isEmpty ? [] : [0])
        }

        var cumulative: [Double] = [0]
        cumulative.reserveCapacity(path.count)
        for index in 1..<path.count {
            let a = CLLocation(latitude: path[index - 1].latitude, longitude: path[index - 1].longitude)
            let b = CLLocation(latitude: path[index].latitude, longitude: path[index].longitude)
            cumulative.append(cumulative[index - 1] + a.distance(from: b))
        }

        let total = cumulative[cumulative.count - 1]
        guard total > 0 else {
            return ([path[0]], [0])
        }

        let spacing = max(minSpacing, total / Double(maxPoints))
        var coordinates: [Coordinate] = []
        var distances: [Double] = []
        var target = 0.0
        var segment = 1

        while target < total {
            while segment < cumulative.count - 1 && cumulative[segment] < target {
                segment += 1
            }
            let startDistance = cumulative[segment - 1]
            let endDistance = cumulative[segment]
            let span = endDistance - startDistance
            let fraction = span > 0 ? (target - startDistance) / span : 0
            let from = path[segment - 1]
            let to = path[segment]
            coordinates.append(
                Coordinate(
                    latitude: from.latitude + (to.latitude - from.latitude) * fraction,
                    longitude: from.longitude + (to.longitude - from.longitude) * fraction
                )
            )
            distances.append(target)
            target += spacing
        }

        coordinates.append(path[path.count - 1])
        distances.append(total)
        return (coordinates, distances)
    }
}

// MARK: - Consulta de elevaciones (Open-Meteo, modelo Copernicus ~90 m)

enum ElevationError: LocalizedError {
    case badResponse
    case noData

    var errorDescription: String? {
        switch self {
        case .badResponse: return "No se pudo consultar la elevación."
        case .noData: return "No hay datos de elevación para esta zona."
        }
    }
}

enum ElevationService {
    private struct Response: Decodable {
        let elevation: [Double?]
    }

    /// Altimetría y desnivel de una ruta planificada. Requiere internet.
    static func stats(for path: [Coordinate]) async throws -> ElevationStats {
        let sampled = RouteSampler.sample(path: path)
        let elevations = try await fetch(for: sampled.coordinates)
        guard let stats = ElevationAnalyzer.makeStats(
            distances: sampled.distances,
            elevations: elevations,
            threshold: 3,
            smoothingWindow: 3,
            fromSensors: false
        ) else {
            throw ElevationError.noData
        }
        return stats
    }

    private static func fetch(for coordinates: [Coordinate]) async throws -> [Double] {
        var result: [Double?] = []
        var start = 0
        while start < coordinates.count {
            try Task.checkCancellation()
            let end = min(start + 100, coordinates.count)
            let chunk = Array(coordinates[start..<end])
            let values = try await fetchChunk(chunk)
            result.append(contentsOf: values)
            start = end
        }
        return try fill(result)
    }

    private static func fetchChunk(_ chunk: [Coordinate]) async throws -> [Double?] {
        let latitudes = chunk.map { String(format: "%.5f", $0.latitude) }.joined(separator: ",")
        let longitudes = chunk.map { String(format: "%.5f", $0.longitude) }.joined(separator: ",")
        let address = "https://api.open-meteo.com/v1/elevation?latitude=" + latitudes + "&longitude=" + longitudes

        guard let url = URL(string: address) else { throw ElevationError.badResponse }

        var request = URLRequest(url: url)
        request.timeoutInterval = 15

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw ElevationError.badResponse
        }

        let decoded = try JSONDecoder().decode(Response.self, from: data)
        guard decoded.elevation.count == chunk.count else { throw ElevationError.badResponse }
        return decoded.elevation
    }

    /// Rellena huecos (sin dato) con el último valor conocido.
    private static func fill(_ values: [Double?]) throws -> [Double] {
        guard let firstValid = values.compactMap({ $0 }).first else {
            throw ElevationError.noData
        }
        var last = firstValid
        var output: [Double] = []
        output.reserveCapacity(values.count)
        for value in values {
            if let value {
                last = value
            }
            output.append(last)
        }
        return output
    }
}

// MARK: - Gráfico del perfil de elevación

struct ElevationChartView: View {
    let points: [ElevationPoint]
    var totalDistance: Double? = nil

    private var lowest: Double { points.map { $0.elevation }.min() ?? 0 }
    private var highest: Double { points.map { $0.elevation }.max() ?? 0 }

    var body: some View {
        GeometryReader { proxy in
            let line = linePoints(in: proxy.size)
            ZStack {
                areaPath(line, height: proxy.size.height)
                    .fill(Color.brand.opacity(0.25))
                linePath(line)
                    .stroke(Color.brand, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
        }
        .overlay(alignment: .topLeading) {
            Text(Formatters.meters(highest))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .overlay(alignment: .bottomLeading) {
            Text(Formatters.meters(lowest))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func linePoints(in size: CGSize) -> [CGPoint] {
        guard points.count > 1, let lastDistance = points.last?.distance else {
            return []
        }
        let maxDistance = totalDistance ?? lastDistance
        guard maxDistance > 0 else { return [] }
        let range = max(highest - lowest, 10)
        let padding: CGFloat = 4
        let usableHeight = size.height - padding * 2

        return points.map { point in
            let x = CGFloat(point.distance / maxDistance) * size.width
            let ratio = CGFloat((point.elevation - lowest) / range)
            let y = padding + usableHeight * (1 - ratio)
            return CGPoint(x: x, y: y)
        }
    }

    private func linePath(_ line: [CGPoint]) -> Path {
        var path = Path()
        guard let first = line.first else { return path }
        path.move(to: first)
        for point in line.dropFirst() {
            path.addLine(to: point)
        }
        return path
    }

    private func areaPath(_ line: [CGPoint], height: CGFloat) -> Path {
        var path = linePath(line)
        guard let first = line.first, let last = line.last else { return path }
        path.addLine(to: CGPoint(x: last.x, y: height))
        path.addLine(to: CGPoint(x: first.x, y: height))
        path.closeSubpath()
        return path
    }
}
