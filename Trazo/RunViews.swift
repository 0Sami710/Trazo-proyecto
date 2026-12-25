import SwiftUI
import MapKit
import UIKit

// MARK: - Pestaña "Correr"

struct RunTabView: View {
    @Environment(DataStore.self) private var store
    @Environment(RunTracker.self) private var tracker

    @State private var finishedRun: RunRecord?
    @State private var showShortAlert = false
    @State private var showRecorder = false

    var body: some View {
        NavigationStack {
            Group {
                if tracker.state == .idle {
                    RunHistoryView()
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                NavigationLink { PersonalRecordsView() } label: {
                                    Image(systemName: "trophy.fill").foregroundStyle(.orange)
                                }.accessibilityLabel("Mis récords")
                            }
                        }
                        .safeAreaInset(edge: .bottom) {
                            Button {
                                showRecorder = true
                            } label: {
                                Label("Registrar", systemImage: "plus.circle.fill")
                                    .font(.title3.bold())
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.orange)
                            .padding(.horizontal)
                            .padding(.vertical, 8)
                            .background(.regularMaterial)
                        }
                } else {
                    ActiveRunView { record in
                        handleFinished(record)
                    }
                }
            }
            .navigationTitle("Correr")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $finishedRun) { run in
                RunSummarySheet(run: run)
            }
            .sheet(isPresented: $showRecorder) {
                NavigationStack {
                    RunSetupView()
                        .navigationTitle("Registrar carrera")
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Cerrar") { showRecorder = false }
                            }
                        }
                }
            }
            .onChange(of: tracker.state) {
                if tracker.state != .idle { showRecorder = false }
            }
            .alert("Carrera muy corta", isPresented: $showShortAlert) {
                Button("OK", role: .cancel) { }
            } message: {
                Text("Se recorrieron menos de 50 m, así que no se guardó.")
            }
        }
    }

    private func handleFinished(_ record: RunRecord) {
        if record.distance >= 50 {
            store.addRun(record)
            finishedRun = record
        } else {
            showShortAlert = true
        }
    }
}

// MARK: - Antes de empezar

struct RunSetupView: View {
    @Environment(DataStore.self) private var store
    @Environment(RunTracker.self) private var tracker

    @State private var eventID: UUID?
    @State private var ghostID: UUID?
    @State private var selectedRouteID: UUID?
    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var permission = LocationPermission()

    private var selectedRoute: SavedRoute? {
        store.route(withID: selectedRouteID)
    }

    var body: some View {
        Map(position: $camera) {
            UserAnnotation()

            if let route = selectedRoute {
                MapPolyline(coordinates: route.path.map { $0.clCoordinate })
                    .stroke(Color.brand, lineWidth: 5)
            }
        }
        .mapStyle(MapStyle.standard)
        .mapControls {
            MapUserLocationButton()
            MapCompass()
            MapScaleView()
        }
        .safeAreaInset(edge: .bottom) {
            panel
        }
        .onAppear { permission.request() }
        .onChange(of: selectedRouteID) {
            ghostID = nil
            updateCamera()
        }
    }

