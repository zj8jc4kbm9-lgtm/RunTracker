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
    let stable = [fix(0, 0), fix(1, 3), fix(2, 6)]
    precondition(DistanceFilter.stableStart(stable, now: epoch.addingTimeInterval(2)))
    precondition(!DistanceFilter.stableStart(stable, now: epoch.addingTimeInterval(7)))
    precondition(!DistanceFilter.stableStart([fix(0, 0), fix(1, 60), fix(2, 6)], now: epoch.addingTimeInterval(2)))
    precondition(!DistanceFilter.stableStart([fix(0, 0), fix(1, 3, accuracy: 18), fix(2, 6)], now: epoch.addingTimeInterval(2)))
    let ramp = (0...30).map { i in
        fix(i, 0).withTrackingMetrics(elapsedSeconds: Double(i), distanceFromPreviousMeters: i > 20 ? 4 : 2)
    }
    let atEnd = epoch.addingTimeInterval(30)
    precondition(DistanceFilter.livePace(ramp, since: epoch, now: atEnd) == 250)
    precondition(DistanceFilter.livePace(ramp, since: epoch.addingTimeInterval(27), now: atEnd) == nil)
    var resumedPace = ramp
    resumedPace[28].source = .resume
    precondition(DistanceFilter.livePace(resumedPace, since: epoch, now: atEnd) == nil)
    resumedPace[28].source = .steps
    precondition(DistanceFilter.livePace(resumedPace, since: epoch, now: atEnd) == nil)
    let bendEnd = fix(8, 12, 12).withTrackingMetrics(elapsedSeconds: 8, distanceFromPreviousMeters: 17)
    let fresh = StrideProfile()
    precondition(fresh.shortCorrection(from: fix(0, 0), to: bendEnd, steps: 20, sensorMeters: 24) == 24)
    precondition(fresh.shortCorrection(from: fix(0, 0), to: bendEnd, steps: 20, sensorMeters: 18) == nil)
    precondition(fresh.shortCorrection(from: fix(0, 0, speed: 0), to: bendEnd, steps: 20, sensorMeters: 24) == nil)
    precondition(fresh.shortCorrection(from: fix(0, 0), to: bendEnd, steps: 20, sensorMeters: 42) == nil)
    precondition(fresh.gapEstimate(steps: 10, sensorMeters: 12, seconds: 4, edge: true) == nil)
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
    let braking = replay([fix(0, 0), fix(1, 3), fix(5, 9, speed: 0),
                          fix(6, 12, speed: 0), fix(10, 10, speed: 0)])
    precondition(abs(distance(braking) - 9) < 0.1)
    let stopDrift = replay([fix(0, 0), fix(1, 3), fix(2, 11, speed: 0), fix(6, 3, speed: 0)])
    precondition(abs(distance(stopDrift) - 3) < 0.1)
    let weakStop = replay([fix(0, 0), fix(4, 6, accuracy: 18, speed: 0)])
    precondition(distance(weakStop) == 0)
    let noise = (0...60).map { i in fix(i, Double(i * 3), i % 2 == 0 ? -2 : 2, accuracy: 12) }
    let raw = RouteGeometry.distance(of: noise.map(\.coordinate))
    let smooth = distance(replay(noise))
    precondition(abs(smooth - 180) < 2 && abs(smooth - 180) < abs(raw - 180))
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
    let sparseFixes = (0...6).map { fix($0 * 20, Double($0 * 60)) }
    let sparseTrack = replay(sparseFixes)
    precondition(sparseTrack.count == 4 && abs(distance(sparseTrack) - 360) < 1)
    precondition(sparseTrack.dropFirst().allSatisfy { $0.source == .straight })
    precondition(sparseTrack.recordedLines.isEmpty)
    precondition(replay([fix(0, 0), fix(20, 900), fix(40, 120)]).count == 1)
    let coldTrack = replay([fix(0, 80, accuracy: 23), fix(1, 3), fix(2, 6)])
    precondition(coldTrack.count == 2 && abs(distance(coldTrack) - 3) < 0.1)
    func noSpeed(_ t: Int, _ x: Double) -> RoutePoint {
        var p = fix(t, x, accuracy: 12)
        p.speed = nil
        p.speedAccuracy = nil
        return p
    }
    let wobble = (0...60).map { noSpeed($0, $0 % 2 == 0 ? 0 : 9) }
    precondition(distance(replay(wobble)) == 0)
    let weakRun = (0...60).map { noSpeed($0, Double($0 * 3)) }
    precondition(abs(distance(replay(weakRun)) - 180) < 1)
    print("PASS: sparse fixes, cold start and weak GPS without speed")
    let resumed = replay([fix(101, 800), fix(102, 803)], resume: true)
    precondition(resumed.first?.source == .resume && abs(distance(resumed) - 3) < 1)
    precondition(DistanceFilter.stepEstimate(steps: 120, sensorMeters: 135, stride: 1.25, seconds: 50) == 150)
    precondition(DistanceFilter.stepEstimate(steps: 120, sensorMeters: 135, stride: nil, seconds: 50) == 135)
    precondition(DistanceFilter.stepEstimate(steps: 800, sensorMeters: 800, stride: nil, seconds: 50) == nil)
    precondition(DistanceFilter.stepEstimate(steps: 0, sensorMeters: 0, stride: nil, seconds: 50) == nil)
    let shortEnd = epoch.addingTimeInterval(8)
    precondition(DistanceFilter.unrecordedStart(segment: epoch, lastFix: nil, end: shortEnd, withSteps: true) == epoch)
    precondition(DistanceFilter.unrecordedStart(segment: epoch, lastFix: nil, end: shortEnd) == nil)
    precondition(DistanceFilter.unrecordedStart(segment: epoch, lastFix: epoch.addingTimeInterval(3), end: shortEnd, withSteps: true) == nil)
    precondition(DistanceFilter.covers(from: epoch, to: shortEnd, sampleStart: epoch, sampleEnd: shortEnd))
    precondition(!DistanceFilter.covers(from: epoch, to: shortEnd, sampleStart: epoch, sampleEnd: shortEnd.addingTimeInterval(-3)))
    let freshStride = StrideProfile()
    precondition(freshStride.gapEstimate(steps: 20, sensorMeters: 23, seconds: 8, edge: true) == 23)
    precondition(freshStride.gapEstimate(steps: 20, sensorMeters: 23, seconds: 8) == nil)
    precondition(freshStride.gapEstimate(steps: 2, sensorMeters: 3, seconds: 8, edge: true) == nil)
    precondition(freshStride.gapEstimate(steps: 20, sensorMeters: nil, seconds: 8, edge: true) == nil)
    precondition(freshStride.gapEstimate(steps: 20, sensorMeters: 80, seconds: 8, edge: true) == nil)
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
    precondition(restored.isValidForImport)
    var broken = baseline
    broken[1].distanceFromPreviousMeters = 1e30
    func validBackup(_ points: [RoutePoint], duration: Double = 110) -> Bool {
        RunRecord(id: UUID(), startedAt: epoch, duration: duration, distanceMeters: 300, points: points).isValidForImport
    }
    precondition(!validBackup(broken))
    precondition(!validBackup(baseline, duration: 1e25))
    broken[1] = baseline[1]
    broken[2].elapsedSeconds = 0
    precondition(!validBackup(broken))
    precondition(validBackup([legacy]))
    print("PASS: backup import rejects oversized segments, duration and backwards time; legacy GPS accepted")
    let file = try GPXExporter.export(run)
    defer { try? FileManager.default.removeItem(at: file) }
    let xml = try String(contentsOf: file, encoding: .utf8)
    precondition(xml.components(separatedBy: "<trkseg>").count == 4)
    print("PASS: GPS, turn, stop, jump, gap, stride, resume, GPX, maps. 300 m with switches:", distance(switched))
    let improved = RunRefinement.refine(replay(noise))
    let finalDistance = distance(improved.points)
    precondition(abs(finalDistance - 180) < 1)
    precondition(abs(finalDistance - smooth - improved.adjustment) < 0.0001)
    precondition(improved.points.map(\.longitude) == replay(noise).map(\.longitude))
    precondition(improved.points.map(\.latitude) == replay(noise).map(\.latitude))
    print("Simulated noisy 180 m, raw / live / saved:", raw, smooth, finalDistance)

    let calibrated = StrideProfile.calibration(baseline[0...60])!
    precondition(abs(calibrated.meters - 180) < 1)
    var dirty = baseline
    dirty[33].source = .steps
    precondition(StrideProfile.calibration(dirty[0...60]) == nil)
    dirty[33].source = nil
    dirty[33].speed = 0
    precondition(StrideProfile.calibration(dirty[0...60]) == nil)
    var profile = StrideProfile()
    for _ in 0..<2 { precondition(profile.learn(steps: 150, meters: 180, seconds: 60)) }
    precondition(profile.length(cadence: 2.5, speedHint: 3) == nil)
    precondition(profile.learn(steps: 150, meters: 180, seconds: 60))
    for _ in 0..<3 { precondition(profile.learn(steps: 150, meters: 120, seconds: 60)) }
    let decodedProfile = try JSONDecoder().decode(StrideProfile.self, from: JSONEncoder().encode(profile))
    precondition(decodedProfile.count == 6)
    precondition(decodedProfile.length(cadence: 2.5, speedHint: 3) == 1.2)
    precondition(decodedProfile.length(cadence: 2.5, speedHint: 2) == 0.8)
    precondition(decodedProfile.length(cadence: 2.5, speedHint: nil) == nil)
    precondition(decodedProfile.gapEstimate(steps: 10, sensorMeters: 12, seconds: 4, edge: true) == 12)
    precondition(decodedProfile.gapEstimate(steps: 75, sensorMeters: 86, seconds: 30) == 90)
    precondition(decodedProfile.gapEstimate(steps: 75, sensorMeters: 61, seconds: 30) == 60)
    precondition(decodedProfile.gapEstimate(steps: 75, sensorMeters: nil, seconds: 30) == nil)
    precondition(!profile.learn(steps: 25, meters: 300, seconds: 60))
    for _ in 0..<80 { _ = profile.learn(steps: 150, meters: 180, seconds: 60) }
    precondition(profile.count <= 60 && profile.length(cadence: 2.5, speedHint: 2) == 0.8)

    var state = MotionEvidence()
    state.cadenceTime = epoch
    state.cadence = 2.5
    state.speedHint = 3
    precondition(state.walkingSpeed(at: epoch, using: profile) == 3)
    precondition(state.walkingSpeed(at: epoch.addingTimeInterval(6), using: profile) == nil)
    for i in 0...25 {
        state.observe(acceleration: 0.01, rotation: 0.03, at: epoch.addingTimeInterval(Double(i) / 10))
    }
    precondition(state.stationary(at: epoch.addingTimeInterval(2.5)))
    precondition(!state.stationary(at: epoch.addingTimeInterval(6)))
    state.observe(acceleration: 0.01, rotation: 0.7, at: epoch.addingTimeInterval(2.6))
    precondition(!state.stationary(at: epoch.addingTimeInterval(2.6)))
    var stationaryFilter = DistanceFilter(), cadenceFilter = DistanceFilter()
    var stationaryDistance = 0.0, cadenceDistance = 0.0
    for i in 0...60 {
        var still = fix(i, i % 2 == 0 ? 0 : 7, accuracy: 9)
        still.speed = nil
        still.speedAccuracy = nil
        var quiet = MotionEvidence()
        quiet.quietSince = epoch.addingTimeInterval(-5)
        quiet.sampleTime = still.timestamp
        let halted = stationaryFilter.accept(still, since: epoch, elapsed: 0, now: still.timestamp,
                                             resuming: false, motion: quiet)
        stationaryDistance += halted?.distanceFromPreviousMeters ?? 0
        var running = noise[i]
        running.speed = nil
        running.speedAccuracy = nil
        state.cadenceTime = running.timestamp
        let active = cadenceFilter.accept(running, since: epoch, elapsed: 0, now: running.timestamp,
                                          resuming: false, motion: state, profile: profile)
        cadenceDistance += active?.distanceFromPreviousMeters ?? 0
    }
    precondition(stationaryDistance == 0 && abs(cadenceDistance - 180) < 4)
    print("PASS: stride profiles, stale sensors, device at rest and cadence without speed:", stationaryDistance, cadenceDistance)

    var gapPoints = recovered
    gapPoints[2].source = .steps
    gapPoints[2].distanceFromPreviousMeters = 150
    let route = [0.0, 60, 110, 180].map { PlannedRouteCoordinate(fix(0, $0).coordinate) }
    let estimated = EstimatedPath.matches(points: gapPoints, plan: route)
    precondition(estimated.count == 1 && estimated[0].path.count == 4)
    precondition(EstimatedPath.matches(points: recovered, plan: route).isEmpty)
    precondition(EstimatedPath.matches(points: gapPoints, plan: route + Array(route.reversed())).isEmpty)
    gapPoints[2].distanceFromPreviousMeters = 80
    precondition(EstimatedPath.matches(points: gapPoints, plan: route).isEmpty)
    precondition(RunRefinement.refine(gapPoints).adjustment == 0)
    precondition(RunRefinement.refine(replay(turn)).adjustment == 0)
    for corner in 1...23 {
        let shifted = (0...24).map { i in
            fix(i, Double(min(i, corner) * 3), Double(max(i - corner, 0) * 3))
        }
        let hairpin = (0...24).map { i in
            fix(i, Double((corner - abs(i - corner)) * 3))
        }
        for route in [shifted, hairpin] {
            let result = RunRefinement.refine(replay(route))
            precondition(result.adjustment == 0 && abs(distance(result.points) - 72) < 0.1)
        }
    }
    let spikeFixes = (0...8).map { i in fix(i, Double(i * 3), i == 4 ? 6 : 0) }
    let spikeTrack = replay(spikeFixes)
    let repaired = RunRefinement.refine(spikeTrack)
    precondition(distance(spikeTrack) > 30 && abs(distance(repaired.points) - 24) < 0.1)
    precondition(abs(distance(spikeTrack) + repaired.adjustment - distance(repaired.points)) < 0.001)
    precondition(repaired.points.map(\.latitude) == spikeTrack.map(\.latitude))
    var interrupted = spikeTrack
    interrupted[4].source = .resume
    precondition(RunRefinement.refine(interrupted).adjustment == 0)
    var uncertain = spikeTrack
    uncertain[4].speedAccuracy = 2
    precondition(RunRefinement.refine(uncertain).adjustment == 0)
    let biased = (0...80).map { i in fix(i, Double(i * 3), speed: 3.2) }
    let corrected = RunRefinement.refine(replay(biased))
    precondition(abs(distance(corrected.points) - 240) < 0.1)
    print("PASS: 46 corner and hairpin placements, straight-line speed bias")
    let bends = (0...200).map { i -> RoutePoint in
        let angle = Double(i) * 2 * Double.pi / 100
        return fix(i, cos(angle) * 50, sin(angle) * 50, accuracy: 9, speed: .pi)
    }
    let laps = distance(RunRefinement.refine(replay(bends)).points)
    precondition(abs(laps - 200 * Double.pi) < 3)
    print("PASS: ambiguous routes, step mismatch, breaks and two 50 m radius laps:", laps)
    var mixed: [RoutePoint] = []
    var truth = 0.0, lastSpeed = 2.8
    for i in 0...600 {
        let t = Double(i)
        let actual = 2.8 + 0.65 * sin(t / 18)
        if i > 0 { truth += (actual + lastSpeed) * 0.5 }
        lastSpeed = actual
        let obscured = (i / 60) % 2 == 1
        let amplitude = obscured ? 2.0 : 0.3
        let observed = actual + 0.22 * sin(1.7 * t) + 0.07 * cos(t / 3)
        var sample = fix(i, truth + 0.4 * sin(t), amplitude * cos(t * 1.8),
                         accuracy: obscured ? 13 : 4, speed: observed)
        sample.speedAccuracy = 0.4
        mixed.append(sample)
    }
    let changing = replay(mixed, switchMaps: true)
    let mixedResult = RunRefinement.refine(changing)
    precondition(abs(distance(mixedResult.points) - truth) < truth * 0.025)
    precondition(changing.recoveryNote() == nil)
    print("PASS: changing speed and GPS quality, reference / live / saved:", truth, distance(changing), distance(mixedResult.points))
}

