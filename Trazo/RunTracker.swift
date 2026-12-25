import Foundation
import CoreLocation
import CoreMotion
import Observation

enum RunState: Equatable {
    case idle, running, paused
}

struct PausedInterval: Codable {
    var start: Date
    var end: Date
}

/// Copia de la carrera en curso. Se guarda cada pocos segundos para poder recuperarla si la app se cierra.
struct RunSnapshot: Codable {
    var startDate: Date
    var savedAt: Date
    var pausedIntervals: [PausedInterval]
    var pauseStart: Date?
    var points: [RunPoint]
    var splits: [RunSplit]
    var distance: Double
    var lastSplitTime: Double
    var routeID: UUID?
    var baroPoints: Int
    var guide: SessionGuide? = nil
}

// MARK: - Ubicación (también con la pantalla apagada)

/// Envuelve el CLLocationManager. Para seguir recibiendo ubicación en segundo plano la app declara
/// el modo "location" en su Info.plist y aquí se activa `allowsBackgroundLocationUpdates`.
final class LocationRecorder: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()

    var onLocations: (@MainActor ([CLLocation]) -> Void)?
    var onAuthorization: (@MainActor (CLAuthorizationStatus, Bool) -> Void)?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.activityType = .fitness
        manager.distanceFilter = kCLDistanceFilterNone
        manager.pausesLocationUpdatesAutomatically = false
    }

    func start() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.startUpdatingLocation()
    }

    func stop() {
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        manager.showsBackgroundLocationIndicator = false
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in
            self.onLocations?(locations)
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        let precise = manager.accuracyAuthorization == .fullAccuracy
        Task { @MainActor in
            self.onAuthorization?(status, precise)
        }
    }
}

// MARK: - Seguimiento de la carrera

@MainActor
@Observable
final class RunTracker {

    static var shared: RunTracker?

    private struct PaceSample {
        var time: Double
        var distance: Double
    }

    // Estado que muestra la pantalla
    private(set) var state: RunState = .idle
    private(set) var distance: Double = 0                  // metros
    private(set) var points: [RunPoint] = []
    private(set) var splits: [RunSplit] = []
    private(set) var currentPace: Double?                  // segundos por km
    private(set) var lastFixDate: Date?                    // última lectura de GPS válida
    private(set) var lastPointDate: Date?                  // último punto agregado al recorrido
    private(set) var elevationGain: Double = 0             // desnivel positivo en vivo (m)
    private(set) var followedRouteID: UUID?
    private(set) var authorization: CLAuthorizationStatus = .notDetermined
    private(set) var isPreciseLocation = true
    private(set) var recoverableSnapshot: RunSnapshot?

    // Reloj (el tiempo de pausa no cuenta)
    private(set) var startDate = Date()
    private(set) var pausedIntervals: [PausedInterval] = []
    private(set) var pauseStart: Date?

    // Internos (la pantalla no necesita observarlos)
    @ObservationIgnored private var recorder: LocationRecorder?
    @ObservationIgnored private let altimeter = CMAltimeter()
    @ObservationIgnored private var lastAccepted: CLLocation?
    @ObservationIgnored private var lastSplitTime: Double = 0
    @ObservationIgnored private var paceSamples: [PaceSample] = []
    @ObservationIgnored private var latestRelativeAltitude: Double?
    @ObservationIgnored private var anchorAltitude: Double?
    @ObservationIgnored private var baroPoints = 0
    @ObservationIgnored private var gainReference: Double?
    @ObservationIgnored private var lastSnapshotDate = Date.distantPast
    @ObservationIgnored private var lastActivityUpdateDate = Date.distantPast
    @ObservationIgnored private let snapshotURL: URL

    init() {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        snapshotURL = base.appendingPathComponent("trazo-run-session.json")
        loadSnapshot()
    }

    // MARK: - Control

    private(set) var guide = SessionGuide()
    private(set) var ghostCoordinate: CLLocationCoordinate2D?

    func gap(at time: Double) -> GhostGap? {
        ghost?.comparison(time: time, meters: distance, point: points.last)
    }

    func changeInterval(expected: Int, finish: Bool) {
        guard state != .idle else { return }
        let now = activeSeconds(at: Date())
        guard guide.skip(at: now, meters: distance, expected: expected, finish: finish) else { return }
        Feedback.kilometerCompleted()
        publishActivityUpdate()
        saveSnapshot(force: true)
    }
    private var ghost: RunRecord?
    @ObservationIgnored private var phaseClock: Task<Void, Never>?

    private func tickGuide() {
        guard state == .running, guide.plan != nil || ghost != nil else { return }
        let now = Date()
        if let ghost { ghostCoordinate = ghost.position(at: activeSeconds(at: now)) }
        if guide.advance(activeSeconds(at: now), distance) {
            Feedback.kilometerCompleted()
            publishActivityUpdate()
            saveSnapshot(force: true)
        } else if now.timeIntervalSince(lastActivityUpdateDate) >= 5 {
            publishActivityUpdate()
        }
    }

