import SwiftUI

private func distanceLabel(_ meters: Double) -> String {
    switch meters {
    case 400: return "400 m"
    case 800: return "800 m"
    case 1609.344: return "1 milla"
    case 21100: return "Media maratón"
    case 42200: return "Maratón"
    default: return "\(Int(meters / 1000)) km"
    }
}

struct PredictionsView: View {
    @Environment(DataStore.self) private var store
    @FocusState private var editingDistance: Bool
    @State private var showBackup = false
    @State private var distanceFrame: CGRect = .zero
    @State private var distanceText = ""
    @State private var customKm: Double?
    @State private var customError = false
    var body: some View {
        NavigationStack {
            ScrollView {
                if let forecast = Performance.forecast(runs: store.runs) {
                    VStack(alignment: .leading, spacing: 16) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Tu distancia").font(.headline)
                            HStack {
                                TextField("Kilómetros", text: $distanceText)
                                    .keyboardType(.decimalPad)
                                    .focused($editingDistance)
                                    .background {
                                        GeometryReader { geo in
                                            Color.clear.onChange(of: geo.frame(in: .global), initial: true) {
                                                distanceFrame = geo.frame(in: .global)
                                            }
                                        }
                                    }
                                Button("Predecir") {
                                    editingDistance = false
                                    let normalized = distanceText.replacingOccurrences(of: ",", with: ".")
                                    let parsed = Double(normalized)
                                    customKm = parsed.flatMap { (0.1...200).contains($0) ? $0 : nil }
                                    customError = customKm == nil
                                }
                            }
                            if let km = customKm, km.isFinite, km > 0,
                               let result = Performance.forecast(runs: store.runs, targets: [km * 1000])?.predictions.first {
                                Text("\(km.formatted()) km · \(Formatters.clock(result.seconds))").font(.title3.bold())
                                Text("Rango orientativo \(Formatters.clock(result.lower)) – \(Formatters.clock(result.upper))")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            } else if customError {
                                Text("Introduce una distancia entre 0,1 y 200 km.").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding()
                        .background(.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 16))
                        Text("\(forecast.count) sesiones válidas · Mejor esfuerzo del \(forecast.bestDate.formatted(date: .abbreviated, time: .omitted))")
                            .font(.subheadline).foregroundStyle(.secondary)
                        ForecastTrend(runs: store.runs)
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
            .scrollDismissesKeyboard(.interactively)
            .contentShape(Rectangle())
            .simultaneousGesture(SpatialTapGesture(coordinateSpace: .global).onEnded { tap in
                if !distanceFrame.contains(tap.location) { editingDistance = false }
            })
            .navigationTitle("Predicciones")
            .navigationDestination(isPresented: $showBackup) { BackupPanel() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            editingDistance = false
                            showBackup = true
                        } label: {
                            Label("Datos y respaldo", systemImage: "externaldrive")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }.accessibilityLabel("Opciones de predicciones")
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Listo") { editingDistance = false }
                }
            }
        }
    }
}

struct RPEEditor: View {
    @Environment(DataStore.self) private var store
    let runID: UUID
    var body: some View {
        let value = store.runs.first { $0.id == runID }?.rpe
        VStack(alignment: .leading, spacing: 10) {
            Label("Esfuerzo percibido", systemImage: "gauge").font(.headline)
            Text("¿Qué nivel de dificultad tuvo esta actividad?").foregroundStyle(.secondary)
            Slider(value: Binding(
                get: { Double(value ?? 1) },
                set: { store.setRPE(Int($0.rounded()), for: runID) }
            ), in: 1...10, step: 1)
            HStack {
                Text("Fácil")
                Spacer()
                Text("Moderado")
                Spacer()
                Text("Esfuerzo máx.")
            }.font(.caption)
            HStack {
                Text(value.map { "RPE \($0)/10" } ?? "Sin registrar").font(.subheadline)
                Spacer()
                Button("Omitir") { store.setRPE(nil, for: runID) }
            }
        }
    }
}

struct AchievementSection: View {
    @Environment(DataStore.self) private var store
    let run: RunRecord
    let onSelect: (PersonalMark) -> Void
    var body: some View {
        let awards = store.medals.earned[run.id] ?? []
        if !awards.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Logros de esta carrera").font(.headline)
                ForEach(awards) { award in
                    if let mark = award.mark {
                        Button { onSelect(mark) } label: {
                            Label(award.title, systemImage: "medal.fill").foregroundStyle(award.color)
                        }
                    } else { Label(award.title, systemImage: "flag.checkered") }
                }
            }
        }
    }
}

struct PersonalRecordsView: View {
    @Environment(DataStore.self) private var store
    var body: some View {
        List {
            if let run = store.medals.longest {
                NavigationLink { RunDetailView(run: run) } label: {
                    Label("Carrera más extensa · " + Formatters.distance(run.distance), systemImage: "flag.checkered")
                }
            }
            ForEach(PersonalRecords.distances, id: \.self) { d in
                if let top = store.medals.podium[d] {
                    Section(distanceLabel(d)) {
                        ForEach(top.indices, id: \.self) { i in
                            let mark = top[i]
                            NavigationLink { RunDetailView(run: mark.run, initialMark: mark) } label: {
                                HStack {
                                    Text(["🥇","🥈","🥉"][i])
                                    Text(Formatters.clock(mark.seconds)).bold()
                                    Spacer()
                                    Text(mark.run.startDate.formatted(date: .abbreviated, time: .omitted)).font(.caption)
                                }
                            }
                        }
                        if top.first?.verified == false { Text("Marcas orientativas · sin registro de pausas").font(.caption) }
                    }
                }
            }
        }.navigationTitle("Mis récords")
    }
}