try testTracking()

func testCheckpointSettings() throws {
    let epoch = Date(timeIntervalSinceReferenceDate: 700_000_000)
    var intervals = IntervalPlan()
    intervals.enabled = true
    intervals.effort = 95
    let snapshot = ActiveRunSnapshot(
        workoutID: UUID(), startedAt: epoch, elapsedSeconds: 700, distanceMeters: 1_800,
        points: [], targetDistance: 5000, intervalPlan: intervals
    )
    let snapshotData = try JSONEncoder().encode(snapshot)
    let restored = try JSONDecoder().decode(ActiveRunSnapshot.self, from: snapshotData)
    precondition(restored.targetDistance == 5000)
    precondition(restored.intervalPlan == intervals)
    var restoredProgress = IntervalPlan.Progress()
    let timeStage = restoredProgress.update(intervals, elapsed: 700, meters: 1800, points: [])
    precondition(timeStage.index == 5 && timeStage.remaining == 5 && !timeStage.byDistance)

    var oldFields = try JSONSerialization.jsonObject(with: snapshotData) as! [String: Any]
    oldFields.removeValue(forKey: "targetDistance")
    oldFields.removeValue(forKey: "intervalPlan")
    let oldData = try JSONSerialization.data(withJSONObject: oldFields)
    let legacy = try JSONDecoder().decode(ActiveRunSnapshot.self, from: oldData)
    precondition(legacy.targetDistance == nil && legacy.intervalPlan == nil)
    precondition(legacy.elapsedSeconds == 700 && legacy.distanceMeters == 1800)
    print("PASS: active checkpoint preserves target and intervals and reads legacy data")
}

