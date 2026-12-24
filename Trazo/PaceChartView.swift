import SwiftUI

struct PaceChartView: View {
    let run: RunRecord

    private struct Sample {
        let distance: Double
        let pace: Double
        let connected: Bool
    }

    private var samples: [Sample] {
        guard run.points.count > 1 else { return [] }
        var result: [Sample] = []
        var anchor = run.points[0]
        var connected = false
        for point in run.points.dropFirst() {
            let distance = point.distance - anchor.distance
            let time = point.time - anchor.time
            if distance < 0 || time <= 0 || time > 30 {
                anchor = point
                connected = false
                continue
            }
            if distance < 100 { continue }
            let pace = time / distance * 1000
            if (120...1800).contains(pace) {
                result.append(Sample(distance: point.distance, pace: pace, connected: connected))
                connected = true
            } else {
                connected = false
            }
            anchor = point
        }
        return result
    }

    var body: some View {
        let values = samples
        if values.count >= 2, run.distance > 0 {
            let fast = values.map(\.pace).min() ?? 0
            let slow = values.map(\.pace).max() ?? 0
            VStack(alignment: .leading, spacing: 6) {
                Text("Ritmo").font(.headline)
                GeometryReader { geometry in
                    Path { path in
                        let range = max(30, slow - fast)
                        for value in values {
                            let x = geometry.size.width * CGFloat(value.distance / run.distance)
                            let y = geometry.size.height * CGFloat((value.pace - fast) / range)
                            let point = CGPoint(x: x, y: y)
                            if value.connected { path.addLine(to: point) }
                            else { path.move(to: point) }
                        }
                    }
                    .stroke(Color.blue, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }
                .frame(height: 90)
                HStack {
                    Text("Rápido \(Formatters.pace(fast)) /km")
                    Spacer()
                    Text("Lento \(Formatters.pace(slow)) /km")
                }.font(.caption2).foregroundStyle(.secondary)
                HStack {
                    Text("0")
                    Spacer()
                    Text(Formatters.distance(run.distance))
                }.font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}
