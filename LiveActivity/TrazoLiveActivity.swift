import ActivityKit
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
                    MetricView(title: "Ritmo", value: pace(context.state.currentPaceSecondsPerKm))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    MetricView(title: "Distancia", value: distance(context.state.distanceMeters))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Text(context.state.isPaused ? "Pausada" : "Ritmo medio")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(context.state.isPaused ? "" : pace(context.state.averagePaceSecondsPerKm))
                            .fontWeight(.semibold)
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
                Spacer(minLength: 8)
                MetricView(title: "RITMO MEDIO", value: pace(context.state.averagePaceSecondsPerKm))
                Spacer(minLength: 8)
                MetricView(title: "DISTANCIA", value: distance(context.state.distanceMeters))
            }
        }
        .foregroundStyle(.white)
        .padding(.vertical, 8)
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

private func pace(_ secondsPerKm: Double?) -> String {
    guard let secondsPerKm, secondsPerKm.isFinite, secondsPerKm > 0 else { return "--:--" }
    let wholeSeconds = Int(secondsPerKm.rounded())
    return String(format: "%d:%02d", wholeSeconds / 60, wholeSeconds % 60)
}

private func distance(_ meters: Double) -> String {
    String(format: "%.2f km", meters / 1000)
}