try testCheckpointSettings()
do {
    let empty = [RoutePoint]()
    let valid = RunRecord(id: UUID(), startedAt: today, duration: 3600, distanceMeters: 8000, points: empty)
    let future = RunRecord(id: UUID(), startedAt: today.addingTimeInterval(60), duration: 3600, distanceMeters: 60000, points: empty)
    let expired = RunRecord(id: UUID(), startedAt: calendar.date(byAdding: .day, value: -29, to: today)!, duration: 3600, distanceMeters: 50000, points: empty)
    var input = CoachSettings()
    input.baseline = 3
    let history = CoachEngine(settings: input, runs: [future, valid, expired], calendar: calendar, referenceDate: today)
    precondition(history.baseline == 2 && history.longest == 8)
    let missing = CoachEngine(settings: input, runs: [future, expired], calendar: calendar, referenceDate: today)
    precondition(missing.baseline == 3 && missing.longest == 0)
    input.weekdays = [3, 5, 7]
    // Race on Monday, and on Tuesday (no selected training dates before race day).
    let weekStart = try TrainingPlanner(settings: input, baseline: 30, today: today, calendar: calendar).start
    input.raceDate = calendar.date(byAdding: .day, value: 28, to: weekStart)
    let monday = try TrainingPlanner(settings: input, baseline: 30, today: today, calendar: calendar).makePlan(strategy: nil)
    input.raceDate = calendar.date(byAdding: .day, value: 29, to: weekStart)
    let tuesday = try TrainingPlanner(settings: input, baseline: 30, today: today, calendar: calendar).makePlan(strategy: nil)
    precondition(monday.weeks == 4 && tuesday.weeks == 4)
    precondition(monday.workouts.map(\.kilometers) == tuesday.workouts.map(\.kilometers))
    print("PASS: coach history date bounds and taper with an empty partial week")
}

