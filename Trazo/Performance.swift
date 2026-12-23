import Foundation
import CoreLocation

enum Performance {
    struct Prediction: Identifiable {
        let distance: Double
        let seconds: Double
        var id: Double { distance }
        var lower: Double { seconds * 0.975 }
        var upper: Double { seconds * 1.025 }
    }

    struct Forecast {
        let predictions: [Prediction]
        let count: Int
        let bestDate: Date
        let weeklyKm: Double
    }

    static func vdot(distance: Double, seconds: Double) -> Double? {
        guard distance > 0, seconds > 0, distance.isFinite, seconds.isFinite else { return nil }
        let t = seconds / 60
        let v = distance / t
        let oxygen = -4.60 + 0.182258 * v + 0.000104 * v * v
        let fraction = 0.8 + 0.1894393 * exp(-0.012778 * t) + 0.2989558 * exp(-0.1932605 * t)
        let value = oxygen / fraction
        return value.isFinite && value > 0 ? value : nil
    }

    static func exponent(weeklyKm: Double) -> (half: Double, full: Double) {
        if weeklyKm >= 80 { return (1.06, 1.06) }
        if weeklyKm >= 50 { return (1.065, 1.08) }
        if weeklyKm >= 30 { return (1.075, 1.11) }
        return (1.09, 1.15)
    }

    static func forecast(runs: [RunRecord], now: Date = Date()) -> Forecast? {
        let cutoff = now.addingTimeInterval(-56 * 86400)
        let recent = runs.filter { $0.startDate >= cutoff && $0.startDate <= now }
        let weekly = recent.reduce(0) { $0 + max(0, $1.distance) / 1000 } / 8
        let eligible: [(run: RunRecord, time: Double, value: Double)] = recent.compactMap { run in
            let rpe = run.rpe ?? 7
            guard (6...10).contains(rpe) else { return nil }
            let time = run.duration * (1 - 0.015 * Double(10 - rpe))
            guard let value = vdot(distance: run.distance, seconds: time) else { return nil }
            return (run, time, value)
        }
        guard let best = eligible.max(by: { $0.value < $1.value }) else { return nil }
        func solve(_ distance: Double) -> Double? {
            var lo = 1.0
            var hi = 86400.0
            guard let fast = vdot(distance: distance, seconds: lo), fast >= best.value,
                  let slow = vdot(distance: distance, seconds: hi), slow <= best.value else { return nil }
            for _ in 0..<80 {
                let mid = (lo + hi) / 2
                if (vdot(distance: distance, seconds: mid) ?? 0) > best.value { lo = mid }
                else { hi = mid }
            }
            return (lo + hi) / 2
        }
        let k = exponent(weeklyKm: weekly)
        guard let five = solve(5000), let ten = solve(10000) else { return nil }
        let half = best.time * pow(21100 / best.run.distance, k.half)
        let full = best.time * pow(42200 / best.run.distance, k.full)
        guard half.isFinite, full.isFinite else { return nil }
        return Forecast(predictions: [
            Prediction(distance: 5000, seconds: five), Prediction(distance: 10000, seconds: ten),
            Prediction(distance: 21100, seconds: half), Prediction(distance: 42200, seconds: full)
        ], count: eligible.count, bestDate: best.run.startDate, weeklyKm: weekly)
    }
}

struct PersonalMark: Identifiable {
    let distance: Double
    let seconds: Double
    let run: RunRecord
    let verified: Bool
    var id: Double { distance }
}

enum PersonalRecords {
    static let distances: [Double] = [1000, 5000, 10000, 21100, 42200]

    // Interpolate both ends of each candidate window on the distance axis.
    static func best(in run: RunRecord, distance target: Double) -> PersonalMark? {
        let points = run.points
        guard run.distance >= target, points.count >= 2 else { return nil }
        let verified = points.allSatisfy { $0.elapsed != nil }
        var ds: [Double] = []
        var ts: [Double] = []
        var previousLocation: CLLocation?
        for p in points {
            let time = verified ? (p.elapsed ?? p.time) : p.time
            guard p.latitude.isFinite, p.longitude.isFinite, abs(p.latitude) <= 90,
                  abs(p.longitude) <= 180, p.distance.isFinite, time.isFinite,
                  p.distance >= 0, time >= 0 else { return nil }
            if let d = ds.last, let t = ts.last {
                guard p.distance >= d, time > t, (p.distance - d) / (time - t) <= 12 else { return nil }
                if let previousLocation, p.distance > d {
                    let location = CLLocation(latitude: p.latitude, longitude: p.longitude)
                    let displacement = location.distance(from: previousLocation)
                    let increment = p.distance - d
                    guard displacement <= max(30, increment * 2),
                          displacement >= min(10, increment * 0.4) else { return nil }
                }
                if p.distance == d { continue }
            }
            ds.append(p.distance)
            ts.append(time)
            previousLocation = CLLocation(latitude: p.latitude, longitude: p.longitude)
        }
        guard let first = ds.first, let last = ds.last, last - first >= target else { return nil }
        func timeAt(_ d: Double) -> Double {
            if d <= first { return ts[0] }
            if d >= last { return ts[ts.count - 1] }
            var lo = 0, hi = ds.count - 1
            while hi - lo > 1 {
                let mid = (lo + hi) / 2
                if ds[mid] <= d { lo = mid } else { hi = mid }
            }
            return ts[lo] + (ts[hi] - ts[lo]) * (d - ds[lo]) / (ds[hi] - ds[lo])
        }
        var fastest = Double.infinity
        for d in ds {
            if d + target <= last { fastest = min(fastest, timeAt(d + target) - timeAt(d)) }
            if d - target >= first { fastest = min(fastest, timeAt(d) - timeAt(d - target)) }
        }
        guard fastest.isFinite, fastest > 0 else { return nil }
        return PersonalMark(distance: target, seconds: fastest, run: run, verified: verified)
    }

    static func marks(_ runs: [RunRecord]) -> [PersonalMark] {
        distances.compactMap { distance in
            let candidates = runs.compactMap { best(in: $0, distance: distance) }
            let verified = candidates.filter(\.verified)
            return (verified.isEmpty ? candidates : verified).min { $0.seconds < $1.seconds }
        }
    }
}
