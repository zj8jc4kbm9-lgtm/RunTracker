import SwiftUI
import MapKit
import CoreLocation
import Combine

struct RunPlaybackView: View {
    let run: RunRecord
    @ObservedObject var locationService: SharedLocationService

    @AppStorage("runTrackerSatelliteMap") private var satelliteMapEnabled = false
    @State private var cameraPosition = MapCameraPosition.automatic
    @State private var playbackElapsed = 0.0
    @State private var isPlaying = false
    @State private var playbackSpeed = 1.0

    private let timer = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    private var playbackDuration: Double {
        max(0.1, max(run.duration, run.points.last?.elapsedSeconds ?? 0))
    }

    private var sample: RunPlaybackSample? {
        run.sample(at: playbackElapsed)
    }

    private var visibleRoute: [CLLocationCoordinate2D] {
        guard let sample else { return [] }
        var coordinates = run.points
            .prefix(max(1, sample.pointIndex))
            .map(\.coordinate)
        if let last = coordinates.last {
            let distance = CLLocation(latitude: last.latitude, longitude: last.longitude)
                .distance(from: CLLocation(
                    latitude: sample.coordinate.latitude,
                    longitude: sample.coordinate.longitude
                ))
            if distance > 0.5 {
                coordinates.append(sample.coordinate)
            }
        } else {
            coordinates = [sample.coordinate]
        }
        return coordinates
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Map(position: $cameraPosition) {
                    if let userCoordinate = locationService.coordinate {
                        Annotation("Моё местоположение", coordinate: userCoordinate, anchor: .center) {
                            UserLocationMapDot()
                        }
                    }

                    if run.points.count > 1 {
                        MapPolyline(coordinates: run.points.map(\.coordinate))
                            .stroke(.black.opacity(0.35), lineWidth: 9)
                        MapPolyline(coordinates: run.points.map(\.coordinate))
                            .stroke(.white.opacity(0.9), lineWidth: 5)
                    }

                    if visibleRoute.count > 1 {
                        MapPolyline(coordinates: visibleRoute)
                            .stroke(.black.opacity(0.55), lineWidth: 10)
                        MapPolyline(coordinates: visibleRoute)
                            .stroke(.cyan, lineWidth: 6)
                    }

                    ForEach(run.kilometerMarkers) { marker in
                        Annotation("\(marker.kilometer) км", coordinate: marker.coordinate, anchor: .center) {
                            KilometerMapBadge(kilometer: marker.kilometer)
                        }
                    }

                    if let sample {
                        Annotation("Текущая позиция", coordinate: sample.coordinate, anchor: .center) {
                            PlaybackPositionDot()
                        }
                    }
                }
                .mapStyle(satelliteMapEnabled ? .imagery : .standard)
                .mapControls {
                    MapUserLocationButton()
                    MapCompass()
                    MapScaleView()
                }
                .overlay(alignment: .topTrailing) {
                    MapLayerPicker(isSatellite: $satelliteMapEnabled)
                        .padding(12)
                }
                .frame(height: 430)
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .animation(.linear(duration: 0.1), value: playbackElapsed)

                VStack(spacing: 12) {
                    HStack {
                        Text(ContentView.timeString(playbackElapsed))
                            .monospacedDigit()
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(ContentView.timeString(playbackDuration))
                            .monospacedDigit()
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    Slider(
                        value: $playbackElapsed,
                        in: 0...playbackDuration,
                        onEditingChanged: { editing in
                            if editing { isPlaying = false }
                        }
                    )
                    .tint(.cyan)

                    HStack(spacing: 18) {
                        Button {
                            playbackElapsed = 0
                            isPlaying = false
                        } label: {
                            Image(systemName: "backward.end.fill")
                                .font(.title3)
                        }
                        .accessibilityLabel("В начало")

                        Button {
                            if playbackElapsed >= playbackDuration {
                                playbackElapsed = 0
                            }
                            isPlaying.toggle()
                        } label: {
                            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                .font(.title2)
                                .foregroundStyle(.white)
                                .frame(width: 54, height: 54)
                                .background(.blue, in: Circle())
                        }
                        .accessibilityLabel(isPlaying ? "Пауза" : "Воспроизвести")

                        Menu {
                            Button("1×") { playbackSpeed = 1 }
                            Button("2×") { playbackSpeed = 2 }
                            Button("4×") { playbackSpeed = 4 }
                        } label: {
                            Text("\(Int(playbackSpeed))×")
                                .font(.headline.monospacedDigit())
                                .frame(width: 44, height: 44)
                                .background(.secondary.opacity(0.12), in: Circle())
                        }
                        .accessibilityLabel("Скорость воспроизведения")
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding()
                .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))

                if let sample {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        playbackMetric(
                            title: "Дистанция",
                            value: String(format: "%.2f км", sample.distanceMeters / 1_000),
                            symbol: "point.topleft.down.curvedto.point.bottomright.up"
                        )
                        playbackMetric(
                            title: "Текущий темп",
                            value: "\(ContentView.paceString(sample.paceSecondsPerKilometer)) /км",
                            symbol: "stopwatch"
                        )
                        playbackMetric(
                            title: "Скорость",
                            value: sample.speedKilometersPerHour.map { String(format: "%.1f км/ч", $0) } ?? "—",
                            symbol: "speedometer"
                        )
                        playbackMetric(
                            title: "Высота",
                            value: String(format: "%.0f м", sample.altitudeMeters),
                            symbol: "mountain.2"
                        )
                    }
                }
            }
            .padding()
        }
        .navigationTitle("Повтор пробежки")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            playbackElapsed = run.points.first?.elapsedSeconds ?? 0
            if run.points.count > 1 {
                let polyline = MKPolyline(
                    coordinates: run.points.map(\.coordinate),
                    count: run.points.count
                )
                cameraPosition = .rect(polyline.boundingMapRect)
            }
        }
        .onReceive(timer) { _ in
            guard isPlaying else { return }
            let next = playbackElapsed + 0.1 * playbackSpeed
            if next >= playbackDuration {
                playbackElapsed = playbackDuration
                isPlaying = false
            } else {
                playbackElapsed = next
            }
        }
        .onChange(of: playbackElapsed) { _, value in
            if value >= playbackDuration {
                isPlaying = false
            }
        }
    }

    private func playbackMetric(title: String, value: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(title, systemImage: symbol)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.bold().monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
    }
}

private struct PlaybackPositionDot: View {
    var body: some View {
        ZStack {
            Circle()
                .fill(.white)
                .frame(width: 28, height: 28)
            Circle()
                .fill(.orange)
                .frame(width: 20, height: 20)
            Circle()
                .stroke(.white, lineWidth: 2)
                .frame(width: 28, height: 28)
        }
        .shadow(color: .black.opacity(0.35), radius: 4)
    }
}
