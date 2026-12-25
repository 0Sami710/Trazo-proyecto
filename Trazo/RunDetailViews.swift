import SwiftUI
import MapKit

// MARK: - Historial

struct RunHistoryView: View {
    @Environment(DataStore.self) private var store

    var body: some View {
        List {
            Section { WeekPanel() }
            Section { LoadPanel(runs: store.runs) }
            Section {
                NavigationLink { PersonalRecordsView() } label: { Label("Mis récords", systemImage: "trophy") }
                NavigationLink { BackupPanel() } label: { Label("Datos y respaldo", systemImage: "externaldrive") }
            }
            Section("Historial") {
                if store.runs.isEmpty { Text("Usa Registrar para guardar tu primera carrera.") }
                ForEach(store.runs) { run in
                    NavigationLink { RunDetailView(run: run) } label: {
                        RunRow(run: run, preview: true)
                    }
                }.onDelete { offsets in
                    let items = offsets.map { store.runs[$0] }
                    items.forEach { store.deleteRun($0) }
                }
            }
        }.listStyle(.insetGrouped)
    }
}

struct RunRow: View {
    @Environment(DataStore.self) private var store
    let run: RunRecord
    var tint: Color = Color.brand
    var preview = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Carrera del \(run.startDate.formatted(date: .abbreviated, time: .omitted))")
                .font(.headline)
            HStack(alignment: .top) {
                metric("Distancia", Formatters.distance(run.distance))
                Spacer()
                metric("Ritmo", Formatters.pace(run.averagePaceSecondsPerKm) + " /km")
                Spacer()
                metric("Tiempo", Formatters.clock(run.duration))
                Spacer()
                metric("Logros", String(store.medals.earned[run.id]?.count ?? 0))
            }
            if preview {
                if let award = store.medals.earned[run.id]?.first {
                    VStack(alignment: .leading) {
                        Label(award.title, systemImage: "medal.fill").font(.subheadline.bold()).foregroundStyle(award.color)
                        if let gain = award.improvement {
                            Text("↓ " + Formatters.clock(gain) + " frente a la marca anterior").font(.caption).foregroundStyle(.green)
                        }
                    }.padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
                }
                RoutePreview(run: run)
            }
        }
        .padding(.vertical, 8)
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.subheadline.bold()).monospacedDigit()
        }
    }
}

// MARK: - Resumen al terminar (hoja)

struct RunSummarySheet: View {
    @Environment(DataStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let run: RunRecord

    var body: some View {
        NavigationStack {
            RunDetailView(run: run, showAchievements: true)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Listo") { dismiss() }
                    }
                }
        }
    }
}

// MARK: - Detalle de una carrera

