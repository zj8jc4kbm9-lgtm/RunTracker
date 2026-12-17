import SwiftUI
import MapKit
import CoreLocation
import UIKit
import QuartzCore

// Prepare the route once: playback frames use a binary search rather than
// repeatedly walking the complete GPS history.
private struct FlyoverTrack {
    let coordinates: [CLLocationCoordinate2D]
    let times: [Double]
    let distances: [Double]
    let lineTimes: [Double]
    let breaks: Set<Int>
    let lineBreaks: Set<Int>
    let totalTime: Double
    let totalDistance: Double
    let bounds: MKMapRect

    init(run: RunRecord) {
        let points = run.points.filter {
            CLLocationCoordinate2DIsValid($0.coordinate) &&
            $0.latitude.isFinite && $0.longitude.isFinite
        }
        let coords = points.map(\.coordinate)
        let first = points.first?.elapsedSeconds ?? 0
        var t: [Double] = []
        var d: [Double] = []
        var previousTime = 0.0
        var distance = max(0, points.first?.distanceFromPreviousMeters ?? 0)
        for (index, point) in points.enumerated() {
            let raw = (point.elapsedSeconds ?? first) - first
            previousTime = max(previousTime, raw.isFinite ? raw : previousTime)
            if index > 0 {
                let segment = point.distanceFromPreviousMeters ?? 0
                distance += segment.isFinite ? max(0, segment) : 0
            }
            t.append(previousTime)
            d.append(distance)
        }
        let duration = max(0.1, t.last ?? 0)
        if duration <= 0.1 && coords.count > 1 {
            t = coords.indices.map { Double($0) / Double(coords.count - 1) }
        }
        totalTime = max(0.1, t.last ?? 0)
        times = t
        totalDistance = max(0, run.distanceMeters)
        let factor = distance > 0 ? max(0, totalDistance - (run.trailingGapMeters ?? 0)) / distance : 0
        distances = d.map { $0 * factor }
        // Keep all significant corners while bounding the work done per redraw.
        let strideSize = max(1, Int(ceil(Double(coords.count) / 2400.0)))
        var indices = Array(stride(from: 0, to: coords.count, by: strideSize))
        if let last = coords.indices.last, indices.last != last { indices.append(last) }
        let boundaries = Set(points.indices.filter { $0 > 0 && points[$0].source != nil })
        breaks = boundaries
        indices = Set(indices).union(boundaries).union(boundaries.map { $0 - 1 }).sorted()
        // Round corners only in the presentation track. Never blend across a
        // recording gap or move either endpoint of a continuous section.
        var path: [CLLocationCoordinate2D] = []
        var stamps: [Double] = []
        var gaps = Set<Int>()
        for (offset, i) in indices.enumerated() {
            if boundaries.contains(i) { gaps.insert(path.count) }
            guard offset > 0, offset + 1 < indices.count,
                  !boundaries.contains(i), !boundaries.contains(indices[offset + 1]) else {
                path.append(coords[i])
                stamps.append(t[i])
                continue
            }
            let left = indices[offset - 1]
            let right = indices[offset + 1]
            let center = MKMapPoint(coords[i])
            let length = max(center.distance(to: MKMapPoint(coords[left])),
                             center.distance(to: MKMapPoint(coords[right])))
            // Limit the cut to four metres even for sparse GPS samples.
            let cut = min(0.45, 4 / max(1, length))
            let entry = Self.mix(coords[i], coords[left], cut)
            let exit = Self.mix(coords[i], coords[right], cut)
            let midpoint = Self.mix(coords[i], Self.mix(entry, exit, 0.5), 0.5)
            path.append(contentsOf: [entry, midpoint, exit])
            stamps.append(contentsOf: [t[i] + (t[left] - t[i]) * cut, t[i],
                                       t[i] + (t[right] - t[i]) * cut])
        }
        coordinates = path
        lineTimes = stamps
        lineBreaks = gaps
        bounds = coords.count > 1
            ? MKPolyline(coordinates: coords, count: coords.count).boundingMapRect
            : .null
    }

    struct Frame {
        let coordinate: CLLocationCoordinate2D
        let distance: Double
        let pace: Double?
    }

