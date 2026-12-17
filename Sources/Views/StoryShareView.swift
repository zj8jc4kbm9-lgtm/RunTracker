import SwiftUI
import AVFoundation

struct StoryShareView: View {
    let run: RunRecord
    let story: RunStory?
    @Environment(\.dismiss) private var dismiss
    @State private var includeRoute = false
    @State private var item: Export?
    @State private var exporting = false
    @State private var failed = false
    private struct Export: Identifiable {
        let id = UUID()
        let value: Any
    }

    private var poster: StoryPoster {
        StoryPoster(run: run, show: includeRoute,
                    time: ContentView.timeString(run.duration),
                    pace: ContentView.paceString(run.averagePaceSecondsPerKilometer),
                    highlight: story?.record ?? story?.moments.first?.text)
    }
    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Image(uiImage: poster.image(1)).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .accessibilityLabel("Карточка пробежки, \(run.distanceKilometers, specifier: "%.2f") км")
                if !run.points.recordedLines.isEmpty {
                    Toggle("Показать контур маршрута", isOn: $includeRoute).disabled(exporting)
                }
                if exporting {
                    ProgressView("Создаём видео…")
                    Button("Отменить") { exporting = false }
                } else {
                    Button { item = Export(value: poster.image(1)) } label: {
                        Label("Поделиться карточкой", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity, minHeight: 34)
                    }.buttonStyle(.borderedProminent).tint(.runPanel).foregroundStyle(.white)
                    Button { exporting = true } label: {
                        Label("Создать видео · 6 с", systemImage: "film")
                    }.buttonStyle(.bordered)
                }
            }.padding()
            .navigationTitle("RunStory").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Закрыть") { dismiss() } }
        }
        .task(id: exporting) {
            guard exporting else { return }
            do {
                let url = try await poster.movie()
                if Task.isCancelled { try? FileManager.default.removeItem(at: url); return }
                item = Export(value: url)
            } catch {
                if Task.isCancelled { return }
                failed = true
            }
            exporting = false
        }
        .sheet(item: $item) { export in
            ActivityShareSheet(activityItems: [export.value])
                .onDisappear {
                    if let url = export.value as? URL { try? FileManager.default.removeItem(at: url) }
                }
        }
        .alert("Не удалось создать видео", isPresented: $failed) {
            Button("Закрыть", role: .cancel) {}
        }
    }
}

private struct StoryPoster: Sendable {
    private let km: Double
    private let time: String
    private let pace: String
    private let highlight: String?
    private let lines: [[CGPoint]]
    private let size = CGSize(width: 720, height: 1280)

    init(run: RunRecord, show: Bool, time: String, pace: String, highlight: String?) {
        km = run.distanceKilometers
        self.time = time
        self.pace = pace
        self.highlight = highlight
        let paths = show ? run.points.recordedLines : []
        let all = paths.flatMap { $0 }
        let x = all.map(\.longitude)
        let y = all.map(\.latitude)
        let left = x.min() ?? 0
        let top = y.max() ?? 0
        let cosine = max(0.01, cos(top * .pi / 180))
        let width = ((x.max() ?? 0) - left) * cosine
        let height = top - (y.min() ?? 0)
        let scale = min(556 / max(0.000001, width), 510 / max(0.000001, height))
        lines = paths.map { path in
            path.map { point in
                CGPoint(x: 360 + ((point.longitude - left) * cosine - width / 2) * scale,
                        y: 460 + ((top - point.latitude) - height / 2) * scale)
            }
        }
    }

    func image(_ progress: Double) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let accent = UIColor(red: 0.77, green: 0.97, blue: 0.23, alpha: 1)
            UIColor(white: 0.085, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            func text(_ string: String, _ y: CGFloat, _ fontSize: CGFloat, _ color: UIColor = .white) {
                let style = NSMutableParagraphStyle()
                style.alignment = .center
                (string as NSString).draw(in: CGRect(x: 24, y: y, width: 672, height: fontSize * 2.6),
                    withAttributes: [.font: UIFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .bold),
                                     .foregroundColor: color, .paragraphStyle: style])
            }
            text("R U N T R A C K E R", 85, 26, accent)
            if lines.isEmpty {
                let circle = UIBezierPath(arcCenter: CGPoint(x: 360, y: 460), radius: 210,
                                          startAngle: -.pi / 2, endAngle: -.pi / 2 + 2 * .pi * progress, clockwise: true)
                circle.lineCapStyle = .round
                circle.lineWidth = 12
                accent.setStroke()
                circle.stroke()
                text("RUN", 394, 104)
            } else {
                let trace = UIBezierPath()
                var remaining = Int(Double(lines.reduce(0) { $0 + $1.count - 1 }) * progress)
                for line in lines {
                    guard let start = line.first, remaining > 0 else { continue }
                    trace.move(to: start)
                    for point in line.dropFirst().prefix(remaining) {
                        trace.addLine(to: point)
                        remaining -= 1
                    }
                }
                trace.lineJoinStyle = .round
                trace.lineCapStyle = .round
                trace.lineWidth = 9
                accent.setStroke()
                trace.stroke()
            }
            text(String(format: "%.2f км", km), 790, km >= 100 ? 88 : 112)
            text(time + "   ·   " + pace + " /км", 955, 40)
            if let highlight { text(highlight, 1100, 29, accent) }
        }
    }

    enum Failure: Error { case encoding }
    func movie() async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        var done = false
        defer {
            if !done {
                if writer.status == .writing { writer.cancelWriting() }
                try? FileManager.default.removeItem(at: url)
            }
        }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 720, AVVideoHeightKey: 1280
        ])
        let adapter = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input,
            sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                                          kCVPixelBufferWidthKey as String: 720, kCVPixelBufferHeightKey as String: 1280,
                                          kCVPixelBufferCGBitmapContextCompatibilityKey as String: true])
        guard writer.canAdd(input) else { throw Failure.encoding }
        writer.add(input)
        guard writer.startWriting() else { throw Failure.encoding }
        writer.startSession(atSourceTime: .zero)
        guard let pool = adapter.pixelBufferPool else { throw Failure.encoding }
        for frame in 0..<144 {
            try Task.checkCancellation()
            var retries = 0
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing, retries < 1000 else { throw Failure.encoding }
                try await Task.sleep(nanoseconds: 10_000_000)
                retries += 1
            }
            try autoreleasepool {
                var buffer: CVPixelBuffer?
                guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
                      let buffer, let image = image(min(1, Double(frame) / 110)).cgImage else { throw Failure.encoding }
                guard CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess else { throw Failure.encoding }
                do {
                    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
                    guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: 720, height: 1280,
                        bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
                    else { throw Failure.encoding }
                    ctx.draw(image, in: CGRect(origin: .zero, size: size))
                }
                guard adapter.append(buffer, withPresentationTime: CMTime(value: Int64(frame), timescale: 24))
                else { throw Failure.encoding }
            }
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw Failure.encoding }
        done = true
        return url
    }
}