struct RunDetailView: View {
    @Environment(DataStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let run: RunRecord
    var showAchievements = true
    var initialMark: PersonalMark? = nil
    @State private var selectedPoint: RunPoint?
    @State private var mode = 0
    @State private var parts: [TracePart] = []
    @State private var selectedMark: PersonalMark?
    @State private var camera: MapCameraPosition = .automatic

    @State private var showNameAlert = false
    @State private var routeName = ""
    @State private var savedAsRoute = false
    @State private var confirmDelete = false

    private var defaultRouteName: String {
        "Carrera del \(run.startDate.formatted(.dateTime.day().month(.abbreviated)))"
    }

    private var mapRect: MKMapRect {
        SavedRoute(name: "", path: run.path, distance: run.distance).cameraRect
    }

    private var routeMap: some View {
        let coordinates = run.points.map {
            CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
        }
        return Group {
                Picker("Mapa", selection: $mode) {
                    Text("Recorrido").tag(0)
                    Text("Ritmo").tag(1)
                    Text("Altitud").tag(2)
                }.pickerStyle(.segmented)
                Map(position: $camera) {
                    if mode != 0 && !parts.isEmpty {
                        ForEach(parts) { part in
                            MapPolyline(coordinates: part.path)
                                .stroke(part.color(mode, average: run.averagePaceSecondsPerKm ?? 0, low: run.elevation?.minElevation ?? 0, high: run.elevation?.maxElevation ?? 1), lineWidth: 6)
                        }
                    } else if coordinates.count > 1 {
                        MapPolyline(coordinates: coordinates)
                            .stroke(Color.brand, lineWidth: 5)
                    }
                    if let mark = selectedMark, mark.coordinates.count > 1 {
                        MapPolyline(coordinates: mark.coordinates)
                            .stroke(Color.yellow, lineWidth: 8)
                    }

                    if let p = selectedPoint {
                        Marker("Punto", coordinate: CLLocationCoordinate2D(latitude: p.latitude, longitude: p.longitude)).tint(.purple)
                    }
                    if let first = coordinates.first {
                        Annotation("Salida", coordinate: first) {
                            WaypointPin(kind: .start)
                        }
                        .annotationTitles(.hidden)
                    }

                    if let last = coordinates.last {
                        Annotation("Meta", coordinate: last) {
                            WaypointPin(kind: .end)
                        }
                        .annotationTitles(.hidden)
                    }
                }
                .mapStyle(MapStyle.standard)
                .frame(height: 260)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .id("runMap")
                .onAppear {
                    parts = TracePart.build(run)
                    if selectedMark == nil { selectedMark = initialMark }
                    if let mark = selectedMark {
                        camera = .rect(SavedRoute(name: "", path: mark.coordinates.map { Coordinate($0) }, distance: mark.distance).cameraRect)
                    } else { camera = .rect(mapRect) }
                }
                if mode != 0 {
                    HStack {
                        Text(mode == 1 ? "Más lento" : "Menor altura")
                        ForEach(TracePart.palette.indices, id: \.self) { i in
                            Capsule().fill(TracePart.palette[i]).frame(height: 6)
                        }
                        Text(mode == 1 ? "Más rápido" : "Mayor altura")
                    }.font(.caption)
                    Text(mode == 1 ? "Respecto al ritmo medio · gris sin datos" : "Según la altitud del recorrido · gris sin datos").font(.caption2)
                }
                if selectedMark != nil {
                    Button("Ver recorrido completo") { selectedMark = nil; camera = .rect(mapRect) }
                }
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                routeMap
                NavigationLink { ActivityShare(run: run, awards: store.medals.earned[run.id] ?? []) } label: {
                    Label("Compartir imagen o GPX", systemImage: "square.and.arrow.up")
                }

                statsGrid

                if showAchievements {
                    AchievementSection(run: run) { mark in
                        selectedPoint = nil
                        selectedMark = mark
                        let route = SavedRoute(name: "", path: mark.coordinates.map { Coordinate($0) }, distance: mark.distance)
                        camera = .rect(route.cameraRect)
                        withAnimation { proxy.scrollTo("runMap", anchor: .top) }
                    }
                }
                RPEEditor(runID: run.id)

                RunProfiles(run: run, parts: parts, selected: $selectedPoint)
                RouteComparison(run: run)

                splitsSection

                saveRouteButton
            }
            .padding()
        }
        }
        .overlay(alignment: .topTrailing) {
            if let p = selectedPoint {
                let center = CLLocationCoordinate2D(latitude: p.latitude, longitude: p.longitude)
                Map(position: .constant(.region(MKCoordinateRegion(center: center, latitudinalMeters: 450, longitudinalMeters: 450))), interactionModes: []) {
                    Marker("Km " + Formatters.kmText(p.distance / 1000), coordinate: center).tint(.purple)
                }
                .frame(width: 158, height: 130).clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(alignment: .topTrailing) {
                    Button { selectedPoint = nil } label: { Image(systemName: "xmark.circle.fill").font(.title2).padding(5) }
                }.padding(8)
            }
        }
        .navigationTitle(run.startDate.formatted(date: .abbreviated, time: .shortened))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Label("Eliminar carrera", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .confirmationDialog("¿Eliminar esta carrera?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Eliminar", role: .destructive) {
                store.deleteRun(run)
                dismiss()
            }
            Button("Cancelar", role: .cancel) { }
        }
        .alert("Nombre de la ruta", isPresented: $showNameAlert) {
            TextField("Nombre", text: $routeName)
            Button("Guardar") { saveAsRoute() }
            Button("Cancelar", role: .cancel) { }
        }
    }

    // MARK: Secciones

    private var statsGrid: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 3),
            alignment: .leading,
            spacing: 14
        ) {
            StatTile(title: "Distancia", value: Formatters.distance(run.distance))
            StatTile(title: "Tiempo", value: Formatters.clock(run.duration))
            StatTile(title: "Ritmo medio", value: Formatters.pace(run.averagePaceSecondsPerKm) + " /km")

            if let elevation = run.elevation {
                StatTile(title: "Desnivel +", value: Formatters.meters(elevation.gain))
                StatTile(title: "Desnivel −", value: Formatters.meters(elevation.loss))
                StatTile(title: "Altura máx.", value: Formatters.meters(elevation.maxElevation))
            }
        }
    }

    @ViewBuilder
    private var splitsSection: some View {
        if !run.splits.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Parciales por km")
                    .font(.headline)

                ForEach(run.splits) { split in
                    splitRow(split)
                }
            }
        }
    }

    private func splitRow(_ split: RunSplit) -> some View {
        let fullSplits = run.splits.filter { $0.distance >= 999 }
        let fastest = fullSplits.map { $0.paceSecondsPerKm }.min() ?? split.paceSecondsPerKm
        let ratio: Double = split.paceSecondsPerKm > 0 ? min(1, fastest / split.paceSecondsPerKm) : 0
        let label = split.distance >= 999
            ? "Km \(split.index)"
            : "Resto (\(Formatters.distance(split.distance)))"
        let barWidth = max(8, CGFloat(120 * ratio))

        return HStack {
            Text(label)
                .font(.subheadline)
                .frame(width: 120, alignment: .leading)

            Capsule()
                .fill(Color.brand)
                .frame(width: barWidth, height: 8)

            Spacer()

            Text(Formatters.pace(split.paceSecondsPerKm) + " /km")
                .font(.subheadline.monospacedDigit())
        }
    }

    @ViewBuilder
    private var saveRouteButton: some View {
        if run.routeID == nil && run.points.count > 1 {
            Button {
                routeName = defaultRouteName
                showNameAlert = true
            } label: {
                Label(
                    savedAsRoute ? "Guardada en Rutas" : "Guardar recorrido como ruta",
                    systemImage: savedAsRoute ? "checkmark.circle" : "map"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(savedAsRoute)
        }
    }

    // MARK: Acciones

    private func saveAsRoute() {
        let trimmed = routeName.trimmingCharacters(in: .whitespacesAndNewlines)
        let route = SavedRoute(
            name: trimmed.isEmpty ? defaultRouteName : trimmed,
            path: PathSimplifier.decimate(run.path, minSpacing: 8),
            distance: run.distance,
            elevation: run.elevation
        )
        store.addRoute(route)
        savedAsRoute = true
    }
}
