import SwiftUI
import MapKit

// MARK: - Lista de rutas

struct RoutesListView: View {
    @Environment(DataStore.self) private var store
    @State private var showEditor = false

    @State private var training = false
    @State private var draft: SavedWorkout?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Biblioteca", selection: $training) {
                    Text("Rutas").tag(false)
                    Text("Entrenamientos").tag(true)
                }.pickerStyle(.segmented).padding()
                if training {
                    WorkoutLibrary(draft: $draft)
                } else if store.routes.isEmpty {
                    ContentUnavailableView {
                        Label("Sin rutas", systemImage: "map")
                    } description: {
                        Text("Crea tu primera ruta tocando puntos en el mapa.")
                    } actions: {
                        Button("Crear ruta") { showEditor = true }
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    List {
                        ForEach(store.routes) { route in
                            NavigationLink(value: route) {
                                RouteRow(route: route)
                            }
                        }
                        .onDelete { offsets in
                            let toDelete = offsets.map { store.routes[$0] }
                            toDelete.forEach { store.deleteRoute($0) }
                        }
                    }
                }
            }
            .navigationTitle("Rutas")
            .navigationDestination(for: SavedRoute.self) { route in
                RouteDetailView(route: route)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        if training { draft = SavedWorkout() } else { showEditor = true }
                    } label: {
                        Image(systemName: "plus").accessibilityLabel(training ? "Nuevo entrenamiento" : "Nueva ruta")
                    }
                }
            }
            .sheet(item: $draft) { WorkoutEditor(workout: $0) }
            .fullScreenCover(isPresented: $showEditor) {
                RouteEditorView()
            }
        }
    }
}

struct RouteRow: View {
    let route: SavedRoute

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "figure.run")
                .font(.title3)
                .foregroundStyle(Color.white)
                .frame(width: 40, height: 40)
                .background(Circle().fill(Color.brand))

            VStack(alignment: .leading, spacing: 2) {
                Text(route.name)
                    .font(.headline)
                Text("\(Formatters.distance(route.distance)) · \(route.createdAt.formatted(date: .abbreviated, time: .omitted))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Detalle de ruta

struct RouteDetailView: View {
    @Environment(DataStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let route: SavedRoute

    @State private var showPlanner = false
    @State private var confirmDelete = false
    @State private var elevation: ElevationStats?
    @State private var elevationFailed = false

    init(route: SavedRoute) {
        self.route = route
        _elevation = State(initialValue: route.elevation)
    }

    var body: some View {
        VStack(spacing: 0) {
            Map(initialPosition: .rect(route.cameraRect)) {
                MapPolyline(coordinates: route.path.map { $0.clCoordinate })
                    .stroke(Color.brand, lineWidth: 5)

                Annotation("Salida", coordinate: route.startCoordinate) {
                    WaypointPin(kind: .start)
                }
                .annotationTitles(.hidden)

                Annotation("Meta", coordinate: route.endCoordinate) {
                    WaypointPin(kind: .end)
                }
                .annotationTitles(.hidden)
            }
            .mapStyle(MapStyle.standard)
            .mapControls {
                MapCompass()
                MapScaleView()
            }

            VStack(spacing: 16) {
                HStack(alignment: .top) {
                    StatTile(title: "Distancia", value: Formatters.distance(route.distance))
                    StatTile(title: "Tiempo est.", value: Formatters.duration(minutes: route.estimatedMinutes))
                    StatTile(title: "Creada", value: route.createdAt.formatted(date: .abbreviated, time: .omitted))
                }

                elevationSection

                Button {
                    showPlanner = true
                } label: {
                    Label("Planificar entrenamiento", systemImage: "calendar.badge.plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            .padding()
            .background(.regularMaterial)
        }
        .navigationTitle(route.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Label("Eliminar ruta", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .confirmationDialog("¿Eliminar esta ruta?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Eliminar", role: .destructive) {
                store.deleteRoute(route)
                dismiss()
            }
            Button("Cancelar", role: .cancel) { }
        }
        .sheet(isPresented: $showPlanner) {
            EventEditorView(
                initialDate: (Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()).at(hour: 7),
                routeID: route.id,
                distanceKm: route.distanceKmRounded
            )
        }
        .task {
            await loadElevationIfNeeded()
        }
    }

    // MARK: - Altimetría

    @ViewBuilder
    private var elevationSection: some View {
        if let elevation {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    StatTile(title: "Desnivel +", value: Formatters.meters(elevation.gain))
                    StatTile(title: "Desnivel −", value: Formatters.meters(elevation.loss))
                    StatTile(title: "Altura máx.", value: Formatters.meters(elevation.maxElevation))
                }

                ElevationChartView(points: elevation.profile)
                    .frame(height: 70)

                Text(elevation.fromSensors
                     ? "Datos medidos con los sensores del iPhone."
                     : "Elevación del terreno: Copernicus DEM vía Open-Meteo. Es aproximada (resolución de ~90 m).")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        } else if elevationFailed {
            Text("Altimetría no disponible (sin conexión).")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: 8) {
                ProgressView()
                Text("Calculando altimetría…")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Las rutas antiguas no tienen altimetría: se calcula una vez y se guarda.
    private func loadElevationIfNeeded() async {
        guard elevation == nil else { return }
        elevationFailed = false
        do {
            let stats = try await ElevationService.stats(for: route.path)
            elevation = stats
            store.setElevation(stats, forRouteID: route.id)
        } catch {
            elevationFailed = true
        }
    }
}