do {
    func example(_ day: Int, _ seconds: Double, reverse: Bool = false,
                 offset: Double = 0, source: SegmentSource? = nil) -> RunRecord {
        let start = today.addingTimeInterval(Double(day) * 86400)
        var points: [RoutePoint] = []
        for i in 0...100 {
            let position = Double(reverse ? 100 - i : i)
            let location = CLLocation(latitude: 50 + position * 0.00018, longitude: 10 + offset)
            var point = RoutePoint(location: location, elapsedSeconds: seconds * Double(i) / 100,
                                   distanceFromPreviousMeters: i == 0 ? 0 : 20)
            if i == 45 { point.source = source }
            points.append(point)
        }
        return RunRecord(id: UUID(), startedAt: start, duration: seconds, distanceMeters: 2000, points: points)
    }
    let current = example(0, 600)
    let old = example(-1, 630, offset: 0.00005)
    let past = [example(-2, 680), old, example(-1, 500, reverse: true), example(-1, 640, offset: 0.01),
                example(-1, 650, source: .steps), current, example(1, 480)]
    let memory = RunMemory.analyze(current, history: past)!
    precondition(memory.matches == 3 && memory.sections.count == 4)
    precondition(memory.sections[1].priorCount == 2 && abs((memory.sections[1].usual ?? 0) - 163.75) < 0.001)
    precondition(abs((memory.sections[1].gain ?? 0) - 13.75) < 0.001 && memory.sections[1].seconds == 150)
    precondition(memory.theoreticalSeconds == 600)
    precondition(RunMemory.analyze(current, history: [current, example(1, 420)]) == nil)
    precondition(RunMemory.analyze(current, history: [example(-1, 590, reverse: true)]) == nil)
    precondition(RunMemory.analyze(current, history: [example(-1, 590, offset: 0.0004)]) == nil)
    let paused = example(0, 600, source: .resume)
    let pauseMemory = RunMemory.analyze(paused, history: [old, old, example(-2, 650, source: .resume)])!
    precondition(pauseMemory.matches == 2 && pauseMemory.theoreticalSeconds == nil)
    precondition(!pauseMemory.sections[1].recurringWeakGPS && pauseMemory.sections[1].seconds == nil)
    let weakRun = example(0, 600, source: .steps)
    let weakMemory = RunMemory.analyze(weakRun, history: [old, example(-3, 680, source: .straight)])!
    precondition(weakMemory.sections[1].recurringWeakGPS && weakMemory.sections[1].weakCount == 2)
    precondition(weakMemory.sections.filter { $0.seconds != nil }.count == 3)
    precondition(weakMemory.theoreticalSeconds == nil)
    precondition(weakRun.measuredSplits.map(\.kilometer) == [2])
    // Different sample counts on the same road must still compare the same places.
    var sparsePoints = [RoutePoint]()
    for i in stride(from: 0, through: 100, by: 2) {
        var point = old.points[i]
        point.distanceFromPreviousMeters = i == 0 ? 0 : 40
        sparsePoints.append(point)
    }
    let sparse = RunRecord(id: UUID(), startedAt: old.startedAt, duration: 630,
                           distanceMeters: 2000, points: sparsePoints)
    precondition(RunMemory.analyze(current, history: [sparse])?.matches == 1)
    // A faster opening and slower finish should combine with a different previous effort.
    var unevenPoints = old.points
    for i in unevenPoints.indices {
        unevenPoints[i].elapsedSeconds = i <= 50 ? Double(i) * 5 : 250 + Double(i - 50) * 8
    }
    let uneven = RunRecord(id: UUID(), startedAt: old.startedAt, duration: 650,
                           distanceMeters: 2000, points: unevenPoints)
    let mixed = RunMemory.analyze(current, history: [uneven])!
    precondition(mixed.sections.first?.gain == -25 && mixed.sections.last?.gain == 50)
    precondition(mixed.theoreticalSeconds == 550)
    let slowerFinish = RunMemory.analyze(uneven, history: [example(-2, 650)])!
    precondition(slowerFinish.sections[2].change == -75)
    precondition(weakMemory.sections[2].change == nil)
    var crossing = current.points
    crossing[50].source = .straight
    crossing[50].distanceFromPreviousMeters = 30
    crossing[51].distanceFromPreviousMeters = 10
    let across = RunRecord(id: UUID(), startedAt: today, duration: 600, distanceMeters: 2000, points: crossing)
    precondition(across.measuredSplits.isEmpty)
    let acrossMemory = RunMemory.analyze(across, history: [old])!
    precondition(acrossMemory.sections.map { $0.seconds != nil } == [true, false, false, true])
    print("PASS: route memory, direction, median, GPS recurrence, pauses and theoretical time")
    let analysis = RunAnalysis(current)
    precondition(analysis.continuous && analysis.splits.count == 2 && analysis.pace == 300)
    precondition(RunAnalysis(example(0, 600, source: .steps)).splits.count == 1)
    precondition(RunAnalysis(example(0, 600, source: .resume)).splits.count == 1)
    precondition(!analysis.facts.contains(current.id.uuidString))
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(secondsFromGMT: 0)!
    let windows = ProgressPeriod.periods([current, example(0, 720), example(-29, 660),
        example(-30, 600), example(-59, 600), example(-60, 800), example(1, 900)], now: today, calendar: utc)
    precondition(windows[0].count == 3 && windows[0].days.count == 2 && windows[0].meters == 6000)
    precondition(windows[1].count == 2 && windows[1].seconds == 1200)
    let story = RunStory(run: current, history: past)
    precondition(RunStory(run: current, history: [old]).record != nil)
    precondition(story.record == nil)
    precondition(story.repeats == 2 && story.paceGain == 15)
    precondition(story.routeGain == 30 && story.previousBest == 630)
    precondition(story.paceRange == (300...300) && story.splitCount == 2)
    precondition(story.recoveredPercent == 0)
    precondition(RunStory(run: current, history: []).routeGain == nil)
    precondition(RunStory(run: current, history: [old, example(-2, 580)]).routeGain == nil)
    precondition(RunStory(run: current, history: [example(-2, 660, reverse: true)]).routeGain == nil)
    precondition(RunStory(run: current, history: [example(-1, 650, offset: 0.0003)]).routeGain == nil)
    precondition(story.gps == 2000 && story.complete && story.moments.count == 1)
    for source in [SegmentSource.steps, .straight, .missing, .resume] {
        let broken = example(0, 600, source: source)
        let result = RunStory(run: broken, history: past)
        precondition(result.hasBreak && result.comparison == nil && result.moments.isEmpty)
        precondition(result.routeGain == nil && result.paceRange == nil)
        if source == .steps || source == .straight { precondition(result.recoveredPercent == 1) }
        precondition(broken.points.recordedLines.count == 2)
        if source == .steps { precondition(result.steps == 20 && result.gps == 1980) }
        if source == .straight { precondition(result.straight == 20) }
        if source == .missing { precondition(result.gaps == 1) }
    }
    let edge = RunRecord(id: UUID(), startedAt: today, duration: 620, distanceMeters: 2030,
                         points: current.points, trailingGapMeters: 30)
    let result = RunStory(run: edge, history: past)
    precondition(result.complete && result.steps == 30 && result.gps == 2000 && result.repeats == 0)
    precondition(RunAward.first(1000, in: [current, old])?.id == old.id)
    precondition(RunAward.first(5000, in: past) == nil)
    print("PASS: RunStory route direction, comparisons, GPS gaps and distance awards")
}


