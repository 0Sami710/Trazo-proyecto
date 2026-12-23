import SwiftUI

private func distanceLabel(_ meters: Double) -> String {
    switch meters {
    case 21100: return "Media maratón"
    case 42200: return "Maratón"
    default: return "\(Int(meters / 1000)) km"
    }
}

struct PredictionsView: View {
    @Environment(DataStore.self) private var store
    var body: some View {
        NavigationStack {
            ScrollView {
                if let forecast = Performance.forecast(runs: store.runs) {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("\(forecast.count) sesiones válidas · Mejor esfuerzo del \(forecast.bestDate.formatted(date: .abbreviated, time: .omitted))")
                            .font(.subheadline).foregroundStyle(.secondary)
                        ForEach(forecast.predictions) { prediction in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(distanceLabel(prediction.distance)).font(.headline)
                                Text(Formatters.clock(prediction.seconds))
                                    .font(.title.bold().monospacedDigit()).foregroundStyle(Color.brand)
                                Text("Rango orientativo \(Formatters.clock(prediction.lower)) – \(Formatters.clock(prediction.upper))")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                            .background(.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 16))
                        }
                        Text("El rango de ±2.5% es orientativo y no representa una confianza estadística validada.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }.padding()
                } else {
                    ContentUnavailableView("Sin datos suficientes", systemImage: "chart.line.uptrend.xyaxis",
                        description: Text("Guarda una carrera reciente con RPE de 6 o más. Si omites el RPE se usará 7."))
                }
            }
            .navigationTitle("Predicciones")
        }
    }
}

struct RPEEditor: View {
    @Environment(DataStore.self) private var store
    let runID: UUID
    var body: some View {
        Picker("Esfuerzo percibido (RPE)", selection: Binding(
            get: { store.runs.first { $0.id == runID }?.rpe ?? 0 },
            set: { store.setRPE($0 == 0 ? nil : $0, for: runID) }
        )) {
            Text("Sin registrar").tag(0)
            ForEach(1...10, id: \.self) { Text("\($0) / 10").tag($0) }
        }.pickerStyle(.menu)
    }
}

struct AchievementSection: View {
    @Environment(DataStore.self) private var store
    let run: RunRecord
    var body: some View {
        let previous = store.runs.filter { $0.id != run.id && $0.startDate <= run.startDate }
        let old = PersonalRecords.marks(previous)
        let current = PersonalRecords.marks(previous + [run]).filter { $0.run.id == run.id }
        let earned = current.filter { mark in
            let prior = old.first { $0.distance == mark.distance }
            return prior == nil || (mark.verified && !(prior?.verified ?? false)) ||
                (mark.verified == prior?.verified && mark.seconds < (prior?.seconds ?? .infinity))
        }
        let longest = run.distance > (previous.map(\.distance).max() ?? 0)
        if !earned.isEmpty || longest {
            VStack(alignment: .leading, spacing: 8) {
                Label("Logros de esta carrera", systemImage: "trophy.fill").font(.headline).foregroundStyle(.orange)
                ForEach(earned) { mark in
                    Text("\(old.contains { $0.distance == mark.distance } ? "Récord" : "Primer logro") · \(distanceLabel(mark.distance)) · \(Formatters.clock(mark.seconds))\(mark.verified ? "" : " (orientativo)")")
                }
                if longest { Text("Carrera más extensa · \(Formatters.distance(run.distance))") }
            }
        }
    }
}

struct PersonalRecordsView: View {
    @Environment(DataStore.self) private var store
    var body: some View {
        List {
            if let longest = store.runs.max(by: { $0.distance < $1.distance }) {
                NavigationLink {
                    RunDetailView(run: longest)
                } label: {
                    VStack(alignment: .leading) {
                        Text("Carrera más extensa").font(.headline)
                        Text(Formatters.distance(longest.distance)).foregroundStyle(.secondary)
                    }
                }
            }
            ForEach(PersonalRecords.marks(store.runs)) { mark in
                NavigationLink {
                    RunDetailView(run: mark.run)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(distanceLabel(mark.distance)).font(.headline)
                        Text("\(Formatters.clock(mark.seconds)) · \(mark.run.startDate.formatted(date: .abbreviated, time: .omitted))\(mark.verified ? "" : " · Orientativo")")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }.navigationTitle("Mis récords")
    }
}
