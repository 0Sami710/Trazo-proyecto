import SwiftUI

@main
struct TrazoApp: App {
    @State private var store = DataStore()
    @State private var tracker: RunTracker
    @State private var selectedTab = 0
    @State private var openEventID: UUID?

    init() {
        let tracker = RunTracker()
        _tracker = State(initialValue: tracker)
        RunTracker.shared = tracker
    }

    var body: some Scene {
        WindowGroup {
            TabView(selection: $selectedTab) {
                RunTabView()
                    .tabItem { Label("Correr", systemImage: "figure.run") }
                    .tag(0)

                CalendarTabView(openEventID: $openEventID)
                    .tabItem { Label("Calendario", systemImage: "calendar") }
                    .tag(1)

                RoutesListView()
                    .tabItem { Label("Rutas", systemImage: "map") }
                    .tag(2)

                PredictionsView()
                    .tabItem { Label("Predicciones", systemImage: "chart.line.uptrend.xyaxis") }
                    .tag(3)
            }
            .environment(store)
            .environment(tracker)
            .tint(Color.brand)
            .onOpenURL { url in
                guard url.scheme == "trazo-events", url.host == "event",
                      let id = UUID(uuidString: url.lastPathComponent) else { return }
                selectedTab = 1
                openEventID = id
            }
        }
    }
}
