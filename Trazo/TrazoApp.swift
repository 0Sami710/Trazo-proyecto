import SwiftUI

@main
struct TrazoApp: App {
    @State private var store = DataStore()
    @State private var tracker: RunTracker

    init() {
        let tracker = RunTracker()
        _tracker = State(initialValue: tracker)
        RunTracker.shared = tracker
    }

    var body: some Scene {
        WindowGroup {
            TabView {
                RoutesListView()
                    .tabItem { Label("Rutas", systemImage: "map") }

                CalendarTabView()
                    .tabItem { Label("Calendario", systemImage: "calendar") }

                RunTabView()
                    .tabItem { Label("Correr", systemImage: "figure.run") }
            }
            .environment(store)
            .environment(tracker)
            .tint(Color.brand)
        }
    }
}
