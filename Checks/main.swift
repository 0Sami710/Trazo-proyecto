import Foundation
import CoreLocation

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
near(custom.predictions[2].seconds, 1500 * pow(3.0, 1.09))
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
let originalPath = PathSimplifier.decimate(recorded.path, minSpacing: 8)
precondition(recorded.matchesSavedPath(originalPath, distance: 6000))
precondition(!recorded.matchesSavedPath(Array(originalPath.dropLast()), distance: 6000))
near(recorded.position(at: 450)!.longitude, 0.015, tolerance: 0.000001)
let sample = recorded.points[3]
precondition(recorded.comparison(time: 890, meters: 3000, point: sample)?.ahead == true)
precondition(recorded.comparison(time: 910, meters: 3000, point: sample)?.ahead == false)
precondition(recorded.comparison(time: 900, meters: 3000, point: sample)?.ahead == nil)
recorded.points[2].distance = 100000
precondition(PersonalRecords.best(in: recorded, distance: 5000) == nil)
var guide = SessionGuide(plan: IntervalPlan(), ghostID: recorded.id)
precondition(guide.skip(at: 30, meters: 100, expected: 0, finish: false))
precondition(guide.phase == 1 && guide.origin == 100)
precondition(!guide.skip(at: 30, meters: 100, expected: 0, finish: false))
precondition(guide.advance(270, 900) && guide.phase == 2)
precondition(guide.skip(at: 300, meters: 930, expected: 2, finish: false))
precondition(guide.skip(at: 360, meters: 1100, expected: 3, finish: false))
precondition(guide.skip(at: 365, meters: 1110, expected: 4, finish: true))
precondition(!guide.advance(1000, 4400))
let encodedGuide = try JSONEncoder().encode(guide)
let recovered = try JSONDecoder().decode(SessionGuide.self, from: encodedGuide)
precondition(recovered.report?.skipped == [0, 2, 3])
precondition(recovered.report?.stopped == true && recovered.ghostID == recorded.id)
var direct = SessionGuide(plan: IntervalPlan(warmupMinutes: 0, repeats: 2, recoverySeconds: 0, cooldownMinutes: 0))
precondition(direct.advance(0, 0) && direct.phase == 1)
precondition(direct.skip(at: 240, meters: 800, expected: 1, finish: false))
precondition(direct.phase == 3 && direct.skipped == nil)
precondition(direct.advance(480, 1600) && direct.phase == 5)
print("Performance, ghost and interval checks passed")
