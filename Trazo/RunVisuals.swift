import SwiftUI
import MapKit

struct TraceShape: Shape {
    let points: [RunPoint]
    func path(in rect: CGRect) -> Path {
        let coords = points.map { MKMapPoint(CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)) }
        guard let x = coords.map(\.x).min(), let y = coords.map(\.y).min() else { return Path() }
        let w = (coords.map(\.x).max() ?? x) - x
        let h = (coords.map(\.y).max() ?? y) - y
        let scale = min(rect.width / max(1,w), rect.height / max(1,h)) * 0.94
        var path = Path()
        for (i,p) in coords.enumerated() {
            let point = CGPoint(x: rect.midX + (p.x-x-w/2)*scale, y: rect.midY + (p.y-y-h/2)*scale)
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}

struct RoutePreview: View {
    let run: RunRecord
    @State private var image: UIImage?
    @MainActor private static let cache = NSCache<NSString, UIImage>()
    @MainActor static func snapshot(_ run: RunRecord, size: CGSize) async -> UIImage? {
        let key = "\(run.id)-\(size.width)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard run.points.count > 1 else { return nil }
        let options = MKMapSnapshotter.Options()
        options.size = size
        options.scale = 1
        options.traitCollection = UITraitCollection(userInterfaceStyle: .dark)
        options.mapRect = SavedRoute(name: "", path: run.path, distance: run.distance).cameraRect
        guard let map = try? await MKMapSnapshotter(options: options).start(), !Task.isCancelled else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let result = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            map.image.draw(at: .zero)
            let trace = UIBezierPath()
            for (i,c) in run.path.enumerated() {
                let p = map.point(for: c.clCoordinate)
                if i == 0 { trace.move(to: p) } else { trace.addLine(to: p) }
            }
            trace.lineWidth = 7
            trace.lineJoinStyle = .round
            UIColor(Color.brand).setStroke()
            trace.stroke()
        }
        cache.countLimit = 24
        cache.setObject(result, forKey: key)
        return result
    }
    var body: some View {
        ZStack {
            Color(white: 0.13)
            if let image { Image(uiImage: image).resizable().scaledToFit() }
            else { TraceShape(points: run.points).stroke(Color.brand, lineWidth: 3).padding() }
        }.aspectRatio(2, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 14))
        .task(id: run.id) { image = await Self.snapshot(run, size: CGSize(width: 800, height: 400)) }
    }
}

struct RouteComparison: View {
    @Environment(DataStore.self) private var store
    let run: RunRecord
    @State private var chosen: UUID?
    var body: some View {
        let candidates = store.route(withID: run.routeID) == nil
            ? store.runs.filter { run.routeID != nil && $0.routeID == run.routeID }
            : store.ghosts(for: run.routeID)
        let others = candidates.filter { $0.startDate < run.startDate }.sorted { $0.startDate > $1.startDate }
        if let reference = others.first(where: { $0.id == chosen }) ?? others.first {
            VStack(alignment: .leading, spacing: 10) {
                Text("Misma ruta").font(.headline)
                Picker("Comparar con", selection: Binding(get: { reference.id }, set: { chosen = $0 })) {
                    ForEach(others) { Text($0.startDate.formatted()).tag($0.id) }
                }
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
                    GridRow { Text("Actividad"); Text("Esta"); Text("Anterior") }.bold()
                    row("Distancia", Formatters.distance(run.distance), Formatters.distance(reference.distance))
                    row("Tiempo", Formatters.clock(run.duration), Formatters.clock(reference.duration))
                    row("Ritmo /km", Formatters.pace(run.averagePaceSecondsPerKm), Formatters.pace(reference.averagePaceSecondsPerKm))
                    row("RPE", run.rpe?.description ?? "—", reference.rpe?.description ?? "—")
                    ForEach(run.splits.filter { $0.distance >= 999 }) { split in
                        if let prior = reference.splits.first(where: { $0.index == split.index && $0.distance >= 999 }) {
                            row("Km \(split.index)", Formatters.clock(split.duration), Formatters.clock(prior.duration))
                        }
                    }
                }.font(.subheadline.monospacedDigit())
                Text("Diferencia de tiempo activo · " + (run.duration < reference.duration ? "−" : "+") + Formatters.clock(abs(run.duration - reference.duration)))
            }
        }
    }
    private func row(_ a: String, _ b: String, _ c: String) -> some View {
        GridRow { Text(a).foregroundStyle(.secondary); Text(b); Text(c) }
    }
}
