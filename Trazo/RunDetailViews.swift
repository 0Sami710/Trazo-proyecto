import SwiftUI
import MapKit

// MARK: - Historial

struct RunHistoryView: View {
    @Environment(DataStore.self) private var store

    var body: some View {
        Group {
            if store.runs.isEmpty {
                ContentUnavailableView(
                    "Sin carreras",
                    systemImage: "figure.run",
                    description: Text("Tus carreras grabadas aparecerán aquí.")
                )
            } else {
                List {
                    NavigationLink {
                        PersonalRecordsView()
                    } label: {
                        Label("Mis récords", systemImage: "trophy")
                    }
                    ForEach(store.runs) { run in
                        NavigationLink {
                            RunDetailView(run: run)
                        } label: {
                            RunRow(run: run)
                        }
                    }
                    .onDelete { offsets in
                        let toDelete = offsets.map { store.runs[$0] }
                        toDelete.forEach { store.deleteRun($0) }
                    }
                }
            }
        }
        .navigationTitle("Historial")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct RunRow: View {
    @Environment(DataStore.self) private var store
    let run: RunRecord
    var tint: Color = Color.brand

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
                let count = PersonalRecords.marks(store.runs).filter { $0.run.id == run.id }.count
                metric("Récords", String(count))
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

    var body: some View {
        let coordinates = run.points.map {
            CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
        }

        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Map(position: $camera) {
                    if coordinates.count > 1 {
                        MapPolyline(coordinates: coordinates)
                            .stroke(Color.brand, lineWidth: 5)
                    }
                    if let mark = selectedMark, mark.coordinates.count > 1 {
                        MapPolyline(coordinates: mark.coordinates)
                            .stroke(Color.yellow, lineWidth: 8)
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
                .onAppear { camera = .rect(mapRect) }

                statsGrid

                if showAchievements {
                    AchievementSection(run: run) { mark in
                        selectedMark = mark
                        let route = SavedRoute(name: "", path: mark.coordinates.map { Coordinate($0) }, distance: mark.distance)
                        camera = .rect(route.cameraRect)
                        withAnimation { proxy.scrollTo("runMap", anchor: .top) }
                    }
                }
                RPEEditor(runID: run.id)

                elevationSection
                PaceChartView(run: run)

                splitsSection

                saveRouteButton
            }
            .padding()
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
    private var elevationSection: some View {
        if let elevation = run.elevation {
            VStack(alignment: .leading, spacing: 6) {
                Text("Altimetría")
                    .font(.headline)

                ElevationChartView(points: elevation.profile, totalDistance: run.distance)
                    .frame(height: 90)

                Text(run.usedBarometer
                     ? "Medida con el barómetro del iPhone."
                     : "Medida solo con el GPS; puede ser menos precisa.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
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
