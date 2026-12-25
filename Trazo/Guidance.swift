import SwiftUI
import CoreLocation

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

extension SessionGuide {
    func label(_ time: Double, _ meters: Double) -> String? {
        guard stopped != true, let p = plan, p.valid else { return nil }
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

}

extension GhostGap {
    var color: Color { ahead.map { $0 ? Color.green : Color.red } ?? .brand }
    var text: String {
        switch self {
        case .outside: return "Fuera de referencia"
        case .finished: return "Fin de la referencia"
        case .delta(let seconds):
            guard let ahead else { return "A la par" }
            return Formatters.clock(abs(seconds)) + (ahead ? " por delante" : " por detrás")
        }
    }
}

struct GuidePicker: View {
    @Environment(DataStore.self) private var store
    @Binding var route: UUID?
    @Binding var event: UUID?
    @Binding var ghost: UUID?

    var body: some View {
        let plans = store.events.filter { $0.intervals != nil }
        let previous = store.ghosts(for: route)
        LabeledContent("Entrenamiento") {
            Picker("Entrenamiento", selection: $event) {
                Text("Sin intervalos").tag(UUID?.none)
                if !store.workouts.isEmpty {
                    Section("Guardados") {
                        ForEach(store.workouts) { item in
                            Text(item.name).tag(Optional(item.id))
                        }
                    }
                }
                if !plans.isEmpty {
                    Section("Calendario") {
                        ForEach(plans) { item in
                            Text(item.title + " · " + item.date.formatted(date: .abbreviated, time: .omitted)).tag(Optional(item.id))
                        }
                    }
                }
            }.labelsHidden().onChange(of: event) {
                if let id = plans.first(where: { $0.id == event })?.routeID, store.route(withID: id) != nil { route = id }
            }
        }
        if let plan = store.intervalPlan(for: event) {
            Text(plan.descriptionLine).font(.caption).foregroundStyle(.secondary)
        }
        LabeledContent("Fantasma") {
            Picker("Fantasma", selection: $ghost) {
                Text("Sin fantasma").tag(UUID?.none)
                ForEach(previous) { item in
                    Text(item.startDate.formatted() + " · " + Formatters.clock(item.duration)).tag(Optional(item.id))
                }
            }.labelsHidden()
        }.disabled(previous.isEmpty)
        if previous.isEmpty {
            Text(route == nil ? "Elige una ruta para competir con una carrera anterior." :
                 "Necesitas una carrera con GPS en esta ruta. También puedes guardar una carrera del historial como ruta.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
