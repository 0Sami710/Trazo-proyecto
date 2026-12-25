import SwiftUI
import MapKit

struct TracePart: Identifiable {
    let id: Int
    let path: [CLLocationCoordinate2D]
    let pace: Double?
    let height: Double?
    let start: Double
    let end: Double
    static let palette: [Color] = [.blue, .green, .yellow, .orange, .red]
    func color(_ mode: Int, average: Double, low: Double, high: Double) -> Color {
        if mode == 2, let height {
            let ratio = (height-low)/max(1,high-low)
            return Self.palette[max(0,min(4,Int(ratio*4.99)))]
        }
        guard mode == 1, let pace, average > 0 else { return .gray }
        let ratio = pace / average
        let index = ratio > 1.15 ? 0 : ratio > 1.05 ? 1 : ratio > 0.95 ? 2 : ratio > 0.85 ? 3 : 4
        return Self.palette[index]
    }
    static func build(_ run: RunRecord) -> [TracePart] {
        let points = run.points
        guard points.count > 1 else { return [] }
        var result: [TracePart] = []
        var start = 0
        for i in 1..<points.count {
            let p = points[i], prev = points[i-1], anchor = points[start]
            let gap = (p.elapsed ?? p.time) - (prev.elapsed ?? prev.time)
            let dd = p.distance - prev.distance
            if gap > 30 || gap <= 0 || dd <= 0 || dd > gap * 12 + 1 {
                start = i
                continue
            }
            let meters = p.distance - anchor.distance
            if meters < 60 && i < points.count-1 { continue }
            let pace = (p.time-anchor.time)*1000/meters
            let coords = points[start...i].map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
            let valid = meters >= 15 && (120...1800).contains(pace)
            result.append(TracePart(id: i, path: coords, pace: valid ? pace : nil, height: p.altitude, start: anchor.distance, end: p.distance))
            start = i
        }
        return result
    }
}

struct RunProfiles: View {
    let run: RunRecord
    let parts: [TracePart]
    @Binding var selected: RunPoint?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let p = selected {
                let pace = parts.first { $0.start <= p.distance && $0.end >= p.distance }?.pace
                Text(Formatters.distance(p.distance) + " · " + Formatters.pace(pace) + " /km · " + (p.altitude.map(Formatters.meters) ?? "—")).font(.subheadline.bold())
                Button("Quitar selección") { selected = nil }
            }
            if let e = run.elevation {
                Text("Altimetría").font(.headline)
                ElevationChartView(points: e.profile, totalDistance: run.distance).frame(height: 92).overlay(cursor)
            }
            Text("Ritmo · min/km").font(.headline)
            let values = parts.compactMap(\.pace)
            if let fast = values.min(), let slow = values.max() {
                GeometryReader { geo in
                    Path { path in
                        var last = -1.0
                        for part in parts {
                            guard let pace = part.pace else { continue }
                            let y = 4 + (geo.size.height-8) * CGFloat((pace-fast)/max(1,slow-fast))
                            let a = CGPoint(x: geo.size.width * CGFloat(part.start/run.distance), y: y)
                            if last == part.start { path.addLine(to: a) } else { path.move(to: a) }
                            path.addLine(to: CGPoint(x: geo.size.width * CGFloat(part.end/run.distance), y: y))
                            last = part.end
                        }
                    }.stroke(.blue, lineWidth: 2)
                }.frame(height: 100).overlay(cursor)
                Text("Más rápido \(Formatters.pace(fast)) · Más lento \(Formatters.pace(slow))").font(.caption)
            } else { Text("Sin muestras de ritmo fiables").font(.caption) }
            HStack { Text("0 km"); Spacer(); Text(Formatters.distance(run.distance)) }.font(.caption)
            Text("Desliza sobre la gráfica para localizar el punto en el mapa.").font(.footnote).foregroundStyle(.secondary)
        }
    }
    private var cursor: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Color.clear
                if let p = selected {
                    Rectangle().fill(Color.primary).frame(width: 2).offset(x: g.size.width * CGFloat(p.distance/max(1,run.distance)))
                }
            }.contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 0).onChanged { gesture in
                let d = Double(gesture.location.x/max(1,g.size.width)) * run.distance
                selected = run.points.min { abs($0.distance-d) < abs($1.distance-d) }
            })
        }
    }
}
