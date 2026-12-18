import SwiftUI
import MapKit

struct RouteEditorView: View {
    @Environment(DataStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var draft = RouteDraft()
    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var useSatellite = false
    @State private var searchText = ""
    @State private var showNameAlert = false
    @State private var routeName = ""
    @State private var permission = LocationPermission()

    private struct Pin: Identifiable {
        let id: Int
        let title: String
        let coordinate: CLLocationCoordinate2D
        let kind: WaypointPin.Kind
    }

    private var pins: [Pin] {
        let points = draft.waypoints
        return points.enumerated().map { index, point in
            let kind: WaypointPin.Kind
            if index == 0 {
                kind = .start
            } else if index == points.count - 1 {
                kind = .end
            } else {
                kind = .middle
            }
            let title: String = "Punto " + String(index + 1)
            return Pin(id: index, title: title, coordinate: point.clCoordinate, kind: kind)
        }
    }

    private var defaultName: String {
        "Ruta del \(Date().formatted(.dateTime.day().month(.abbreviated)))"
    }

    var body: some View {
        NavigationStack {
            MapReader { proxy in
                Map(position: $camera) {
                    UserAnnotation()

                    if draft.path.count > 1 {
                        MapPolyline(coordinates: draft.path.map { $0.clCoordinate })
                            .stroke(Color.brand, lineWidth: 5)
                    }

                    ForEach(pins) { pin in
                        Annotation(pin.title, coordinate: pin.coordinate) {
                            WaypointPin(kind: pin.kind)
                        }
                        .annotationTitles(.hidden)
                    }
                }
                .mapStyle(useSatellite ? MapStyle.hybrid : MapStyle.standard)
                .mapControls {
                    MapUserLocationButton()
                    MapCompass()
                    MapScaleView()
                }
                .onTapGesture { screenPoint in
                    if let coordinate = proxy.convert(screenPoint, from: .local) {
                        Task { await draft.addPoint(coordinate) }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                controlPanel
            }
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Buscar lugar"
            )
            .onSubmit(of: .search) {
                Task { await searchPlace() }
            }
            .navigationTitle("Nueva ruta")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        useSatellite.toggle()
                    } label: {
                        Image(systemName: useSatellite ? "map" : "globe.europe.africa")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        routeName = defaultName
                        showNameAlert = true
                    }
                    .disabled(draft.path.count < 2 || draft.isLoading)
                }
            }
            .alert("Nombre de la ruta", isPresented: $showNameAlert) {
                TextField("Nombre", text: $routeName)
                Button("Guardar") { saveRoute() }
                Button("Cancelar", role: .cancel) { }
            }
            .onAppear { permission.request() }
            .onChange(of: draft.waypoints.count) { oldValue, newValue in
                if newValue > oldValue {
                    Feedback.pointAdded()
                }
            }
            .task(id: draft.segments.count) {
                await draft.refreshElevation()
            }
        }
    }

    // MARK: - Panel inferior

    private var controlPanel: some View {
        VStack(spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Formatters.distance(draft.distance))
                        .font(.title.bold())
                        .monospacedDigit()
                    Text(draft.waypoints.isEmpty
                         ? "Toca el mapa para empezar"
                         : "\(draft.waypoints.count) puntos")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    elevationLine
                }

                Spacer()

                if draft.isLoading {
                    ProgressView()
                }

                Button {
                    draft.undo()
                    Feedback.pointRemoved()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .buttonStyle(.bordered)
                .disabled(draft.waypoints.isEmpty || draft.isLoading)

                Button(role: .destructive) {
                    draft.clear()
                    Feedback.routeCleared()
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.bordered)
                .disabled(draft.waypoints.isEmpty || draft.isLoading)
            }

            if let elevation = draft.elevation, draft.path.count > 1 {
                ElevationChartView(points: elevation.profile)
                    .frame(height: 56)
            }

            Toggle("Ajustar a calles y senderos", isOn: $draft.snapToRoads)

            if let notice = draft.notice {
                Text(notice)
                    .font(.footnote)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding()
        .background(.regularMaterial)
    }

    @ViewBuilder
    private var elevationLine: some View {
        if let elevation = draft.elevation, draft.path.count > 1 {
            Text("↑ \(Formatters.meters(elevation.gain))   ↓ \(Formatters.meters(elevation.loss))")
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
        } else if draft.path.count > 1 {
            Text(draft.elevationUnavailable
                 ? "Altimetría no disponible (sin conexión)"
                 : "Calculando desnivel…")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Acciones

    private func saveRoute() {
        let trimmed = routeName.trimmingCharacters(in: .whitespacesAndNewlines)
        // Solo se guarda la altimetría si corresponde a la ruta tal como está ahora.
        let currentElevation = draft.elevationSegmentCount == draft.segments.count ? draft.elevation : nil
        let route = SavedRoute(
            name: trimmed.isEmpty ? defaultName : trimmed,
            path: draft.path,
            distance: draft.distance,
            elevation: currentElevation
        )
        store.addRoute(route)
        Feedback.routeSaved()
        dismiss()
    }

    private func searchPlace() async {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query

        if let response = try? await MKLocalSearch(request: request).start(),
           let item = response.mapItems.first {
            camera = .region(
                MKCoordinateRegion(
                    center: item.placemark.coordinate,
                    latitudinalMeters: 4000,
                    longitudinalMeters: 4000
                )
            )
        }
    }
}
