import SwiftUI

@main
struct TrazoApp: App {
    @State private var store = DataStore()
    @State private var tracker = RunTracker()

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
            .onOpenURL { url in
                guard url.scheme == "trazo", url.host == "run" else { return }
                switch url.path {
                case "/pause": tracker.pause()
                case "/resume": tracker.resume()
                default: break
                }
            }
        }
    }
}
