import SwiftUI
import UIKit

struct ImportJSONView: View {
    @Environment(DataStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var result = ImportResult()
    @State private var addToCalendar = false
    @State private var isImporting = false
    @State private var alertText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ZStack(alignment: .topLeading) {
                        TextEditor(text: $text)
                            .font(.system(.footnote, design: .monospaced))
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .frame(minHeight: 180)

                        if text.isEmpty {
                            Text("Pega aquí el JSON…")
                                .font(.footnote)
                                .foregroundStyle(.tertiary)
                                .padding(.top, 8)
                                .padding(.leading, 5)
                                .allowsHitTesting(false)
                        }
                    }

                    if !text.isEmpty {
                        Button("Borrar texto", role: .destructive) {
                            text = ""
                        }
                    }
                } header: {
                    Text("JSON")
                }

                if !result.events.isEmpty {
                    Section {
                        ForEach(result.events) { event in
                            EventRow(event: event, showDate: true)
                        }
                    } header: {
                        Text("Vista previa (\(result.events.count))")
                    }

                    Section {
                        Toggle("Añadir también al Calendario del iPhone", isOn: $addToCalendar)
                    }
                }

                if !result.errors.isEmpty {
                    Section {
                        ForEach(Array(result.errors.enumerated()), id: \.offset) { item in
                            Label(item.element, systemImage: "exclamationmark.triangle")
                                .font(.footnote)
                                .foregroundStyle(.orange)
                        }
                    } header: {
                        Text("Avisos")
                    }
                }

                Section {
                    DisclosureGroup("Formato esperado") {
                        Text(EventImporter.exampleJSON)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)

                        Text(EventImporter.formatHelp)
                            .font(.footnote)
                            .foregroundStyle(.secondary)

                        Button("Copiar formato") {
                            UIPasteboard.general.string = EventImporter.exampleJSON
                        }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Importar JSON")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    PasteButton(payloadType: String.self) { strings in
                        if let first = strings.first {
                            text = first
                        }
                    }
                    .labelStyle(.iconOnly)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Importar") {
                        Task { await importEvents() }
                    }
                    .disabled(result.events.isEmpty || isImporting)
                }
            }
            .onChange(of: text) {
                result = EventImporter.parse(text)
            }
            .alert(
                "Importación",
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

    private func importEvents() async {
        guard !isImporting else { return }
        isImporting = true

        let filtered = store.filterNew(result.events)
        var fresh = filtered.fresh

        var calendarProblem: String?
        if addToCalendar && !fresh.isEmpty {
            do {
                try await CalendarService.add(fresh.map { CalendarEntry(event: $0, routeName: nil) })
                for index in fresh.indices {
                    fresh[index].addedToCalendar = true
                }
            } catch {
                calendarProblem = error.localizedDescription
            }
        }

        store.addEvents(fresh)
        isImporting = false

        var message: String
        if fresh.isEmpty {
            message = "No se añadió nada: todos los eventos ya existían."
        } else if fresh.count == 1 {
            message = "Se añadió 1 evento."
        } else {
            message = "Se añadieron \(fresh.count) eventos."
        }
        if filtered.duplicates > 0 && !fresh.isEmpty {
            message += " \(filtered.duplicates) ya existían y se omitieron."
        }
        if let calendarProblem {
            message += " No se pudieron añadir al Calendario del iPhone: \(calendarProblem)"
        }
        alertText = message
    }
}