do {
    let a = RunningShoe(id: UUID(), name: "Пара 1", initialKm: 12.5)
    let b = RunningShoe(id: UUID(), name: "Пара 2", initialKm: 0)
    var run = RunRecord(id: UUID(), startedAt: today, duration: 600, distanceMeters: 2250, points: [])
    let legacy = try JSONEncoder().encode(run)
    let old = try JSONDecoder().decode(RunRecord.self, from: legacy)
    precondition(old.shoe == nil && old.isValidForImport)
    run.shoe = a
    let restored = try JSONDecoder().decode(RunRecord.self, from: JSONEncoder().encode(run))
    precondition(restored.shoe == a && restored.isValidForImport)
    precondition(RunningShoe.collection([b, a], runs: [restored]) == [b, a])
    precondition(RunningShoe.collection([], runs: [restored]) == [a])
    precondition(a.mileage(in: [restored]) == 14.75)
    run.shoe = b
    precondition(a.mileage(in: [run]) == 12.5 && b.mileage(in: [run]) == 2.25)
    precondition(b.mileage(in: []) == 0)
    run.shoe = RunningShoe(id: UUID(), name: " ", initialKm: -1)
    precondition(!run.isValidForImport)
    print("PASS: shoes, legacy history, backup, reassignment and deletion")
}

