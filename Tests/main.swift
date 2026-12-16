import CoreLocation
import Foundation

var calendar = Calendar(identifier: .gregorian)
calendar.firstWeekday = 2
calendar.timeZone = TimeZone(identifier: "America/New_York")!
let today = calendar.date(from: DateComponents(year: 2026, month: 2, day: 18))!
var settings = CoachSettings()
func planner(_ baseline: Double) throws -> TrainingPlanner {
    try TrainingPlanner(settings: settings, baseline: baseline, today: today, calendar: calendar)
}

let response = #"{"weeks":12,"rationale":"Базовый цикл","growthPercent":90,"recoveryEvery":3,"intervals":true}"#
let strategy = TrainingStrategy.decode(response, raceWeeks: nil)!
precondition(TrainingStrategy.decode("нет ответа", raceWeeks: nil) == nil)
precondition(TrainingStrategy.decode(response, raceWeeks: 10) == nil)
precondition(TrainingStrategy.decode(#"{"weeks":900,"rationale":"x"}"#, raceWeeks: nil) == nil)
var checks = 0
for days in 2...6 {
    settings.weekdays = Array([2, 4, 6, 1, 3, 5].prefix(days))
    for base in [5.0, 20, 40, 200] {
        for tired in [true, false] {
            settings.tired = tired
            for advice in [strategy, nil] {
                let plan = try planner(base).makePlan(strategy: advice)
                let rows = plan.workouts
                precondition(rows.count == days * plan.weeks)
                precondition(Set(rows.map(\.day)).count == rows.count)
                precondition(rows.allSatisfy { settings.weekdays.contains(calendar.component(.weekday, from: $0.day)) })
                precondition(rows.allSatisfy { (0.5...45).contains($0.kilometers) && !$0.explanation.isEmpty })
                if tired || advice == nil { precondition(!rows.contains { $0.intervals.enabled }) }
                var previous = base
                for index in stride(from: 0, to: rows.count, by: days) {
                    let week = rows[index..<(index + days)]
                    let km = week.reduce(0.0) { $0 + $1.kilometers }
                    precondition(km <= max(previous * 1.15, previous + 2) + 0.001)
                    precondition(week.filter { $0.intervals.enabled }.count <= 1)
                    for run in week where run.title == "Длительный бег" {
                        precondition(run.kilometers <= km * 0.45 + 0.001)
                    }
                    previous = km
                }
                checks += 1
            }
        }
    }
}
settings = CoachSettings()
settings.pain = true
precondition((try? planner(20)) == nil)
settings.pain = false
precondition((try? planner(0)) == nil)
settings.weekdays = [3, 3]
precondition((try? planner(20)) == nil)
settings.weekdays = [3, 5, 7]
let start = try planner(20).start
for days in [27, 28, 29, 30, 364, 365] {
    settings.raceDate = calendar.date(byAdding: .day, value: days, to: start)
    if days < 28 || days > 364 {
        precondition((try? planner(20)) == nil)
    } else {
        let plan = try planner(20).makePlan(strategy: nil)
        precondition(plan.workouts.allSatisfy { $0.day < settings.raceDate! })
        precondition(plan.workouts.count == days / 7 * 3 + (days == 30 ? 1 : 0))
    }
}
print("PASS: \(checks) plans plus calendar, provider response and input checks")

for input in ["0", "-1", "200,1", "2.75", "7,", "1e2", "NaN", ""] {
    precondition(WeeklyGoal.parse(input) == nil)
}
for input in ["7,5", " 7.5 "] {
    precondition(WeeklyGoal.parse(input) == 7.5)
}
for tenths in 1...2000 {
    let km = Double(tenths) / 10
    precondition(WeeklyGoal.parse(WeeklyGoal.label(km)) == km)
}
precondition(WeeklyGoal.remaining(7.5, total: 7.5) == "Цель выполнена")
precondition(WeeklyGoal.remaining(7.5, total: 7.49) == "Осталось меньше 100 м")
precondition(WeeklyGoal.remaining(7.5, total: 7.3) == "Осталось 0,2 км")
print("PASS: 2000 weekly targets, decimal input, bounds and remaining distance")

func testTracking() throws {
    let epoch = Date(timeIntervalSince1970: 1_700_000_000)
    func fix(_ seconds: Int, _ east: Double, _ north: Double = 0,
             accuracy: Double = 4, speed: Double = 3) -> RoutePoint {
        let c = CLLocationCoordinate2D(latitude: north / 110574, longitude: east / 111319.49)
        let location = CLLocation(coordinate: c, altitude: 0, horizontalAccuracy: accuracy,
                                  verticalAccuracy: 5, course: 90, speed: speed,
                                  timestamp: epoch.addingTimeInterval(Double(seconds)))
        var p = RoutePoint(location: location)
        p.speedAccuracy = 0.3
        return p
    }
    let area = DownloadedArea(south: -0.01, west: -0.01, north: 0.01, east: 0.001)
    func replay(_ fixes: [RoutePoint], switchMaps: Bool = false, resume: Bool = false) -> [RoutePoint] {
        var filter = DistanceFilter()
        var selection = MapSelection()
        var modes = Set<Bool>()
        var output: [RoutePoint] = []
        for (i, p) in fixes.enumerated() {
            if switchMaps {
                selection.update(p.coordinate, areas: [area])
                modes.insert(selection.offline(mode: "automatic", connected: i % 4 != 0))
            }
            if let accepted = filter.accept(p, since: epoch, elapsed: 0,
                                           now: epoch.addingTimeInterval(1000), resuming: resume) {
                output.append(accepted)
            }
        }
        if switchMaps { precondition(modes.count == 2) }
        return output
    }
    func distance(_ points: [RoutePoint]) -> Double {
        points.reduce(0.0) { $0 + ($1.distanceFromPreviousMeters ?? 0) }
    }
    var mode = MapSelection()
    mode.update(fix(0, 110).coordinate, areas: [area])
    precondition(!mode.covered)
    mode.update(fix(0, 70).coordinate, areas: [area])
    precondition(mode.offline(mode: "automatic", connected: true))
    mode.update(fix(0, 110).coordinate, areas: [area])
    precondition(mode.covered && !mode.offline(mode: "online", connected: false))
    mode.update(fix(0, 115).coordinate, areas: [area])
    precondition(!mode.covered && mode.offline(mode: "automatic", connected: false))
    precondition(mode.offline(mode: "offline", connected: true))
    let straight = (0...100).map { fix($0, Double($0 * 3)) }
    let baseline = replay(straight)
    precondition(abs(distance(baseline) - 300) < 1)
    let switched = replay(straight, switchMaps: true)
    precondition(distance(switched) == distance(baseline) && switched.map(\.id) == baseline.map(\.id))
    let turn = (0...60).map { i in fix(i, Double(min(i, 30) * 3), Double(max(i - 30, 0) * 3)) }
    precondition(abs(distance(replay(turn)) - 180) < 1)
    let rest = (0...90).map { i in fix(i, i % 2 == 0 ? 4 : -4, accuracy: 8, speed: 0) }
    precondition(distance(replay(rest)) == 0 && replay(rest).recoveryNote() == nil)
    let noise = (0...60).map { i in fix(i, Double(i * 3), i % 2 == 0 ? -2 : 2, accuracy: 12) }
    let raw = RouteGeometry.distance(of: noise.map(\.coordinate))
    let smooth = distance(replay(noise))
    precondition(abs(smooth - 180) < 15 && abs(smooth - 180) < abs(raw - 180))
    let jumps = replay([fix(-1, 66), fix(0, 0), fix(0, 3), fix(1, 400), fix(2, 6),
                        fix(3, 10, accuracy: 80), fix(4, 12), fix(1005, 600)])
    precondition(jumps.count == 3 && abs(distance(jumps) - 12) < 1)
    let gap = [fix(0, 0), fix(1, 3), fix(50, 150)]
    precondition(replay(gap).count == 2)
    let recovered = replay(gap + [fix(51, 153), fix(52, 156)])
    precondition(recovered.count == 4 && recovered[2].source == .straight)
    precondition(abs(distance(recovered) - 156) < 1 && recovered.recordedLines.count == 2)
    let missing = replay([fix(0, 0), fix(50, 2000), fix(51, 2003)])
    precondition(distance(missing) == 0 && missing.last?.source == .missing)
    let resumed = replay([fix(101, 800), fix(102, 803)], resume: true)
    precondition(resumed.first?.source == .resume && abs(distance(resumed) - 3) < 1)
    precondition(DistanceFilter.stepEstimate(steps: 120, sensorMeters: 135, stride: 1.25, seconds: 50) == 150)
    precondition(DistanceFilter.stepEstimate(steps: 120, sensorMeters: 135, stride: nil, seconds: 50) == 135)
    precondition(DistanceFilter.stepEstimate(steps: 800, sensorMeters: 800, stride: nil, seconds: 50) == nil)
    precondition(DistanceFilter.stepEstimate(steps: 0, sensorMeters: 0, stride: nil, seconds: 50) == nil)
    let resumedAt = epoch.addingTimeInterval(80)
    precondition(DistanceFilter.unrecordedStart(segment: resumedAt, lastFix: epoch,
                 end: epoch.addingTimeInterval(92)) == nil)
    precondition(DistanceFilter.unrecordedStart(segment: resumedAt, lastFix: epoch,
                 end: epoch.addingTimeInterval(110)) == resumedAt)
    precondition(DistanceFilter.unrecordedStart(segment: epoch, lastFix: resumedAt,
                 end: epoch.addingTimeInterval(110)) == resumedAt)
    precondition([RoutePoint]().recoveryNote(trailing: 63)?.contains("63") == true)
    var legacy = fix(0, 0)
    legacy.speed = nil
    legacy.speedAccuracy = nil
    let decoded = try JSONDecoder().decode(RoutePoint.self, from: JSONEncoder().encode(legacy))
    precondition(decoded.source == nil && decoded.speed == nil)
    let run = RunRecord(id: UUID(), startedAt: epoch, duration: 102,
                        distanceMeters: distance(recovered + resumed), points: recovered + resumed)
    precondition(run.fastestTime(forDistanceMeters: 100) == nil)
    let finished = RunRecord(id: UUID(), startedAt: epoch, duration: 400,
                             distanceMeters: distance(baseline) + 750, points: baseline, trailingGapMeters: 750)
    let restored = try JSONDecoder().decode(RunRecord.self, from: JSONEncoder().encode(finished))
    precondition(restored.kilometerSplits.count == 1 && restored.kilometerMarkers.isEmpty)
    precondition(restored.recoveryNote?.contains("750") == true && restored.points.count == baseline.count)
    precondition(restored.fastestTime(forDistanceMeters: 1000) == nil)
    print("PASS: missing GPS at pause and finish, saved estimate, no synthetic positions or records")
    let file = try GPXExporter.export(run)
    defer { try? FileManager.default.removeItem(at: file) }
    let xml = try String(contentsOf: file, encoding: .utf8)
    precondition(xml.components(separatedBy: "<trkseg>").count == 4)
    print("PASS: GPS, turn, stop, jump, gap, stride, resume, GPX, maps. 300 m with switches:", distance(switched))
    print("Simulated noisy 180 m track, raw vs filtered:", raw, smooth)
}

try testTracking()
