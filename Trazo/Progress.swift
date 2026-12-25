import SwiftUI
import Charts

struct Award: Identifiable {
    let mark: PersonalMark?
    let rank: Int
    let improvement: Double?
    var id: Double { mark?.distance ?? -1 }
    var title: String {
        guard let mark else { return "Carrera más extensa" }
        let name = ["Oro", "Plata", "Bronce"][rank - 1]
        return "\(name) · \(Formatters.km(mark.distance / 1000)) · \(Formatters.clock(mark.seconds))" + (mark.verified ? "" : " · Orientativo")
    }
    var color: Color { rank == 1 ? .orange : (rank == 2 ? .secondary : .brown) }
}

struct MedalBook {
    var podium: [Double: [PersonalMark]] = [:]
    var earned: [UUID: [Award]] = [:]
    var longest: RunRecord?
    mutating func add(_ run: RunRecord) {
        var awards: [Award] = []
        for d in PersonalRecords.distances {
            guard let mark = PersonalRecords.best(in: run, distance: d) else { continue }
            var top = podium[d] ?? []
            if top.first?.verified == true && !mark.verified { continue }
            if mark.verified && top.first?.verified == false { top.removeAll() }
            let rank = top.firstIndex { mark.seconds < $0.seconds } ?? top.count
            guard rank < 3 else { continue }
            let gain = rank < top.count ? top[rank].seconds - mark.seconds : nil
            top.insert(mark, at: rank)
            podium[d] = Array(top.prefix(3))
            awards.append(Award(mark: mark, rank: rank + 1, improvement: gain))
        }
        if run.distance > (longest?.distance ?? 0) {
            longest = run
            awards.append(Award(mark: nil, rank: 1, improvement: nil))
        }
        earned[run.id] = awards.sorted { lhs, rhs in
            if lhs.rank == rhs.rank { return lhs.id > rhs.id }
            return lhs.rank < rhs.rank
        }
    }
}

struct WeekPanel: View {
    @Environment(DataStore.self) private var store
    @AppStorage("weeklyGoal") private var goal = 40.0
    @State private var offset = 0
    @State private var editing = false
    @State private var input = ""
    var body: some View {

        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let start = cal.date(byAdding: .day, value: offset * 7 - (cal.component(.weekday, from: today) + 5) % 7, to: today)!
        let days = (0..<7).map { cal.date(byAdding: .day, value: $0, to: start)! }
        let stop = cal.date(byAdding: .day, value: 7, to: start)!
        let runs = store.runs.filter { $0.startDate >= start && $0.startDate < stop }
        let previous = cal.date(byAdding: .day, value: -7, to: start)!
        let last = store.runs.filter { $0.startDate >= previous && $0.startDate < start }.reduce(0.0) { $0 + $1.distance }
        let meters = runs.reduce(0.0) { $0 + $1.distance }
        let ascent = runs.reduce(0.0) { $0 + ($1.elevation?.gain ?? 0) }
        let duration = runs.reduce(0.0) { $0 + $1.duration }
        let daily = days.map { day in runs.filter { cal.isDate($0.startDate, inSameDayAs: day) }.reduce(0.0) { $0 + $1.distance } }
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button { offset -= 1 } label: { Image(systemName: "chevron.left") }
                Spacer()
                Text(offset == 0 ? "Esta semana" : start.formatted(.dateTime.day().month()) + " – " + days[6].formatted(.dateTime.day().month())).bold()
                Spacer()
                Button { offset += 1 } label: { Image(systemName: "chevron.right") }.disabled(offset == 0)
            }
            HStack {
                Text(Formatters.distance(meters)).font(.title.bold())
                Spacer()
                Button("Meta \(goal.formatted()) km") { input = Formatters.kmText(goal); editing = true }
            }
            ProgressView(value: min(1, meters / 1000 / max(goal, 0.001))).tint(Color.brand)
            HStack(alignment: .bottom) {
                ForEach(0..<7, id: \.self) { i in
                    VStack {
                        Text((daily[i]/1000).formatted(.number.precision(.fractionLength(0...1)))).font(.caption2)
                        RoundedRectangle(cornerRadius: 4).fill(daily[i] > 0 ? Color.brand : Color.gray.opacity(0.25))
                            .frame(height: CGFloat(3 + 54 * daily[i] / max(1, daily.max() ?? 1)))
                        Text(["L","M","X","J","V","S","D"][i]).font(.caption)
                    }
                }
            }
            Text("\(runs.count) actividades  ·  \(Formatters.clock(duration))  ·  ↑ \(Formatters.meters(ascent))").font(.subheadline.bold())
            Text((meters >= last ? "+" : "−") + Formatters.distance(abs(meters - last)) + " frente a la semana anterior").font(.caption).foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .alert("Meta semanal en km", isPresented: $editing) {
            TextField("Kilómetros", text: $input).keyboardType(.decimalPad)
            Button("Guardar") { if let n = Formatters.parseKm(input), n > 0 && n.isFinite { goal = n } }
            Button("Cancelar", role: .cancel) {}
        }
    }
}

