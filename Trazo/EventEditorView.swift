import SwiftUI

struct EventEditorView: View {
    @Environment(DataStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private let existing: PlannedEvent?

    @State private var title: String
    @State private var kind: EventKind
    @State private var date: Date
    @State private var routeID: UUID?
    @State private var distanceText: String
    @State private var notes: String
    @State private var hasSeries: Bool
    @State private var plan: IntervalPlan
    @State private var addToCalendar = false
    @State private var isSaving = false
    @State private var alertText: String?

    init(event: PlannedEvent? = nil, initialDate: Date = Date(), routeID: UUID? = nil, distanceKm: Double? = nil) {
        self.existing = event
        _hasSeries = State(initialValue: event?.intervals != nil)
        _plan = State(initialValue: event?.intervals ?? IntervalPlan())
        _title = State(initialValue: event?.title ?? "")
        _kind = State(initialValue: event?.kind ?? .workout)
        _date = State(initialValue: event?.date ?? initialDate)
        _routeID = State(initialValue: event?.routeID ?? routeID)
        _notes = State(initialValue: event?.notes ?? "")

        let initialDistance = event?.distanceKm ?? distanceKm
        _distanceText = State(
            initialValue: initialDistance.map { Formatters.kmText($0, maxDecimals: 3) } ?? ""
        )
    }

    private var canAddToCalendar: Bool {
        existing?.addedToCalendar != true
    }

    private var trimmedDistance: String {
        distanceText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var distanceIsValid: Bool {
        if trimmedDistance.isEmpty { return true }
        guard let value = Formatters.parseKm(trimmedDistance) else { return false }
        return value > 0 && value < 1000
    }

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        && distanceIsValid
        && !isSaving
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Título (p. ej. Tirada larga)", text: $title)

                    Picker("Tipo", selection: $kind) {
                        ForEach(EventKind.allCases) { kind in
                            Text(kind.title).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    DatePicker("Fecha y hora", selection: $date)
                }

                Section {
                    TextField("Kilómetros (opcional)", text: $distanceText)
                        .keyboardType(.decimalPad)
                } header: {
                    Text(kind == .race ? "Distancia total de la carrera" : "Distancia recomendada")
                } footer: {
                    if !distanceIsValid {
                        Text("Escribe un número válido de kilómetros, por ejemplo 10 o 21.1")
                            .foregroundStyle(.red)
                    }
                }

                Section("Ruta") {
                    Picker("Ruta", selection: $routeID) {
                        Text("Ninguna").tag(UUID?.none)
                        ForEach(store.routes) { route in
                            Text("\(route.name) · \(Formatters.distance(route.distance))")
                                .tag(Optional(route.id))
                        }
                    }
                }

                if kind == .workout {
                    Section("Intervalos") {
                        Toggle("Entrenamiento por series", isOn: $hasSeries)
                        if !store.workouts.isEmpty {
                            Menu("Usar entrenamiento guardado") {
                                ForEach(store.workouts) { workout in
                                    Button(workout.name) {
                                        hasSeries = true
                                        plan = workout.plan
                                        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                            title = workout.name
                                        }
                                    }
                                }
                            }
                        }
                        if hasSeries { IntervalEditor(plan: $plan) }
                    }
                }

                Section("Notas") {
                    TextField("Notas", text: $notes, axis: .vertical)
                        .lineLimit(3...6)
                }

                if canAddToCalendar {
                    Section {
                        Toggle("Añadir al Calendario del iPhone", isOn: $addToCalendar)
                    } footer: {
                        Text("Se crea un evento con aviso 1 día antes (carreras) o 1 hora antes (entrenamientos).")
                    }
                } else {
                    Section {
                        Label("Ya añadido al Calendario del iPhone", systemImage: "checkmark.circle")
                            .foregroundStyle(.secondary)
                    } footer: {
                        Text("Si cambias la fecha aquí, modifica también el evento en la app Calendario.")
                    }
                }
            }
            .navigationTitle(existing == nil ? "Nuevo evento" : "Editar evento")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        Task { await save() }
                    }
                    .disabled(!canSave)
                }
            }
            .onChange(of: routeID) {
                // Si no hay distancia escrita, usa la de la ruta elegida.
                if trimmedDistance.isEmpty, let route = store.route(withID: routeID) {
                    distanceText = Formatters.kmText(route.distanceKmRounded)
                }
            }
            .alert(
                "Aviso",
                isPresented: Binding(
                    get: { alertText != nil },
                    set: { if !$0 { alertText = nil } }
                )
            ) {
                Button("OK") { dismiss() }
            } message: {
                Text(alertText ?? "")
            }
        }
    }

    private func save() async {
        guard !isSaving else { return }
        isSaving = true

        let routeName = store.route(withID: routeID)?.name

        var event = existing ?? PlannedEvent(title: "", kind: kind, date: date)
        event.intervals = kind == .workout && hasSeries ? plan : nil
        event.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        event.kind = kind
        event.date = date
        event.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        event.routeID = routeID
        event.distanceKm = trimmedDistance.isEmpty ? nil : Formatters.parseKm(trimmedDistance)

        var calendarProblem: String?
        if addToCalendar && !event.addedToCalendar {
            do {
                try await CalendarService.add([CalendarEntry(event: event, routeName: routeName)])
                event.addedToCalendar = true
            } catch {
                calendarProblem = error.localizedDescription
            }
        }

        store.upsert(event)
        isSaving = false

        if let calendarProblem {
            alertText = "El evento se guardó en la app, pero no se pudo añadir al Calendario: \(calendarProblem)"
        } else {
            dismiss()
        }
    }
}
