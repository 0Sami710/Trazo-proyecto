import SwiftUI

struct SavedWorkout: Identifiable, Codable {
    var id = UUID()
    var name = ""
    var plan = IntervalPlan()

    var valid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && plan.valid
    }
}

extension IntervalPlan {
    var descriptionLine: String {
        "\(repeats) × \(meters) m · \(Formatters.pace(Double(paceSeconds)))/km"
    }

    func stageName(_ index: Int) -> String {
        if index == 0 { return "Calentamiento" }
        if index == endIndex { return "Enfriamiento" }
        return index % 2 == 0 ? "Recuperación" : "Serie \(index / 2 + 1)"
    }

    func amount(_ index: Int, _ value: Double) -> String {
        index % 2 == 0 ? Formatters.clock(ceil(value)) : "\(Int(ceil(value))) m"
    }
}

struct WorkoutLibrary: View {
    @Environment(DataStore.self) private var store
    @Binding var draft: SavedWorkout?
    @State private var deleting: SavedWorkout?

    var body: some View {
        List(store.workouts) { item in
            Button { draft = item } label: {
                HStack(spacing: 12) {
                    Image(systemName: "bolt.fill").foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.name).font(.headline)
                        Text(item.plan.descriptionLine).font(.subheadline)
                        Text("Recuperación · " + Formatters.clock(Double(item.plan.recoverySeconds)))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                }.padding(.vertical, 5).contentShape(Rectangle())
            }.buttonStyle(.plain)
            .swipeActions(allowsFullSwipe: false) {
                Button("Eliminar", role: .destructive) { deleting = item }
                Button("Duplicar") { duplicate(item) }.tint(.indigo)
            }
            .contextMenu {
                Button("Editar") { draft = item }
                Button("Duplicar") { duplicate(item) }
                Button("Eliminar", role: .destructive) { deleting = item }
            }
        }
        .overlay {
            if store.workouts.isEmpty {
                ContentUnavailableView {
                    Label("Sin entrenamientos", systemImage: "stopwatch")
                } description: {
                    Text("Guarda tus series para repetirlas cuando quieras, sin elegir una fecha.")
                } actions: {
                    Button("Crear entrenamiento") { draft = SavedWorkout() }.buttonStyle(.borderedProminent)
                }
            }
        }
        .alert("¿Eliminar entrenamiento?", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { item in
            Button("Eliminar", role: .destructive) { store.deleteWorkout(item) }
            Button("Cancelar", role: .cancel) {}
        } message: { _ in Text("Los eventos del calendario se conservarán.") }
    }

    private func duplicate(_ item: SavedWorkout) {
        draft = SavedWorkout(name: item.name + " · copia", plan: item.plan)
    }
}

struct WorkoutEditor: View {
    @Environment(DataStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var workout: SavedWorkout

    init(workout: SavedWorkout) { _workout = State(initialValue: workout) }

    var body: some View {
        NavigationStack {
            Form {
                Section("Nombre") { TextField("Ej. Series de velocidad", text: $workout.name) }
                Section("Intervalos") { IntervalEditor(plan: $workout.plan) }
            }
            .navigationTitle("Entrenamiento")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        workout.name = workout.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        store.saveWorkout(workout)
                        dismiss()
                    }.disabled(!workout.valid)
                }
            }
        }
    }
}

struct IntervalPanel: View {
    @Environment(RunTracker.self) private var tracker
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingEnd = false

    var body: some View {
        NavigationStack {
            if let report = tracker.guide.report {
                List {
                    Section(report.name ?? "Entrenamiento") {
                        Text(report.plan.descriptionLine).font(.subheadline.bold())
                        if report.stopped {
                            Text("Intervalos finalizados · Carrera libre")
                        } else if report.phase > report.plan.endIndex {
                            Text("Series completadas")
                        } else {
                            currentStage(report)
                            Button("Omitir fase actual") {
                                tracker.changeInterval(expected: report.phase, finish: false)
                            }
                            Button("Finalizar intervalos", role: .destructive) { confirmingEnd = true }
                        }
                    }
                    Section("Todas las fases") { StageRows(report: report, live: true) }
                }
                .navigationTitle("Intervalos")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } }
                }
                .confirmationDialog("La carrera seguirá grabándose sin intervalos.", isPresented: $confirmingEnd, titleVisibility: .visible) {
                    Button("Finalizar intervalos", role: .destructive) {
                        tracker.changeInterval(expected: tracker.guide.phase, finish: true)
                        dismiss()
                    }
                }
            }
        }
    }

    private func currentStage(_ report: IntervalReport) -> some View {
        let plan = report.plan
        let index = report.phase
        return TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = tracker.activeSeconds(at: context.date) - tracker.guide.began
            let progress = index % 2 == 0 ? elapsed : tracker.distance - tracker.guide.origin
            let target = plan.target(index)
            VStack(alignment: .leading, spacing: 10) {
                Text(plan.stageName(index)).font(.headline).foregroundStyle(Color.brand)
                Text(plan.amount(index, max(0, target - progress)) + " restantes")
                    .font(.title2.bold().monospacedDigit())
                let ratio = min(1, max(0, progress / max(1, target)))
                HStack {
                    ProgressView(value: ratio)
                    Text(ratio, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                }
                if index % 2 == 1 {
                    LabeledContent("Ritmo objetivo", value: Formatters.pace(Double(plan.paceSeconds)) + "/km")
                }
                LabeledContent("Ritmo actual", value: Formatters.pace(tracker.currentPace) + "/km")
            }.padding(.vertical, 6)
        }
    }
}

private struct StageRows: View {
    let report: IntervalReport
    let live: Bool
    var body: some View {
        ForEach(report.plan.stages, id: \.self) { index in
            let skipped = report.skipped.contains(index)
            let current = live && index == report.phase && !report.stopped
            let completed = index < report.phase && !skipped
            HStack {
                Image(systemName: skipped ? "forward.end.fill" : completed ? "checkmark.circle.fill" : current ? "play.fill" : "circle")
                    .foregroundStyle(current ? Color.brand : completed ? Color.green : Color.secondary)
                Text(report.plan.stageName(index))
                Spacer()
                if skipped {
                    Text("Omitida").foregroundStyle(.secondary)
                } else {
                    Text(report.plan.amount(index, report.plan.target(index))).monospacedDigit()
                }
            }.font(.subheadline)
        }
    }
}

struct IntervalSummary: View {
    let report: IntervalReport
    var body: some View {
        DisclosureGroup {
            StageRows(report: report, live: false)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(report.name ?? "Intervalos").font(.headline)
                Text(report.plan.descriptionLine).font(.subheadline)
                if report.stopped { Text("Finalizados antes de tiempo").font(.caption) }
                if !report.skipped.isEmpty { Text("Fases omitidas · \(report.skipped.count)").font(.caption) }
            }
        }.padding().background(.quaternary, in: RoundedRectangle(cornerRadius: 14))
    }
}