    func start(routeID: UUID?, plan: IntervalPlan? = nil, ghost: RunRecord? = nil, workoutName: String? = nil) {
        guard state == .idle else { return }
        resetSession()
        deleteSnapshotFile()
        recoverableSnapshot = nil
        guide = SessionGuide(plan: plan, ghostID: ghost?.id, workoutName: workoutName)
        _ = guide.advance(0, 0)
        self.ghost = ghost
        ghostCoordinate = ghost?.position(at: 0)
        followedRouteID = routeID
        startDate = Date()
        state = .running
        let activityState = liveActivityState()
        let activityStartDate = startDate
        Task { await RunActivityService.start(state: activityState, startedAt: activityStartDate) }
        startSensors()
        saveSnapshot(force: true)
        Feedback.runStarted()
    }

    func pause() {
        guard state == .running else { return }
        pauseStart = Date()
        currentPace = nil
        state = .paused
        publishActivityUpdate()
        saveSnapshot(force: true)
        Feedback.runPaused()
    }

    func resume() {
        guard state == .paused else { return }
        if let start = pauseStart {
            pausedIntervals.append(PausedInterval(start: start, end: Date()))
        }
        pauseStart = nil
        // El primer punto tras la pausa no suma distancia respecto al anterior.
        lastAccepted = nil
        paceSamples = []
        currentPace = nil
        state = .running
        publishActivityUpdate()
        if recorder == nil {
            startSensors()
        }
        saveSnapshot(force: true)
        Feedback.runResumed()
    }

    /// Termina la carrera y devuelve el resultado. Quien lo llame decide si lo guarda.
    func finish() -> RunRecord? {
        guard state != .idle else { return nil }

        let endDate = Date()
        if let start = pauseStart {
            pausedIntervals.append(PausedInterval(start: start, end: endDate))
            pauseStart = nil
        }
        let duration = activeSeconds(at: endDate)

        var finalSplits = splits
        let remaining = distance - Double(splits.count) * 1000
        if remaining >= 50 {
            finalSplits.append(
                RunSplit(
                    index: splits.count + 1,
                    distance: remaining,
                    duration: max(0, duration - lastSplitTime)
                )
            )
        }

        let usedBarometer = !points.isEmpty && baroPoints * 2 > points.count
        let withAltitude = points.filter { $0.altitude != nil }
        var stats: ElevationStats?
        if withAltitude.count >= 3 {
            stats = ElevationAnalyzer.makeStats(
                distances: withAltitude.map { $0.distance },
                elevations: withAltitude.compactMap { $0.altitude },
                threshold: usedBarometer ? 2 : 5,
                smoothingWindow: usedBarometer ? 3 : 7,
                fromSensors: true
            )
        }

        _ = guide.advance(duration, distance)
        let record = RunRecord(
            startDate: startDate,
            duration: duration,
            distance: distance,
            points: points,
            splits: finalSplits,
            elevation: stats,
            routeID: followedRouteID,
            usedBarometer: usedBarometer,
            elapsedDuration: endDate.timeIntervalSince(startDate),
            intervalReport: guide.report
        )

        let finalActivityState = liveActivityState(isPaused: false)
        Task { await RunActivityService.finish(state: finalActivityState) }
        endSession()
        Feedback.runFinished()
        return record
    }

    func discard() {
        guard state != .idle else { return }
        Task { await RunActivityService.discard() }
        endSession()
    }

    // MARK: - Recuperación tras un cierre inesperado

    func recoverSession(history: [RunRecord]) {
        guard state == .idle, let snapshot = recoverableSnapshot else { return }
        resetSession()
        startDate = snapshot.startDate
        pausedIntervals = snapshot.pausedIntervals
        // El tiempo desde el último guardado se cuenta como pausa.
        pauseStart = snapshot.pauseStart ?? snapshot.savedAt
        points = snapshot.points
        splits = snapshot.splits
        distance = snapshot.distance
        lastSplitTime = snapshot.lastSplitTime
        followedRouteID = snapshot.routeID
        guide = snapshot.guide ?? SessionGuide()
        ghost = history.first { $0.id == guide.ghostID }
        ghostCoordinate = ghost?.position(at: activeSeconds(at: Date()))
        baroPoints = snapshot.baroPoints
        recomputeGain()
        recoverableSnapshot = nil
        state = .paused
        let activityState = liveActivityState(isPaused: true)
        let activityStartDate = startDate
        Task { await RunActivityService.start(state: activityState, startedAt: activityStartDate) }
    }

    func discardRecoverable() {
        deleteSnapshotFile()
        recoverableSnapshot = nil
    }