    private var panel: some View {
        VStack(spacing: 12) {
            if let snapshot = tracker.recoverableSnapshot {
                VStack(alignment: .leading, spacing: 8) {
                    Label(
                        "Hay una carrera sin terminar (\(Formatters.distance(snapshot.distance)))",
                        systemImage: "exclamationmark.triangle"
                    )
                    .font(.subheadline)

                    HStack {
                        Button("Recuperar") {
                            tracker.recoverSession(history: store.runs)
                        }
                        .buttonStyle(.borderedProminent)

                        Button("Descartar", role: .destructive) {
                            tracker.discardRecoverable()
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            LabeledContent("Ruta") {
                Picker("Ruta", selection: $selectedRouteID) {
                    Text("Sin ruta (carrera libre)").tag(UUID?.none)
                    ForEach(store.routes) { route in
                        Text("\(route.name) · \(Formatters.distance(route.distance))")
                            .tag(Optional(route.id))
                    }
                }.labelsHidden()
            }
            GuidePicker(route: $selectedRouteID, event: $eventID, ghost: $ghostID)
            Button {
                let plan = store.intervalPlan(for: eventID)
                let ghost = store.ghosts(for: selectedRouteID).first { $0.id == ghostID }
                let name = store.workouts.first { $0.id == eventID }?.name
                    ?? store.events.first { $0.id == eventID }?.title
                tracker.start(routeID: selectedRouteID, plan: plan, ghost: ghost, workoutName: name)
            } label: {
                Label("Iniciar", systemImage: "play.fill")
                    .font(.title2.bold())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(tracker.recoverableSnapshot != nil)

            Text("Puedes bloquear el teléfono: la carrera se sigue grabando.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding()
        .background(.regularMaterial)
    }

    private func updateCamera() {
        if let route = selectedRoute {
            camera = .rect(route.cameraRect)
        } else {
            camera = .userLocation(fallback: .automatic)
        }
    }
}

// MARK: - Carrera en curso

struct ActiveRunView: View {
    @Environment(DataStore.self) private var store
    @Environment(RunTracker.self) private var tracker

    let onFinished: (RunRecord) -> Void

    @State private var camera: MapCameraPosition = .userLocation(followsHeading: false, fallback: .automatic)
    @State private var showIntervals = false
    @State private var showFinishDialog = false

    private var plannedRoute: SavedRoute? {
        store.route(withID: tracker.followedRouteID)
    }

    var body: some View {
        VStack(spacing: 0) {
            statsPanel
            warnings
            map
            controls
        }
        .toolbar {
            if tracker.guide.plan != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Intervalos") { showIntervals = true }
                }
            }
        }
        .sheet(isPresented: $showIntervals) {
            IntervalPanel().presentationDetents([.medium, .large])
        }
        .confirmationDialog("¿Finalizar la carrera?", isPresented: $showFinishDialog, titleVisibility: .visible) {
            Button("Finalizar y guardar") {
                finishRun()
            }
            Button("Descartar carrera", role: .destructive) {
                tracker.discard()
            }
            Button("Seguir", role: .cancel) { }
        }
    }

    // MARK: Estadísticas

    private var lastSplitText: String {
        guard let split = tracker.splits.last else { return "--:--" }
        return Formatters.pace(split.paceSecondsPerKm) + " /km"
    }

    private var statsPanel: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let seconds = tracker.activeSeconds(at: context.date)
            let averagePace: Double? = tracker.distance > 0 ? seconds / tracker.distance * 1000 : nil
            let pointIsFresh: Bool = tracker.lastPointDate.map { context.date.timeIntervalSince($0) < 15 } ?? false
            let shownPace: Double? = (tracker.state == .running && pointIsFresh) ? tracker.currentPace : nil
            let gpsIsWeak: Bool = tracker.lastFixDate.map { context.date.timeIntervalSince($0) > 15 } ?? true

            VStack(spacing: 14) {
                if let phase = tracker.guide.label(seconds, tracker.distance) {
                    Text(phase).font(.subheadline.bold()).foregroundStyle(Color.brand).minimumScaleFactor(0.7)
                }
                if let gap = tracker.gap(at: seconds) {
                    Label(gap.text, systemImage: "figure.run").font(.subheadline.bold()).foregroundStyle(gap.color)
                }
                statusLine(isPaused: tracker.state == .paused, gpsIsWeak: gpsIsWeak)

                HStack(alignment: .top) {
                    RunStat(title: "Tiempo", value: Formatters.clock(seconds), large: true)
                    RunStat(title: "Distancia", value: Formatters.distance(tracker.distance), large: true)
                }

                HStack(alignment: .top) {
                    RunStat(title: "Ritmo actual", value: Formatters.pace(shownPace) + " /km")
                    RunStat(title: "Ritmo medio", value: Formatters.pace(averagePace) + " /km")
                }

                HStack(alignment: .top) {
                    RunStat(title: "Desnivel +", value: Formatters.meters(tracker.elevationGain))
                    RunStat(title: "Último km", value: lastSplitText)
                }
            }
            .padding()
        }
    }

    @ViewBuilder
    private func statusLine(isPaused: Bool, gpsIsWeak: Bool) -> some View {
        if isPaused {
            Label("En pausa", systemImage: "pause.circle.fill")
                .font(.subheadline.bold())
                .foregroundStyle(Color.orange)
        } else if gpsIsWeak {
            Label("Buscando señal GPS…", systemImage: "location.slash")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Avisos de permisos

    @ViewBuilder
    private var warnings: some View {
        if tracker.authorization == .denied || tracker.authorization == .restricted {
            VStack(alignment: .leading, spacing: 6) {
                Text("Trazo no tiene permiso de ubicación, así que no puede medir la carrera.")
                    .font(.footnote)
                Button("Abrir Ajustes") {
                    openSettings()
                }
                .font(.footnote.bold())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
            .padding(.bottom, 8)
        } else if !tracker.isPreciseLocation {
            Text("Tienes la ubicación aproximada activada. Activa \"Ubicación precisa\" en Ajustes > Trazo para medir bien.")
                .font(.footnote)
                .foregroundStyle(Color.orange)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal)
                .padding(.bottom, 8)
        }
    }

    // MARK: Mapa

    private var map: some View {
        Map(position: $camera) {
            UserAnnotation()

            if let coordinate = tracker.ghostCoordinate {
                Annotation("Fantasma", coordinate: coordinate, anchor: .bottom) {
                    Image(systemName: "figure.run").font(.headline).foregroundStyle(.white)
                        .padding(7).background(.indigo, in: Circle())
                        .overlay(Circle().stroke(.white, lineWidth: 2)).shadow(radius: 2)
                }
            }

            if let route = plannedRoute {
                MapPolyline(coordinates: route.path.map { $0.clCoordinate })
                    .stroke(Color.blue.opacity(0.55), lineWidth: 5)
            }

            if tracker.points.count > 1 {
                MapPolyline(
                    coordinates: tracker.points.map {
                        CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
                    }
                )
                .stroke(Color.brand, lineWidth: 5)
            }
        }
        .mapStyle(MapStyle.standard)
        .mapControls {
            MapUserLocationButton()
            MapCompass()
            MapScaleView()
        }
    }

    // MARK: Botones

    private var controls: some View {
        HStack(spacing: 12) {
            if tracker.state == .running {
                Button {
                    tracker.pause()
                } label: {
                    Label("Pausa", systemImage: "pause.fill")
                        .font(.title3.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            } else {
                Button {
                    tracker.resume()
                } label: {
                    Label("Reanudar", systemImage: "play.fill")
                        .font(.title3.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button(role: .destructive) {
                    showFinishDialog = true
                } label: {
                    Label("Finalizar", systemImage: "stop.fill")
                        .font(.title3.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
        }
        .padding()
        .background(.regularMaterial)
    }

    // MARK: Acciones

    private func finishRun() {
        if let record = tracker.finish() {
            onFinished(record)
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }
}

// MARK: - Bloque de estadística

private struct RunStat: View {
    let title: String
    let value: String
    var large = false

    var body: some View {
        let font: Font = large ? Font.largeTitle.bold() : Font.title2.bold()
        VStack(spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(font)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
    }
}
