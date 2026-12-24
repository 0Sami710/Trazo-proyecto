import Foundation

// Only the types referenced by RunModels outside the performance calculations.
struct Coordinate: Equatable { var latitude: Double; var longitude: Double }
struct ElevationStats: Codable {}

func run(_ distance: Double, _ seconds: Double, days: Double = 0, rpe: Int? = nil) -> RunRecord {
    RunRecord(startDate: Date().addingTimeInterval(-days * 86400), duration: seconds,
              distance: distance, points: [], splits: [], elevation: nil, routeID: nil,
              usedBarometer: false, rpe: rpe)
}
func near(_ a: Double, _ b: Double, tolerance: Double = 0.01) {
    precondition(abs(a - b) < tolerance, "Expected \(a) near \(b)")
}
for (volume, half, full) in [(29.9, 1.09, 1.15), (30.0, 1.075, 1.11),
                             (50.0, 1.065, 1.08), (80.0, 1.06, 1.06)] {
    let k = Performance.exponent(weeklyKm: volume)
    near(k.half, half)
    near(k.full, full)
}
let forecast = Performance.forecast(runs: [run(5000, 1500, rpe: 10)])!
near(forecast.predictions[0].seconds, 1500)
near(forecast.predictions[3].seconds, 1500 * pow(42200.0 / 5000, 1.15))
let defaultRPE = Performance.forecast(runs: [run(5000, 1500)])!
near(defaultRPE.predictions[0].seconds, 1500 * 0.955)
let custom = Performance.forecast(runs: [run(5000, 1500, rpe: 10)], targets: [3000, 10000, 15000])!
precondition(custom.predictions.count == 3)
precondition(custom.predictions.allSatisfy { $0.seconds > 0 && $0.seconds.isFinite })
near(custom.predictions[2].seconds, 1500 * pow(3.0, 1.15))
precondition(Performance.forecast(runs: [], targets: [5000]) == nil)
precondition(Performance.forecast(runs: [run(5000, 1500, rpe: 5), run(5000, 1500, days: 57)]) == nil)
var recorded = run(6000, 1800)
for index in 0...6 {
    let n = Double(index)
    let activeTime = n * 300.0
    let pauseTime: Double = index >= 3 ? 60.0 : 0.0
    let point = RunPoint(latitude: 0.0, longitude: n / 100.0, altitude: nil,
                         distance: n * 1000.0, time: activeTime,
                         elapsed: activeTime + pauseTime)
    recorded.points.append(point)
}
near(PersonalRecords.best(in: recorded, distance: 5000)!.seconds, 1560)
recorded.points[2].distance = 100000
precondition(PersonalRecords.best(in: recorded, distance: 5000) == nil)
print("Performance checks passed")
