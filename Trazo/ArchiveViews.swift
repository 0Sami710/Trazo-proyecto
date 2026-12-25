import SwiftUI
import UniformTypeIdentifiers
import MapKit

struct RunArchive: Codable {
    var version = 1
    let routes: [SavedRoute]
    let events: [PlannedEvent]
    let runs: [RunRecord]
    let goal: Double?
    var workouts: [SavedWorkout]? = nil
    var valid: Bool {
        guard version == 1, (workouts ?? []).allSatisfy({ $0.valid }), routes.allSatisfy({ $0.distance >= 0 && $0.distance < 1e9 && $0.path.allSatisfy { CLLocationCoordinate2DIsValid($0.clCoordinate) } }),
              events.allSatisfy({ $0.intervals?.valid ?? true }) else { return false }
        return runs.allSatisfy { run in
            (run.intervalReport?.plan.valid ?? true) && run.duration > 0 && run.duration < 1e9 && run.distance > 0 && run.distance < 1e9 &&
            (1...10).contains(run.rpe ?? 7) && run.points.allSatisfy { abs($0.latitude) <= 90 && abs($0.longitude) <= 180 && $0.distance >= 0 && $0.time >= 0 }
        }
    }
}

struct ExportFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json, .data, .png, UTType(filenameExtension: "gpx") ?? .data] }
    let bytes: Data
    init(_ data: Data) { bytes = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        bytes = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: bytes) }
}

struct BackupPanel: View {
    @Environment(DataStore.self) private var store
    @State private var document: ExportFile?
    @State private var saving = false
    @State private var importing = false
    @State private var pending: RunArchive?
    @State private var message = ""
    @AppStorage("lastExport") private var last = 0.0
    var body: some View {
        Form {
            Section("Datos de Trazo") {
                Text("\(store.runs.count) carreras · \(store.routes.count) rutas · \(store.events.count) eventos · \(store.workouts.count) entrenamientos")
                Button("Exportar copia completa") {
                    do {
                        let archive = RunArchive(routes: store.routes, events: store.events, runs: store.runs, goal: UserDefaults.standard.object(forKey: "weeklyGoal") as? Double ?? 40, workouts: store.workouts)
                        document = ExportFile(try JSONEncoder().encode(archive))
                        saving = true
                    } catch { message = error.localizedDescription }
                }
                Button("Restaurar desde Archivos") { importing = true }
                if last > 0 { Text("Última exportación · " + Date(timeIntervalSince1970: last).formatted()) }
            }
            Text("La copia contiene recorridos GPS. Al restaurar se añaden los datos que faltan y se conservan los elementos locales con el mismo identificador.")
            if !message.isEmpty { Text(message) }
        }
        .navigationTitle("Datos y respaldo")
        .fileExporter(isPresented: $saving, document: document, contentType: .json, defaultFilename: "Trazo-\(Int(Date().timeIntervalSince1970))") { result in
            do { _ = try result.get(); last = Date().timeIntervalSince1970; message = "Copia guardada" }
            catch { message = error.localizedDescription }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let archive = try JSONDecoder().decode(RunArchive.self, from: Data(contentsOf: url))
                guard archive.valid else { throw CocoaError(.fileReadCorruptFile) }
                pending = archive
            } catch { message = "No se pudo leer la copia. " + error.localizedDescription }
        }
        .alert("Restaurar copia", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), presenting: pending) { archive in
            Button("Importar") {
                do { try store.restore(archive); message = "Copia integrada" }
                catch { message = "Restauración incompleta. " + error.localizedDescription }
            }
            Button("Cancelar", role: .cancel) {}
        } message: { archive in
            Text("\(archive.runs.count) carreras, \(archive.routes.count) rutas y \(archive.events.count) eventos. Se recuperará también la meta semanal guardada.")
        }
    }
}

struct ActivityShare: View {
    let run: RunRecord
    let awards: [Award]
    @State private var transparent = false
    @State private var image: UIImage?
    @State private var failed = false
    @State private var gpx: ExportFile?
    @State private var exporting = false
    @State private var errorText = ""
    private var track: Data {
        let iso = ISO8601DateFormatter()
        var xml = #"<?xml version="1.0" encoding="UTF-8"?><gpx version="1.1" creator="Trazo" xmlns="http://www.topografix.com/GPX/1/1"><trk><name>Trazo</name><trkseg>"#
        for p in run.points {
            xml += "<trkpt lat=\"\(p.latitude)\" lon=\"\(p.longitude)\">"
            if let h = p.altitude { xml += "<ele>\(h)</ele>" }
            xml += "<time>\(iso.string(from: run.startDate.addingTimeInterval(p.elapsed ?? p.time)))</time></trkpt>"
        }
        return Data((xml + "</trkseg></trk></gpx>").utf8)
    }
    private var poster: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("TRAZO", systemImage: "figure.run").font(.title.bold()).foregroundStyle(Color.brand)
            Text(run.startDate.formatted(date: .long, time: .omitted)).font(.headline)
            Spacer()
            if let image, !transparent {
                Image(uiImage: image).resizable().scaledToFill().frame(width: 312, height: 280).clipped().clipShape(RoundedRectangle(cornerRadius: 20))
            } else {
                TraceShape(points: run.points).stroke(Color.brand, style: StrokeStyle(lineWidth: 4, lineJoin: .round)).frame(height: 260)
            }
            Spacer()
            Text(Formatters.distance(run.distance)).font(.system(size: 48, weight: .black, design: .rounded))
            Text(Formatters.clock(run.duration) + "   ·   " + Formatters.pace(run.averagePaceSecondsPerKm) + " /km").font(.title2.bold())
            if let e = run.elevation { Text("↑ " + Formatters.meters(e.gain)) }
            if let a = awards.first { Label("\(awards.count) logros · " + a.title, systemImage: "medal.fill").font(.caption.bold()) }
        }
        .padding(24).frame(width: 360, height: 640, alignment: .leading)
        .foregroundStyle(.white).background(transparent ? Color.clear : Color(white: 0.08))
    }
    var body: some View {
        ScrollView {
            Toggle("Fondo transparente", isOn: $transparent)
            poster.scaleEffect(0.72).frame(width: 260, height: 462).background(Color.gray)
            if failed { Text("Mapa sin conexión. Se usará la silueta del recorrido.") }
            if transparent || image != nil || failed {
                if let output = render() {
                    ShareLink(item: Image(uiImage: output), preview: SharePreview("Trazo", image: Image(uiImage: output))) {
                        Label("Compartir imagen", systemImage: "square.and.arrow.up")
                    }.buttonStyle(.borderedProminent)
                }
            } else { ProgressView("Preparando mapa") }
            Button("Exportar GPX") { gpx = ExportFile(track); exporting = true }.padding()
            Text(errorText)
        }.padding().navigationTitle("Compartir")
        .task { image = await RoutePreview.snapshot(run, size: CGSize(width: 624, height: 560)); failed = image == nil }
        .fileExporter(isPresented: $exporting, document: gpx, contentType: UTType(filenameExtension: "gpx") ?? .data, defaultFilename: "Trazo.gpx") { result in
            if case .failure(let error) = result { errorText = error.localizedDescription }
        }
    }
    @MainActor private func render() -> UIImage? {
        let renderer = ImageRenderer(content: poster)
        renderer.scale = 3
        return renderer.uiImage
    }
}