    private func upperIndex(_ time: Double, in values: [Double]) -> Int {
        var lo = 0
        var hi = values.count
        while lo < hi {
            let mid = lo + (hi - lo) / 2
            if values[mid] <= time { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    private static func mix(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D,
                            _ u: Double) -> CLLocationCoordinate2D {
        let lonDelta = ((b.longitude - a.longitude + 540).truncatingRemainder(dividingBy: 360)) - 180
        let lon = (a.longitude + lonDelta * u + 540).truncatingRemainder(dividingBy: 360) - 180
        return CLLocationCoordinate2D(latitude: a.latitude + (b.latitude - a.latitude) * u, longitude: lon)
    }

    private func distance(at time: Double) -> Double {
        if time <= 0 { return distances.first ?? 0 }
        let hi = upperIndex(time, in: times)
        if hi >= times.count { return totalDistance }
        let lo = max(0, hi - 1)
        if breaks.contains(hi) { return distances[lo] }
        let span = times[hi] - times[lo]
        let u = span > 0 ? (time - times[lo]) / span : 1
        return distances[lo] + (distances[hi] - distances[lo]) * u
    }

    func frame(at time: Double) -> Frame? {
        guard let first = coordinates.first else { return nil }
        let hi = upperIndex(time, in: lineTimes)
        let lo = max(0, hi - 1)
        var coordinate = time <= 0 ? first : coordinates[lo]
        if time > 0, hi < coordinates.count, !lineBreaks.contains(hi), lineTimes[hi] > lineTimes[lo] {
            let u = (time - lineTimes[lo]) / (lineTimes[hi] - lineTimes[lo])
            coordinate = Self.mix(coordinates[lo], coordinates[hi], u)
        }
        let distance = self.distance(at: time)
        let start = max(0, time - 30)
        let prior = self.distance(at: start)
        let delta = max(0, distance - prior)
        let continuous = !breaks.contains { times[$0] > start && times[$0 - 1] < time }
        let pace = continuous && delta >= 10 && time > start ? (time - start) / (delta / 1000) : nil
        return Frame(coordinate: coordinate, distance: distance, pace: pace)
    }

    func line(at time: Double, position: CLLocationCoordinate2D? = nil) -> MKMultiPolyline? {
        let count = upperIndex(time, in: lineTimes)
        var lines: [MKPolyline] = []
        var part: [CLLocationCoordinate2D] = []
        for i in 0..<count {
            if lineBreaks.contains(i) {
                if part.count > 1 { lines.append(MKPolyline(coordinates: part, count: part.count)) }
                part.removeAll(keepingCapacity: true)
            }
            part.append(coordinates[i])
        }
        if let position { part.append(position) }
        if part.count > 1 { lines.append(MKPolyline(coordinates: part, count: part.count)) }
        return lines.isEmpty ? nil : MKMultiPolyline(lines)
    }
}

struct RunPlaybackView: View {
    let run: RunRecord
    let story: RunStory?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var network = NetworkMonitor()
    @State private var track: FlyoverTrack?
    @State private var generation = UUID()
    @State private var phase: FlyoverPhase = .loading
    @State private var progress = 0.0
    @State private var distance = 0.0
    @State private var elapsed = 0.0
    @State private var pace: Double?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black
                if network.isConnected, let track, track.coordinates.count > 1 {
                    FlyoverMap(track: track, generation: generation,
                               reduceMotion: reduceMotion, onPhase: { phase = $0 },
                               onFrame: { p, d, t, speed in
                        progress = p
                        distance = d
                        elapsed = t
                        pace = speed
                    })
                    .id(generation)
                    .padding(.bottom, 92)
                }

                VStack(spacing: 0) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("RUNTRACKER").font(.caption.bold()).tracking(3).foregroundStyle(Color.runAccent)
                            Text("Маршрут в 3D").font(.title2.bold())
                            Text(run.startedAt.formatted(date: .abbreviated, time: .omitted))
                                .font(.caption).foregroundStyle(.white.opacity(0.75))
                        }
                        Spacer()
                        Button { dismiss() } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 16, weight: .semibold))
                                .frame(width: 44, height: 44)
                                .background(.black.opacity(0.65), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Закрыть")
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                    .padding(.bottom, 28)
                    .background {
                        LinearGradient(colors: [.black.opacity(0.8), .clear], startPoint: .top, endPoint: .bottom)
                    }
                    Spacer()
                    if network.isConnected, track != nil, phase != .failed {
                        if phase == .finished, let record = story?.record {
                            Text(record).font(.headline).multilineTextAlignment(.center)
                                .padding(12).background(.black.opacity(0.78), in: Capsule())
                                .padding(.horizontal).padding(.bottom, 8)
                        } else if let moment = story?.moments.last(where: { distance >= $0.meters }),
                           distance - moment.meters < max(200, run.distanceMeters * 0.16) {
                            Text(moment.text).font(.headline).multilineTextAlignment(.center)
                                .padding(12).background(.black.opacity(0.78), in: Capsule())
                                .padding(.horizontal).padding(.bottom, 8)
                        }
                        resultsPanel
                    }
                }
                if !network.isConnected || phase == .failed {
                    unavailablePanel
                } else if phase == .loading {
                    VStack(spacing: 12) {
                        ProgressView().tint(Color.runAccent)
                        Text("Загружаем спутниковую карту").font(.subheadline.weight(.medium))
                    }
                    .padding(22)
                    .background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 22))
                }
            }
        }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .task {
            if track == nil { track = FlyoverTrack(run: run) }
            if (track?.coordinates.count ?? 0) < 2 { phase = .failed }
        }
        .onChange(of: network.isConnected) { _, connected in
            if connected { restart() }
        }
    }

    private var resultsPanel: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text(phase == .finished ? "ТРЕНИРОВКА ЗАВЕРШЕНА" : "ВОСПРОИЗВЕДЕНИЕ")
                    .font(.caption2.weight(.bold)).tracking(1.7)
                    .foregroundStyle(Color.runAccent)
                Spacer()
                if phase == .finished {
                    Button(action: restart) {
                        Label("Повторить", systemImage: "arrow.counterclockwise")
                            .font(.caption.weight(.semibold))
                    }.buttonStyle(.plain)
                }
            }
            HStack(spacing: 14) {
                metric("Дистанция", String(format: "%.2f", (phase == .finished ? run.distanceMeters : distance) / RunUnits.current.meters), unit: RunUnits.current.label)
                metric("Время", ContentView.timeString(phase == .finished ? run.duration : elapsed), unit: nil)
                metric(phase == .finished ? "Средний темп" : "Темп", ContentView.paceString(RunUnits.current.pace(phase == .finished ? run.averagePaceSecondsPerKilometer : pace)), unit: "мин/" + RunUnits.current.label)
            }
            GeometryReader { bar in
                Capsule().fill(.white.opacity(0.16))
                    .overlay(alignment: .leading) {
                        Capsule().fill(Color.runAccent).frame(width: bar.size.width * min(1, max(0, progress)))
                    }
            }.frame(height: 3)
        }
        .padding(18)
        .background(.black.opacity(0.89), in: RoundedRectangle(cornerRadius: 25))
        .overlay { RoundedRectangle(cornerRadius: 25).strokeBorder(.white.opacity(0.10)) }
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
    }

    private func metric(_ name: String, _ value: String, unit: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.caption2).foregroundStyle(.white.opacity(0.62)).lineLimit(1)
            Text(value).font(.system(size: 25, weight: .bold, design: .rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.55)
                .contentTransition(.identity)
            if let unit { Text(unit).font(.caption2).foregroundStyle(.white.opacity(0.62)) }
            else { Text(" ").font(.caption2).accessibilityHidden(true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var unavailablePanel: some View {
        VStack(spacing: 14) {
            Image(systemName: "wifi.slash").font(.system(size: 36)).foregroundStyle(Color.runAccent)
            Text("3D-просмотр недоступен").font(.title2.bold())
            Text("Для спутниковой анимации нужен интернет и доступная карта Apple. Сама пробежка остаётся сохранённой.")
                .font(.subheadline).multilineTextAlignment(.center).foregroundStyle(.secondary)
            if network.isConnected {
                Button("Попробовать снова", action: restart)
                    .buttonStyle(.borderedProminent).tint(Color.runAccent).foregroundStyle(.black)
            }
        }
        .padding(26)
        .background(.black, in: RoundedRectangle(cornerRadius: 24))
        .padding(20)
    }

    private func restart() {
        phase = .loading
        progress = 0
        distance = 0
        elapsed = 0
        pace = nil
        generation = UUID()
    }
}

private enum FlyoverPhase: Equatable { case loading, flying, finished, failed }

// Keep one native map alive throughout the flight. Its camera is driven by
// display-link time; route geometry and metrics update at a lower frequency.
private struct FlyoverMap: UIViewRepresentable {
    let track: FlyoverTrack
    let generation: UUID
    let reduceMotion: Bool
    let onPhase: (FlyoverPhase) -> Void
    let onFrame: (Double, Double, Double, Double?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView(frame: .zero)
        map.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
        map.isPitchEnabled = true
        map.isRotateEnabled = false
        map.isScrollEnabled = false
        map.isZoomEnabled = false
        map.showsCompass = false
        map.showsScale = false
        map.pointOfInterestFilter = .excludingAll
        map.delegate = context.coordinator
        context.coordinator.prepare(map)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        context.coordinator.parent = self
    }

    static func dismantleUIView(_ map: MKMapView, coordinator: Coordinator) {
        coordinator.stop()
        map.delegate = nil
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: FlyoverMap
        private weak var map: MKMapView?
        private var displayLink: CADisplayLink?
        private var loadingTimeout: Timer?
        private var startTime: CFTimeInterval?
        private var lastLineTime = -1.0
        private var lastMetricsTime = -1.0
        private var activeLine: MKMultiPolyline?
        private var previewLine: MKMultiPolyline?
        private let marker = MKPointAnnotation()
        private var phase: FlyoverPhase = .loading
        private var cameraCenter: CLLocationCoordinate2D?
        private var overviewDistance = 2500.0
        private var overviewCenter: CLLocationCoordinate2D?
        private var flightDistance = 1200.0
        private let duration = 20.0

        init(_ parent: FlyoverMap) { self.parent = parent }

        func prepare(_ map: MKMapView) {
            self.map = map
            let track = parent.track
            guard let first = track.coordinates.first, !track.bounds.isNull else {
                changePhase(.failed)
                return
            }
            let mid = MKMapPoint(x: track.bounds.midX, y: track.bounds.midY).coordinate
            overviewCenter = mid
            let scale = MKMetersPerMapPointAtLatitude(mid.latitude)
            let extent = max(track.bounds.width, track.bounds.height) * scale
            overviewDistance = max(650, extent * 2.5)
            flightDistance = min(6500, max(650, track.totalDistance / 7))
            marker.coordinate = first
            map.addAnnotation(marker)
            if let line = track.line(at: track.totalTime) {
                previewLine = line
                map.addOverlay(line, level: .aboveRoads)
            }
            cameraCenter = mid
            map.setCamera(MKMapCamera(lookingAtCenter: mid, fromDistance: overviewDistance, pitch: parent.reduceMotion ? 0 : 35, heading: 0), animated: false)
            loadingTimeout = Timer.scheduledTimer(withTimeInterval: 16, repeats: false) { [weak self] _ in
                guard let self, self.phase == .loading else { return }
                self.changePhase(.failed)
            }
        }

        func mapViewDidFinishRenderingMap(_ mapView: MKMapView, fullyRendered: Bool) {
            guard phase == .loading, fullyRendered, mapView.bounds.width > 0 else { return }
            loadingTimeout?.invalidate()
            loadingTimeout = nil
            begin()
        }

        func mapViewDidFailLoadingMap(_ mapView: MKMapView, withError error: Error) {
            // Initial tile errors can recover; the bounded loading timeout handles persistent failures.
            if phase == .flying {
                stop()
                changePhase(.failed)
            }
        }

        private func begin() {
            guard phase == .loading else { return }
            changePhase(.flying)
            let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 60, preferred: 30)
            displayLink = link
            link.add(to: .main, forMode: .common)
        }

        private func changePhase(_ next: FlyoverPhase) {
            phase = next
            DispatchQueue.main.async { [weak self] in self?.parent.onPhase(next) }
        }

        private func ease(_ x: Double) -> Double {
            let t = min(1, max(0, x))
            return t * t * (3 - 2 * t)
        }

        @objc private func tick(_ link: CADisplayLink) {
            guard let map, let overviewCenter, phase == .flying else { stop(); return }
            if startTime == nil { startTime = link.timestamp }
            let wall = min(duration, max(0, link.timestamp - (startTime ?? link.timestamp)))
            // Two-second establishing shot, fifteen-second route reveal, three-second final overview.
            let p = min(1, max(0, (wall - 2) / 15))
            let routeTime = p * parent.track.totalTime
            guard let frame = parent.track.frame(at: routeTime) else { return }
            let zoomIn = ease(wall / 2)
            let zoomOut = ease((wall - 17) / 3)
            let blend = zoomIn * (1 - zoomOut)
            if parent.reduceMotion {
                map.setCamera(MKMapCamera(lookingAtCenter: overviewCenter, fromDistance: overviewDistance, pitch: 0, heading: 0), animated: false)
            } else {
                let target = RouteGeometry.interpolate(overviewCenter, frame.coordinate, fraction: blend)
                let old = cameraCenter ?? target
                let alpha = wall >= duration ? 1 : min(1, max(0.04, link.duration * 6))
                let center = RouteGeometry.interpolate(old, target, fraction: alpha)
                cameraCenter = center
                let distance = overviewDistance + (flightDistance - overviewDistance) * blend
                let pitch = 35 + 22 * blend
                let heading = 12 * sin(p * .pi)
                map.setCamera(MKMapCamera(lookingAtCenter: center, fromDistance: distance, pitch: CGFloat(pitch), heading: heading), animated: false)
            }
            marker.coordinate = frame.coordinate
            if (wall > 2 && wall < 17 && wall - lastLineTime >= 0.05) ||
                (wall >= 17 && lastLineTime < 17) {
                lastLineTime = wall
                if let replacement = parent.track.line(at: routeTime, position: frame.coordinate) {
                    if let activeLine { map.removeOverlay(activeLine) }
                    activeLine = replacement
                    map.addOverlay(replacement, level: .aboveRoads)
                }
            }
            if wall - lastMetricsTime >= 0.10 || wall >= duration {
                lastMetricsTime = wall
                parent.onFrame(wall / duration, frame.distance, routeTime, frame.pace)
            }
            if wall >= duration {
                map.removeAnnotation(marker)
                // A fitted overhead final shot keeps the whole route inside the visible map.
                let bounds = parent.track.bounds
                if !bounds.isNull && bounds.width > 0 && bounds.height > 0 {
                    map.setVisibleMapRect(bounds, edgePadding: UIEdgeInsets(top: 125, left: 36, bottom: 60, right: 36), animated: false)
                }
                stop()
                changePhase(.finished)
            }
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let line = overlay as? MKMultiPolyline else { return MKOverlayRenderer(overlay: overlay) }
            let renderer = MKMultiPolylineRenderer(multiPolyline: line)
            if line === activeLine {
                renderer.strokeColor = UIColor(red: 0.77, green: 0.97, blue: 0.23, alpha: 1)
                renderer.lineWidth = 5
            } else {
                renderer.strokeColor = UIColor.white.withAlphaComponent(0.36)
                renderer.lineWidth = 3
            }
            renderer.lineCap = .round
            renderer.lineJoin = .round
            return renderer
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard annotation === marker else { return nil }
            let view = MKAnnotationView(annotation: annotation, reuseIdentifier: "FlyoverRunner")
            view.frame = CGRect(x: 0, y: 0, width: 22, height: 22)
            view.backgroundColor = UIColor(red: 0.77, green: 0.97, blue: 0.23, alpha: 1)
            view.layer.cornerRadius = 11
            view.layer.borderColor = UIColor.white.cgColor
            view.layer.borderWidth = 3
            view.layer.shadowColor = UIColor.black.cgColor
            view.layer.shadowOpacity = 0.7
            view.layer.shadowRadius = 5
            view.layer.shadowOffset = .zero
            return view
        }

        func stop() {
            displayLink?.invalidate()
            displayLink = nil
            loadingTimeout?.invalidate()
            loadingTimeout = nil
        }
    }
}