do {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(secondsFromGMT: 0)!
    cal.firstWeekday = 2
    let monday = cal.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 9))!
    let run = RunRecord(id: UUID(), startedAt: monday, duration: 1800, distanceMeters: 5000, points: [])
    func notices(_ runs: [RunRecord], hours: Int = 1, goal: Double = 9, miles: Bool = false) -> [RunNotice] {
        RunNotice.plan(runs: runs, now: monday.addingTimeInterval(Double(hours) * 3600),
                       calendar: cal, goalKM: goal, miles: miles)
    }
    precondition(notices([]).isEmpty && notices([run], hours: -1).isEmpty)
    let all = notices([run])
    precondition(all.count == 3)
    precondition(all.first { $0.kind == .summary }?.date == monday.addingTimeInterval(155 * 3600))
    precondition(all.first { $0.kind == .goal }?.body.contains("4 км") == true)
    precondition(all.first { $0.kind == .inactivity }?.date == monday.addingTimeInterval(122 * 3600))
    precondition(notices([run], goal: 5).count == 2)
    precondition(notices([run], miles: true).first { $0.kind == .summary }?.body.contains(" ми") == true)
    precondition(notices([run], hours: 105).count == 2)
    precondition(notices([run], hours: 123).count == 1)
    precondition(notices([run], hours: 156).isEmpty)
    precondition(notices([run], hours: 168).isEmpty)
    print("PASS: local reminders, weekly totals, deadlines and completed goals")
}