struct LoadPanel: View {
    let runs: [RunRecord]
    var body: some View {
        let now = Date()
        let cal = Calendar.current
        let weeks = (0..<5).map { i -> Double in
            let end = cal.date(byAdding: .day, value: -7*i, to: now)!
            let start = cal.date(byAdding: .day, value: -7, to: end)!
            return runs.filter { $0.startDate > start && $0.startDate <= end }.reduce(0.0) { $0 + $1.duration / 60 * Double($1.rpe ?? 0) }
        }
        let mean = weeks.dropFirst().reduce(0,+) / 4
        let missing = runs.filter { $0.startDate > cal.date(byAdding: .day, value: -35, to: now)! && $0.rpe == nil }.count
        return VStack(alignment: .leading, spacing: 8) {
            Label("Carga de entrenamiento", systemImage: "waveform.path.ecg").font(.headline)
            Text("\(Int(weeks[0].rounded())) en 7 días · \(Int(mean.rounded())) de media semanal").font(.subheadline.bold())
            ProgressView(value: weeks[0], total: max(1, max(mean, weeks[0]))).tint(.orange)
            Text(mean == 0 ? "Sin referencia previa" : (weeks[0] > mean ? "Por encima de tu media" : weeks[0] == mean ? "En tu media" : "Por debajo de tu media"))
            Text("Minutos × RPE frente a las cuatro semanas anteriores. Se omiten \(missing) actividades sin RPE.").font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct ForecastTrend: View {
    let runs: [RunRecord]
    @State private var target = 5000.0
    struct Entry: Identifiable { let id: Date; let seconds: Double }
    private var entries: [Entry] {
        let now = Date()
        return (0...12).reversed().compactMap { i in
            let date = Calendar.current.date(byAdding: .day, value: -7*i, to: now)!
            guard let p = Performance.forecast(runs: runs, now: date, targets: [target])?.predictions.first else { return nil }
            return Entry(id: date, seconds: p.seconds)
        }
    }
    var body: some View {
        let values = entries
        VStack(alignment: .leading, spacing: 10) {
            Text("Evolución · 12 semanas").font(.headline)
            Picker("Distancia", selection: $target) {
                ForEach([5000.0,10000,21100,42200], id: \.self) { Text(Formatters.km($0/1000)).tag($0) }
            }.pickerStyle(.segmented)
            if let first = values.first, let last = values.last, values.count > 1 {
                Text((last.seconds <= first.seconds ? "Mejora de " : "Aumento de ") + Formatters.clock(abs(last.seconds - first.seconds)) + " desde " + first.id.formatted(.dateTime.day().month()))
                Chart(values) { v in
                    LineMark(x: .value("Fecha", v.id), y: .value("Tiempo", v.seconds)).foregroundStyle(Color.brand).symbol(.circle)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartYAxis { AxisMarks { v in
                    AxisGridLine()
                    AxisValueLabel { if let n = v.as(Double.self) { Text(Formatters.clock(n)) } }
                } }.frame(height: 150)
            } else { Text("Faltan semanas con datos para comparar.").font(.caption) }
        }
    }
}
