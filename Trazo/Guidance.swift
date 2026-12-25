import SwiftUI
import CoreLocation

struct IntervalPlan: Codable, Hashable {
    var warmupMinutes = 10
    var repeats = 6
    var meters = 800
    var paceSeconds = 270
    var recoverySeconds = 120
    var cooldownMinutes = 5
    var valid: Bool {
        (0...90).contains(warmupMinutes) && (1...50).contains(repeats) &&
        (50...20000).contains(meters) && (90...1800).contains(paceSeconds) &&
        (0...1800).contains(recoverySeconds) && (0...90).contains(cooldownMinutes)
    }
}

struct IntervalEditor: View {
    @Binding var plan: IntervalPlan
    var body: some View {
        Stepper("Calentar · \(plan.warmupMinutes) min", value: $plan.warmupMinutes, in: 0...90)
        Stepper("Series · \(plan.repeats)", value: $plan.repeats, in: 1...50)
        Stepper("Distancia · \(plan.meters) m", value: $plan.meters, in: 50...20000, step: 50)
        Stepper("Ritmo · \(Formatters.pace(Double(plan.paceSeconds))) /km", value: $plan.paceSeconds, in: 90...1800, step: 5)
        Stepper("Descanso · \(plan.recoverySeconds) s", value: $plan.recoverySeconds, in: 0...1800, step: 15)
        Stepper("Enfriar · \(plan.cooldownMinutes) min", value: $plan.cooldownMinutes, in: 0...90)
    }
}

struct SessionGuide: Codable {
    var plan: IntervalPlan?
    var ghostID: UUID?
    var phase = 0
    var began = 0.0
    var origin = 0.0
    var lastTime = 0.0
    var lastMeters = 0.0

    mutating func advance(_ time: Double, _ meters: Double) -> Bool {
        guard let p = plan, p.valid, time >= lastTime else { return false }
        let old = phase
        let end = p.repeats * 2
        while phase <= end {
            if phase % 2 == 1 {
                let limit = origin + Double(p.meters)
                guard meters >= limit else { break }
                let f = (limit - lastMeters) / max(0.001,meters-lastMeters)
                began = max(began, lastTime + (time-lastTime)*max(0,min(1,f)))
                origin = limit
            } else {
                let seconds = phase == 0 ? p.warmupMinutes * 60 : (phase == end ? p.cooldownMinutes * 60 : p.recoverySeconds)
                let limit = began + Double(seconds)
                guard time >= limit else { break }
                let f = (limit-lastTime) / max(0.001,time-lastTime)
                origin = max(origin,lastMeters + (meters-lastMeters)*max(0,min(1,f)))
                began = limit
            }
            phase += 1
        }
        lastTime = time
        lastMeters = meters
        return old != phase
    }

    func label(_ time: Double, _ meters: Double) -> String? {
        guard let p = plan, p.valid else { return nil }
        let end = p.repeats * 2
        if phase > end { return "Series completadas" }
        if phase % 2 == 1 {
            let remaining = max(0, Int(ceil(origin + Double(p.meters) - meters)))
            return "Serie \(phase/2+1)/\(p.repeats) · \(remaining) m · \(Formatters.pace(Double(p.paceSeconds)))/km"
        }
        let seconds = phase == 0 ? p.warmupMinutes * 60 : (phase == end ? p.cooldownMinutes * 60 : p.recoverySeconds)
        let name = phase == 0 ? "Calentar" : (phase == end ? "Enfriar" : "Recuperar")
        return name + " · " + Formatters.clock(ceil(Double(seconds)+began-time))
    }

    func difference(_ ref: RunRecord?, time: Double, meters: Double, point: RunPoint?) -> String? {
        guard let ref, ghostID == ref.id, let point, ref.points.count > 1 else { return nil }
        if meters > ref.distance { return "Fin de la referencia" }
        var a = 0, b = ref.points.count-1
        while b-a > 1 {
            let mid = (a+b)/2
            if ref.points[mid].distance < meters { a = mid } else { b = mid }
        }
        let x = ref.points[a], y = ref.points[b]
        let f = min(1,max(0,(meters-x.distance)/max(0.001,y.distance-x.distance)))
        let expected = CLLocation(latitude: x.latitude + f*(y.latitude-x.latitude), longitude: x.longitude + f*(y.longitude-x.longitude))
        if expected.distance(from: CLLocation(latitude: point.latitude, longitude: point.longitude)) > 100 { return "Fuera de referencia" }
        let delta = time - (x.time + f*(y.time-x.time))
        if abs(delta) < 1 { return "A la par" }
        return Formatters.clock(abs(delta)) + (delta < 0 ? " por delante" : " por detrás")
    }
}

struct GuidePicker: View {
    @Environment(DataStore.self) private var store
    @Binding var route: UUID?
    @Binding var event: UUID?
    @Binding var ghost: UUID?
    var body: some View {
        let plans = store.events.filter { $0.intervals != nil }
        let previous = store.runs.filter { route != nil && $0.routeID == route && $0.points.count > 1 }
        if !plans.isEmpty {
            Picker("Series", selection: $event) {
                Text("Sin intervalos").tag(UUID?.none)
                ForEach(plans) { item in
                    Text(item.title + " · " + item.date.formatted(date: .abbreviated, time: .omitted)).tag(Optional(item.id))
                }
            }.onChange(of: event) {
                if let id = plans.first(where: { $0.id == event })?.routeID, store.route(withID: id) != nil { route = id }
            }
        }
        if !previous.isEmpty {
            Picker("Fantasma", selection: $ghost) {
                Text("Sin fantasma").tag(UUID?.none)
                ForEach(previous) { item in
                    Text(item.startDate.formatted() + " · " + Formatters.clock(item.duration)).tag(Optional(item.id))
                }
            }
        }
    }
}
