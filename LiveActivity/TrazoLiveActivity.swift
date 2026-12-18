import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct TrazoLiveActivityBundle: WidgetBundle {
    var body: some Widget {
        TrazoRunLiveActivity()
    }
}

struct TrazoRunLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RunActivityAttributes.self) { context in
            LockScreenRunView(context: context)
                .activityBackgroundTint(Color.black)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    MetricView(title: "RITMO ACTUAL", value: pace(context.state.currentPaceSecondsPerKm))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    MetricView(title: "RITMO MEDIO", value: pace(context.state.averagePaceSecondsPerKm))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 12) {
                        MetricView(title: "DISTANCIA", value: distance(context.state.distanceMeters))
                        Spacer(minLength: 4)
                        RunControlButton(isPaused: context.state.isPaused, compact: true)
                    }
                }
            } compactLeading: {
                Image(systemName: context.state.isPaused ? "pause.fill" : "figure.run")
            } compactTrailing: {
                Text(distance(context.state.distanceMeters))
                    .monospacedDigit()
            } minimal: {
                Image(systemName: context.state.isPaused ? "pause.fill" : "figure.run")
            }
            .keylineTint(.green)
        }
    }
}

private struct LockScreenRunView: View {
    let context: ActivityViewContext<RunActivityAttributes>

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(context.attributes.routeName, systemImage: context.state.isPaused ? "pause.circle.fill" : "figure.run")
                    .font(.headline)
                Spacer()
                if context.state.isPaused {
                    Text("PAUSADA")
                        .font(.caption.bold())
                        .foregroundStyle(.yellow)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 0) {
                MetricView(title: "RITMO ACTUAL", value: pace(context.state.currentPaceSecondsPerKm))
                Spacer(minLength: 4)
                MetricView(title: "RITMO MEDIO", value: pace(context.state.averagePaceSecondsPerKm))
                Spacer(minLength: 4)
                MetricView(title: "DISTANCIA", value: distance(context.state.distanceMeters))
                RunControlButton(isPaused: context.state.isPaused, compact: false)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Carrera. Ritmo actual \(pace(context.state.currentPaceSecondsPerKm)), ritmo medio \(pace(context.state.averagePaceSecondsPerKm)), distancia \(distance(context.state.distanceMeters))")
    }
}

private struct MetricView: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }
}

private struct RunControlButton: View {
    let isPaused: Bool
    let compact: Bool

    var body: some View {
        if isPaused {
            if compact {
                Button(intent: ResumeRunIntent()) {
                    Label("Reanudar", systemImage: "play.fill").font(.caption.bold())
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
            } else {
                Button(intent: ResumeRunIntent()) {
                    Label("Reanudar", systemImage: "play.fill").font(.caption2.bold())
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
            }
        } else if compact {
            Button(intent: PauseRunIntent()) {
                Label("Pausar", systemImage: "pause.fill").font(.caption.bold())
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
        } else {
            Button(intent: PauseRunIntent()) {
                Label("Pausar", systemImage: "pause.fill").font(.caption2.bold())
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
        }
    }
}

struct PauseRunIntent: AppIntent {
    static var title: LocalizedStringResource = "Pausar carrera"
    static var openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        .result(opensIntent: OpenURLIntent(URL(string: "trazo://run/pause")!))
    }
}

struct ResumeRunIntent: AppIntent {
    static var title: LocalizedStringResource = "Reanudar carrera"
    static var openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        .result(opensIntent: OpenURLIntent(URL(string: "trazo://run/resume")!))
    }
}

private func pace(_ secondsPerKm: Double?) -> String {
    guard let secondsPerKm, secondsPerKm.isFinite, secondsPerKm > 0 else { return "--:--" }
    let wholeSeconds = Int(secondsPerKm.rounded())
    return String(format: "%d:%02d", wholeSeconds / 60, wholeSeconds % 60)
}

private func distance(_ meters: Double) -> String {
    String(format: "%.2f km", meters / 1000)
}
