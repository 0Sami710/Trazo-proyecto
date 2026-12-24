import SwiftUI

// MARK: - Pestaña de calendario

struct CalendarTabView: View {
    @Binding var openEventID: UUID?
    @Environment(DataStore.self) private var store

    @State private var selectedDate = Date()
    @State private var displayedMonth = Date()
    @State private var editorTarget: EditorTarget?
    @State private var showImport = false
    @State private var showExport = false

    private struct EditorTarget: Identifiable {
        let id = UUID()
        let event: PlannedEvent?
        let date: Date
    }

    private var dayEvents: [PlannedEvent] {
        store.events(on: selectedDate)
    }

    /// Carreras grabadas ese día (incluye las que ya estaban en el historial).
    private var dayRuns: [RunRecord] {
        store.runs.filter { Calendar.current.isDate($0.startDate, inSameDayAs: selectedDate) }
    }

    private var upcomingRaces: [PlannedEvent] {
        store.upcomingRaces()
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                MonthGridView(
                    displayedMonth: $displayedMonth,
                    selectedDate: $selectedDate,
                    events: store.events,
                    completedDates: store.runs.map { $0.startDate }
                )
                .padding(.horizontal)
                .padding(.bottom, 8)

                List {
                    if !WidgetEvents.sharedContainerAvailable {
                        Section {
                            Label("Los widgets no tienen acceso compartido. Revisa la firma del grupo de apps al instalar Trazo.", systemImage: "exclamationmark.triangle")
                                .font(.footnote)
                        }
                    }
                    Section {
                        if dayEvents.isEmpty && dayRuns.isEmpty {
                            Text("Sin eventos este día")
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(dayEvents) { event in
                                Button {
                                    editorTarget = EditorTarget(event: event, date: event.date)
                                } label: {
                                    EventRow(event: event)
                                }
                                .buttonStyle(.plain)
                            }
                            .onDelete { offsets in
                                let items = offsets.map { dayEvents[$0] }
                                items.forEach { store.deleteEvent($0) }
                            }
                        }
                    } header: {
                        Text(selectedDate.formatted(date: .complete, time: .omitted))
                    }

                    if !dayRuns.isEmpty {
                        Section("Completadas") {
                            ForEach(dayRuns) { run in
                                NavigationLink {
                                    RunDetailView(run: run)
                                } label: {
                                    RunRow(run: run, tint: Color.green)
                                }
                            }
                        }
                    }

                    if !upcomingRaces.isEmpty {
                        Section("Próximas carreras") {
                            ForEach(upcomingRaces) { event in
                                Button {
                                    editorTarget = EditorTarget(event: event, date: event.date)
                                } label: {
                                    EventRow(event: event, showDate: true)
                                }
                                .buttonStyle(.plain)
                            }
                            .onDelete { offsets in
                                let items = offsets.map { upcomingRaces[$0] }
                                items.forEach { store.deleteEvent($0) }
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
            .navigationTitle("Calendario")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Hoy") {
                        selectedDate = Date()
                        displayedMonth = Date()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            editorTarget = EditorTarget(event: nil, date: selectedDate.at(hour: 7))
                        } label: {
                            Label("Nuevo evento", systemImage: "plus")
                        }

                        Button {
                            showImport = true
                        } label: {
                            Label("Importar JSON", systemImage: "square.and.arrow.down")
                        }

                        Button {
                            showExport = true
                        } label: {
                            Label("Exportar para IA", systemImage: "square.and.arrow.up")
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(item: $editorTarget) { target in
                EventEditorView(event: target.event, initialDate: target.date)
            }
            .sheet(isPresented: $showImport) {
                ImportJSONView()
            }
            .sheet(isPresented: $showExport) {
                AIExportView()
            }
        }
        .onAppear { openRequestedEvent() }
        .onChange(of: openEventID) { openRequestedEvent() }
    }

    private func openRequestedEvent() {
        guard let id = openEventID else { return }
        defer { openEventID = nil }
        guard let event = store.events.first(where: { $0.id == id }) else { return }
        selectedDate = event.date
        displayedMonth = event.date
        editorTarget = EditorTarget(event: event, date: event.date)
    }
}

// MARK: - Cuadrícula mensual

struct MonthGridView: View {
    @Binding var displayedMonth: Date
    @Binding var selectedDate: Date
    let events: [PlannedEvent]
    let completedDates: [Date]

    private let calendar = Calendar.current
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    private struct DayCell: Identifiable {
        let id: Int
        let date: Date?
    }

    private var monthTitle: String {
        let text = displayedMonth.formatted(.dateTime.month(.wide).year())
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    private var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let shift = calendar.firstWeekday - 1
        return Array(symbols[shift...]) + Array(symbols[..<shift])
    }

    private var cells: [DayCell] {
        guard let monthInterval = calendar.dateInterval(of: .month, for: displayedMonth),
              let dayCount = calendar.range(of: .day, in: .month, for: displayedMonth)?.count else {
            return []
        }
        let firstWeekday = calendar.component(.weekday, from: monthInterval.start)
        let offset = (firstWeekday - calendar.firstWeekday + 7) % 7

        var result: [DayCell] = (0..<offset).map { DayCell(id: $0, date: nil) }
        for day in 0..<dayCount {
            let date = calendar.date(byAdding: .day, value: day, to: monthInterval.start)
            result.append(DayCell(id: offset + day, date: date))
        }
        return result
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Button {
                    shiftMonth(-1)
                } label: {
                    Image(systemName: "chevron.left")
                        .padding(8)
                }

                Spacer()

                Text(monthTitle)
                    .font(.headline)

                Spacer()

                Button {
                    shiftMonth(1)
                } label: {
                    Image(systemName: "chevron.right")
                        .padding(8)
                }
            }

            HStack(spacing: 0) {
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { item in
                    Text(item.element)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }

            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(cells) { cell in
                    if let date = cell.date {
                        dayView(for: date)
                    } else {
                        Color.clear.frame(height: 42)
                    }
                }
            }
        }
    }

    private func kinds(on date: Date) -> [EventKind] {
        EventKind.allCases.filter { kind in
            events.contains { $0.kind == kind && calendar.isDate($0.date, inSameDayAs: date) }
        }
    }

    private func dayView(for date: Date) -> some View {
        let isSelected = calendar.isDate(date, inSameDayAs: selectedDate)
        let isToday = calendar.isDateInToday(date)
        let dayKinds = kinds(on: date)
        let hasRun = completedDates.contains { calendar.isDate($0, inSameDayAs: date) }
        let colors = dayKinds.map(\.color) + (hasRun ? [Color.green] : [])
        let textColor: Color = isSelected ? Color.white : (isToday ? Color.brand : Color.primary)

        return Button {
            selectedDate = date
        } label: {
            ZStack {
                Text("\(calendar.component(.day, from: date))")
                    .font(.body.weight(isToday ? .bold : .regular))
                    .foregroundStyle(textColor)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(isSelected ? Color.brand : Color.clear))
                if !colors.isEmpty {
                    ForEach(Array(colors.enumerated()), id: \.offset) { index, color in
                        Circle()
                            .trim(from: CGFloat(index) / CGFloat(colors.count),
                                  to: CGFloat(index + 1) / CGFloat(colors.count))
                            .stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .frame(width: 39, height: 39)
                    }
                }
            }
            .frame(height: 42)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    private func shiftMonth(_ value: Int) {
        if let newMonth = calendar.date(byAdding: .month, value: value, to: displayedMonth) {
            displayedMonth = newMonth
        }
    }
}

// MARK: - Fila de evento

struct EventRow: View {
    @Environment(DataStore.self) private var store

    let event: PlannedEvent
    var showDate = false

    private var subtitle: String {
        var parts: [String] = []
        if showDate {
            parts.append(event.date.formatted(date: .abbreviated, time: .shortened))
        } else {
            parts.append(event.date.formatted(date: .omitted, time: .shortened))
        }
        if let distanceKm = event.distanceKm {
            parts.append(Formatters.km(distanceKm))
        }
        if let route = store.route(withID: event.routeID) {
            parts.append(route.name)
        }
        return parts.joined(separator: " · ")
    }

    private var countdown: String? {
        guard event.kind == .race else { return nil }
        let calendar = Calendar.current
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: Date()),
            to: calendar.startOfDay(for: event.date)
        ).day ?? 0
        if days < 0 { return nil }
        if days == 0 { return "¡Hoy!" }
        if days == 1 { return "Mañana" }
        return "\(days) días"
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: event.kind.icon)
                .font(.body)
                .foregroundStyle(Color.white)
                .frame(width: 36, height: 36)
                .background(Circle().fill(event.kind.color))

            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                    .font(.headline)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if let countdown {
                Text(countdown)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.red)
            }

            if event.addedToCalendar {
                Image(systemName: "calendar.badge.checkmark")
                    .foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
    }
}
