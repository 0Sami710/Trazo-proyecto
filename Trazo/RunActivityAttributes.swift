import ActivityKit
import Foundation

struct RunActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var distanceMeters: Double
        var currentPaceSecondsPerKm: Double?
        var averagePaceSecondsPerKm: Double?
        var isPaused: Bool
        var guidance: String? = nil
        var ghostAhead: Bool? = nil
        var ghostText: String? = nil
    }

    var startedAt: Date
    var routeName: String
}

@MainActor
enum RunActivityService {
    static func start(state: RunActivityAttributes.ContentState, startedAt: Date) async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }

        // Evita dejar una actividad duplicada si se recupera una carrera tras cerrar la app.
        for activity in Activity<RunActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }

        let attributes = RunActivityAttributes(startedAt: startedAt, routeName: "Carrera")
        do {
            _ = try Activity.request(
                attributes: attributes,
                content: ActivityContent(state: state, staleDate: Date().addingTimeInterval(60)),
                pushType: nil
            )
        } catch {
            print("No se pudo iniciar la actividad en vivo: \(error)")
        }
    }

    static func update(state: RunActivityAttributes.ContentState) async {
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(60))
        for activity in Activity<RunActivityAttributes>.activities {
            await activity.update(content)
        }
    }

    static func finish(state: RunActivityAttributes.ContentState) async {
        let content = ActivityContent(state: state, staleDate: nil)
        for activity in Activity<RunActivityAttributes>.activities {
            await activity.end(content, dismissalPolicy: .after(Date().addingTimeInterval(10)))
        }
    }

    static func discard() async {
        for activity in Activity<RunActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}
