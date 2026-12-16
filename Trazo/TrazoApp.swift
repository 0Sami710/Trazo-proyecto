import SwiftUI

@main
struct TrazoApp: App {
    @State private var store = DataStore()

    var body: some Scene {
        WindowGroup {
            TabView {
                RoutesListView()
                    .tabItem { Label("Rutas", systemImage: "map") }

                CalendarTabView()
                    .tabItem { Label("Calendario", systemImage: "calendar") }
            }
            .environment(store)
            .tint(Color.brand)
        }
    }
}
