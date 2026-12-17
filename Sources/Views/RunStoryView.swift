import SwiftUI

struct RunStoryView: View {
    let run: RunRecord
    let history: [RunRecord]
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var story: RunStory?
    @State private var playback = false
    @State private var sharing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let story {
                if story.previousBest != nil || story.record != nil || story.comparison != nil {
                    VStack(alignment: .leading, spacing: 6) {
                        if let gain = story.routeGain, let best = story.previousBest {
                            Label("Рекорд маршрута", systemImage: "arrow.up.right").font(.headline)
                            Text("На \(gain) с быстрее прежнего рекорда · \(ContentView.timeString(best.rounded()))")
                        } else {
                            if let best = story.previousBest {
                                LabeledContent("Лучшее время на маршруте", value: ContentView.timeString(best.rounded()))
                                    .font(.headline)
                            }
                            if let comparison = story.comparison { Text(comparison) }
                        }
                        if let record = story.record { Text(record).font(.subheadline.bold()) }
                    }.storyCard()
                }
                if let range = story.paceRange {
                    VStack(alignment: .leading, spacing: 6) {
                        LabeledContent("Разброс темпа", value: "\(range.upperBound - range.lowerBound) с/км")
                            .font(.headline)
                        let fast = ContentView.paceString(Double(range.lowerBound))
                        let slow = ContentView.paceString(Double(range.upperBound))
                        Text("Полных км: \(story.splitCount) · от \(fast) до \(slow)")
                        ForEach(story.moments.indices, id: \.self) { i in
                            Text(story.moments[i].text).monospacedDigit()
                        }
                    }.storyCard()
                }
                if story.hasBreak || run.recoveryNote != nil || story.complete || !run.points.isEmpty {
                    DisclosureGroup {
                        if story.complete {
                            LabeledContent("GPS", value: String(format: "%.0f м", story.gps))
                            if story.steps > 0 { LabeledContent("По шагам", value: String(format: "≈ %.0f м", story.steps)) }
                            if story.straight > 0 { LabeledContent("По прямой", value: String(format: "≈ %.0f м", story.straight)) }
                        }
                        if let change = run.refinementMeters, abs(change) >= 0.5 {
                            Text(String(format: "Уточнение после финиша: %+.0f м", change))
                        }
                        if story.gaps > 0 { Text("Пропуски без оценки: \(story.gaps)") }
                        LabeledContent("Точек GPS", value: "\(run.points.count)")
                        if story.hasBreak || story.poorSignal {
                            Text("В анализ темпа входят только полные километры без разрывов. Рекорд всего маршрута не рассчитывался.")
                        }
                    } label: {
                        Label(story.gpsTitle, systemImage: "location").font(.subheadline.bold())
                    }.font(.footnote).tint(.primary).storyCard()
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack { actions }
                VStack { actions }
            }
        }
        .task(id: [run.id] + history.map(\.id)) {
            let job = Task.detached(priority: .userInitiated) { [run, history] in
                RunStory(run: run, history: history)
            }
            let value = await withTaskCancellationHandler(operation: { await job.value }, onCancel: { job.cancel() })
            guard !Task.isCancelled else { return }
            withAnimation(reduced ? nil : .smooth(duration: 0.35)) { story = value }
        }
        .fullScreenCover(isPresented: $playback) {
            RunPlaybackView(run: run, story: story)
        }
        .sheet(isPresented: $sharing) { StoryShareView(run: run, story: story) }
    }

    @ViewBuilder private var actions: some View {
        if run.hasPlaybackData {
            Button { playback = true } label: {
                Label("Маршрут в 3D", systemImage: "play.fill").fixedSize().frame(maxWidth: .infinity, minHeight: 34)
            }.buttonStyle(.borderedProminent).tint(.runPanel).foregroundStyle(.white)
        }
        Button { sharing = true } label: {
            Label("Поделиться", systemImage: "square.and.arrow.up").fixedSize().frame(maxWidth: .infinity, minHeight: 34)
        }.buttonStyle(.bordered).tint(.primary)
    }
}

private extension View {
    func storyCard() -> some View {
        font(.subheadline)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 20))
            .transition(.opacity.combined(with: .offset(y: 7)))
    }
}