do {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("runs.json")
    let run = RunRecord(id: UUID(), startedAt: today, duration: 60, distanceMeters: 200, points: [
        RoutePoint(location: CLLocation(latitude: 50, longitude: 10), elapsedSeconds: 0, distanceFromPreviousMeters: 0),
        RoutePoint(location: CLLocation(latitude: 50.0018, longitude: 10), elapsedSeconds: 60, distanceFromPreviousMeters: 200)
    ])
    func apply(_ change: RunDatabase.Change, _ snapshot: [RunRecord]? = nil) throws -> [RunRecord] {
        try RunDatabase(legacy: file).apply(change, snapshot: snapshot)
    }
    try Data("broken".utf8).write(to: file)
    do {
        _ = try apply(.load)
        preconditionFailure("Damaged JSON was accepted")
    } catch { }
    let original = try JSONEncoder().encode([run])
    try original.write(to: file)
    let saved = try apply(.load)
    precondition(saved.count == 1 && saved.first?.points.last?.latitude == 50.0018)
    let shoe = RunningShoe(id: UUID(), name: "Test", initialKm: 15)
    let edited = try apply(.shoe(run.id, shoe), saved)
    let duplicate = try apply(.insert([run]), edited)
    precondition(duplicate.count == 1 && duplicate.first?.shoe == shoe)
    let valid = RunRecord(id: UUID(), startedAt: today, duration: 25, distanceMeters: 90, points: [])
    let broken = RunRecord(id: UUID(), startedAt: today, duration: -1, distanceMeters: 0, points: [])
    do {
        _ = try apply(.insert([valid, broken]), duplicate)
        preconditionFailure("Partial import was accepted")
    } catch { }
    let restored = try apply(.load)
    precondition(restored.count == 1 && restored.first?.shoe == shoe)
    _ = try apply(.remove([run.id]), restored)
    let empty = try apply(.load)
    let untouched = try Data(contentsOf: file)
    precondition(empty.isEmpty && untouched == original)
    print("PASS: SQLite migration, retry, rollback, shoes, duplicate import and deletion")
}