    // MARK: - Reloj

    /// Segundos de carrera hasta `date`, sin contar las pausas.
    func activeSeconds(at date: Date) -> TimeInterval {
        var paused: TimeInterval = 0
        for interval in pausedIntervals {
            let end = min(interval.end, date)
            if end > interval.start {
                paused += end.timeIntervalSince(interval.start)
            }
        }
        if let openPause = pauseStart, date > openPause {
            paused += date.timeIntervalSince(openPause)
        }
        return max(0, date.timeIntervalSince(startDate) - paused)
    }

    // MARK: - Sensores

    private func startSensors() {
        if guide.plan != nil || ghost != nil {
            phaseClock = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
                    self?.tickGuide()
                }
            }
        }
        let newRecorder = LocationRecorder()
        newRecorder.onLocations = { [weak self] locations in
            self?.handle(locations)
        }
        newRecorder.onAuthorization = { [weak self] status, precise in
            self?.authorization = status
            self?.isPreciseLocation = precise
        }
        recorder = newRecorder
        newRecorder.start()
        startAltimeter()
    }

    private func stopSensors() {
        recorder?.stop()
        recorder = nil
        altimeter.stopRelativeAltitudeUpdates()
    }

    private func startAltimeter() {
        guard CMAltimeter.isRelativeAltitudeAvailable() else { return }

        // Truco conocido: en algunas versiones de iOS el altímetro por sí solo no dispara el permiso
        // de movimiento; una consulta vacía al podómetro sí lo hace.
        if CMAltimeter.authorizationStatus() == .notDetermined {
            CMPedometer().queryPedometerData(from: Date(), to: Date()) { _, _ in }
        }

        altimeter.startRelativeAltitudeUpdates(to: .main) { data, _ in
            guard let relative = data?.relativeAltitude.doubleValue else { return }
            Task { @MainActor [weak self] in
                self?.latestRelativeAltitude = relative
            }
        }
    }

    // MARK: - Procesar ubicaciones

    private func handle(_ locations: [CLLocation]) {
        guard state == .running else { return }
        for location in locations {
            process(location)
        }
        tickGuide()
    }

    private func process(_ location: CLLocation) {
        // Descarta lecturas imprecisas, viejas o anteriores al inicio.
        guard location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 25 else { return }
        guard abs(location.timestamp.timeIntervalSinceNow) < 10 else { return }
        guard location.timestamp > startDate else { return }

        lastFixDate = Date()
        let activeNow = activeSeconds(at: location.timestamp)

        if let previous = lastAccepted {
            let elapsed = location.timestamp.timeIntervalSince(previous.timestamp)
            guard elapsed > 0 else { return }
            let step = location.distance(from: previous)
            // Ignora saltos del GPS (más de 12 m/s) y el ruido de estar quieto (menos de 4 m).
            guard step / elapsed <= 12, step >= 4 else { return }

            let previousActive = activeSeconds(at: previous.timestamp)
            let newDistance = distance + step
            registerSplits(
                from: distance,
                to: newDistance,
                previousTime: previousActive,
                currentTime: activeNow
            )
            distance = newDistance
        }

        let altitude = resolveAltitude(for: location)
        points.append(
            RunPoint(
                latitude: roundTo(location.coordinate.latitude, 1_000_000),
                longitude: roundTo(location.coordinate.longitude, 1_000_000),
                altitude: altitude.map { roundTo($0, 10) },
                distance: roundTo(distance, 10),
                time: roundTo(activeNow, 10),
                elapsed: location.timestamp.timeIntervalSince(startDate)
            )
        )
        lastAccepted = location
        lastPointDate = Date()
        updateGain(with: altitude)
        updatePace(time: activeNow)
        if Date().timeIntervalSince(lastActivityUpdateDate) >= 5 {
            publishActivityUpdate()
        }
        saveSnapshot()
    }

    private func roundTo(_ value: Double, _ scale: Double) -> Double {
        (value * scale).rounded() / scale
    }

    /// Cierra cada kilómetro en el instante exacto en que se cruza (interpolando entre dos puntos).
    private func registerSplits(from oldDistance: Double, to newDistance: Double, previousTime: Double, currentTime: Double) {
        var boundary = Double(splits.count + 1) * 1000
        let splitsBefore = splits.count
        defer {
            // Un aviso por actualización, aunque se cruce más de un kilómetro de golpe.
            if splits.count > splitsBefore {
                Feedback.kilometerCompleted()
            }
        }
        while newDistance >= boundary {
            let fraction = (boundary - oldDistance) / (newDistance - oldDistance)
            let clamped = min(1, max(0, fraction))
            let crossTime = previousTime + (currentTime - previousTime) * clamped
            splits.append(
                RunSplit(
                    index: splits.count + 1,
                    distance: 1000,
                    duration: max(0, crossTime - lastSplitTime)
                )
            )
            lastSplitTime = crossTime
            boundary += 1000
        }
    }

    /// Ritmo actual: promedio de los últimos ~20 segundos (la velocidad instantánea del GPS es muy ruidosa).
    private func updatePace(time: Double) {
        paceSamples.append(PaceSample(time: time, distance: distance))
        while paceSamples.count > 2, let first = paceSamples.first, time - first.time > 20 {
            paceSamples.removeFirst()
        }
        guard let first = paceSamples.first else { return }

        let deltaDistance = distance - first.distance
        let deltaTime = time - first.time
        guard deltaDistance >= 15, deltaTime >= 5 else {
            currentPace = nil
            return
        }
        let pace = deltaTime / deltaDistance * 1000
        currentPace = (pace >= 120 && pace <= 1800) ? pace : nil
    }

    private func liveActivityState(isPaused: Bool? = nil) -> RunActivityAttributes.ContentState {
        let elapsed = activeSeconds(at: Date())
        let averagePace = distance > 0 ? elapsed / distance * 1000 : nil
        let comparison = gap(at: elapsed)
        return RunActivityAttributes.ContentState(
            distanceMeters: distance,
            currentPaceSecondsPerKm: currentPace,
            averagePaceSecondsPerKm: averagePace,
            isPaused: isPaused ?? (state == .paused),
            guidance: guide.label(elapsed, distance),
            ghostAhead: comparison?.ahead,
            ghostText: comparison?.text
        )
    }

    private func publishActivityUpdate() {
        guard state != .idle else { return }
        lastActivityUpdateDate = Date()
        let activityState = liveActivityState()
        Task { await RunActivityService.update(state: activityState) }
    }

    // MARK: - Altura

    /// Usa el barómetro (cambios relativos) anclado a la altura del GPS; si no hay barómetro, usa solo el GPS.
    private func resolveAltitude(for location: CLLocation) -> Double? {
        if let relative = latestRelativeAltitude {
            if anchorAltitude == nil, location.verticalAccuracy > 0 {
                anchorAltitude = location.altitude - relative
            }
            if let anchor = anchorAltitude {
                baroPoints += 1
                return anchor + relative
            }
        }
        return location.verticalAccuracy > 0 ? location.altitude : nil
    }

    private func updateGain(with altitude: Double?) {
        guard let altitude else { return }
        guard let reference = gainReference else {
            gainReference = altitude
            return
        }
        let threshold = baroPoints > 0 ? 2.0 : 5.0
        let difference = altitude - reference
        if difference >= threshold {
            elevationGain += difference
            gainReference = altitude
        } else if difference <= -threshold {
            gainReference = altitude
        }
    }

    private func recomputeGain() {
        elevationGain = 0
        gainReference = nil
        for point in points {
            updateGain(with: point.altitude)
        }
    }

    // MARK: - Sesión

    private func resetSession() {
        phaseClock?.cancel()
        phaseClock = nil
        guide = SessionGuide()
        ghost = nil
        ghostCoordinate = nil
        distance = 0
        points = []
        splits = []
        currentPace = nil
        lastFixDate = nil
        lastPointDate = nil
        elevationGain = 0
        followedRouteID = nil
        pausedIntervals = []
        pauseStart = nil
        lastAccepted = nil
        lastSplitTime = 0
        paceSamples = []
        latestRelativeAltitude = nil
        anchorAltitude = nil
        baroPoints = 0
        gainReference = nil
    }

    private func endSession() {
        stopSensors()
        deleteSnapshotFile()
        resetSession()
        state = .idle
    }

    // MARK: - Copia de seguridad en disco

    private func saveSnapshot(force: Bool = false) {
        guard state != .idle else { return }
        let now = Date()
        guard force || now.timeIntervalSince(lastSnapshotDate) >= 15 else { return }
        lastSnapshotDate = now

        let snapshot = RunSnapshot(
            startDate: startDate,
            savedAt: now,
            pausedIntervals: pausedIntervals,
            pauseStart: pauseStart,
            points: points,
            splits: splits,
            distance: distance,
            lastSplitTime: lastSplitTime,
            routeID: followedRouteID,
            baroPoints: baroPoints, guide: guide
        )
        do {
            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: snapshotURL, options: .atomic)
        } catch {
            print("Error guardando la carrera en curso: \(error)")
        }
    }

    private func loadSnapshot() {
        guard let data = try? Data(contentsOf: snapshotURL) else { return }
        if let snapshot = try? JSONDecoder().decode(RunSnapshot.self, from: data) {
            recoverableSnapshot = snapshot
        }
    }

    private func deleteSnapshotFile() {
        try? FileManager.default.removeItem(at: snapshotURL)
    }
}