do {
    let bank = try Data(contentsOf: URL(fileURLWithPath: "Sources/Eugene.bin"))
    let end = 4 + bank.prefix(4).reversed().reduce(0) { $0 * 256 + Int($1) }
    let index = try JSONDecoder().decode([String: [Int]].self, from: bank.subdata(in: 4..<end))
    let keys = Set(index.keys)
    for phrase in ["Тренировка началась.", "Тренировка приостановлена.", "Продолжаем тренировку.",
                   "Тренировка завершена. Общее время — 1 час 21 минута 2 секунды. Дистанция — 5 километров 123 метра.",
                   "Средний темп: 4 минуты 54 секунды на километр.", "Дистанция: 2 мили.",
                   "Через десять секунд — быстрый отрезок 3", "Восстановление 3. 30 секунд",
                   "Темп медленнее заданного на 25 секунд на километр"] {
        guard let words = RunVoiceBank.words(phrase, keys: keys), !words.isEmpty, words.allSatisfy({ keys.contains($0) })
        else { fatalError("Missing embedded voice clip for \(phrase)") }
    }
    print("PASS: offline speech routing and Russian number forms")
}

do {
    let old = Data(#"{"enabled":true,"warmup":300,"effort":60,"recovery":30,"repetitions":2,"cooldown":180}"#.utf8)
    var plan = try JSONDecoder().decode(IntervalPlan.self, from: old)
    precondition(plan.warmupMeters == nil && plan.cooldownMeters == nil)
    precondition(IntervalPlan.parseKilometers("1,5") == 1500 && IntervalPlan.parseKilometers("0.075") == 75)
    for bad in ["-1", "1.0001", "100.1", "1,2.3", ""] { precondition(IntervalPlan.parseKilometers(bad) == nil) }
    var progress = IntervalPlan.Progress()
    let normal = progress.update(plan, elapsed: 480, meters: 2200, points: [])
    precondition(normal.title == "Заминка" && normal.remaining == 180)
    plan.warmupMeters = 1000
    plan.cooldownMeters = 500
    let decoded = try JSONDecoder().decode(IntervalPlan.self, from: JSONEncoder().encode(plan))
    precondition(plan == decoded)
    func fix(_ t: Double, _ delta: Double) -> RoutePoint {
        RoutePoint(location: CLLocation(latitude: 50, longitude: 10), elapsedSeconds: t, distanceFromPreviousMeters: delta)
    }
    var track = [fix(0, 0), fix(290, 970)]
    progress = IntervalPlan.Progress()
    let waiting = progress.update(plan, elapsed: 297, meters: 970, points: track)
    precondition(waiting.byDistance && waiting.remaining == 30 && waiting.index == 0)
    track.append(fix(310, 60))
    let work = progress.update(plan, elapsed: 315, meters: 1030, points: track)
    precondition(work.index == 1 && work.remaining == 45 && progress.warmupEnd == 300)
    let checkpoint = ActiveRunSnapshot(workoutID: UUID(), startedAt: today, elapsedSeconds: 315, distanceMeters: 1030,
                                       points: track, intervalPlan: plan, intervalProgress: progress)
    let restored = try JSONDecoder().decode(ActiveRunSnapshot.self, from: JSONEncoder().encode(checkpoint))
    precondition(restored.isRestorable)
    progress = restored.intervalProgress!
    let delayed = progress.update(plan, elapsed: 360, meters: 990, points: track)
    precondition(delayed.index == 2 && delayed.remaining == 30)
    track += [fix(470, 450), fix(490, 60)]
    let cooling = progress.update(plan, elapsed: 490, meters: 1540, points: track)
    precondition(cooling.byDistance && cooling.remaining == 470 && cooling.title == "Заминка")
    track[1].distanceFromPreviousMeters = 980
    progress.invalidateDistance()
    precondition(progress.update(plan, elapsed: 500, meters: 1550, points: track).remaining == 470)
    precondition(progress.update(plan, elapsed: 640, meters: 2020, points: track).target == 0)
    precondition(progress.update(plan, elapsed: 641, meters: 2010, points: track).target == 0)
    plan.cooldownMeters = nil
    progress = IntervalPlan.Progress()
    let timed = progress.update(plan, elapsed: 500, meters: 1550, points: track)
    precondition(!timed.byDistance && timed.title == "Заминка")
    plan.warmupMeters = nil
    plan.cooldownMeters = 500
    progress = IntervalPlan.Progress()
    let mixed = progress.update(plan, elapsed: 490, meters: 1550, points: track)
    precondition(mixed.byDistance && mixed.remaining == 470)
    plan.warmupMeters = 0
    plan.cooldownMeters = 0
    progress = IntervalPlan.Progress()
    precondition(progress.update(plan, elapsed: 0, meters: 0, points: []).index == 1)
    precondition(progress.update(plan, elapsed: 180, meters: 900, points: []).target == 0)
    print("PASS: mixed time/distance intervals, interpolation, checkpoint, correction and skipped stages")
}
