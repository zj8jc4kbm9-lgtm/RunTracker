import SwiftUI
import WidgetKit

private struct WeekEntry: TimelineEntry {
    let date: Date
    let summary: WeekSummary?
}

private struct WeekProvider: TimelineProvider {
    func placeholder(in context: Context) -> WeekEntry {
        WeekEntry(date: .now, summary: WeekSummary(end: Date().addingTimeInterval(86400), meters: 12400, goal: 25000, count: 3, seconds: 3900, miles: false))
    }
    private func read() -> WeekEntry {
        let summary = WeekSummary.file.flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(WeekSummary.self, from: $0) }
        return WeekEntry(date: .now, summary: summary)
    }
    func getSnapshot(in context: Context, completion: @escaping (WeekEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : read())
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<WeekEntry>) -> Void) {
        let entry = read()
        if let end = entry.summary?.end, end > entry.date {
            completion(Timeline(entries: [entry, WeekEntry(date: end, summary: entry.summary)], policy: .atEnd))
        } else {
            completion(Timeline(entries: [entry], policy: .never))
        }
    }
}

struct WeeklyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WeekSummary.kind, provider: WeekProvider()) { entry in
            VStack(alignment: .leading, spacing: 6) {
                Label("Неделя", systemImage: "figure.run").font(.caption.bold()).foregroundStyle(Color(red: 0.77, green: 0.97, blue: 0.23))
                if let week = entry.summary {
                    let current = entry.date < week.end
                    let units = RunUnits(miles: week.miles)
                    let distance = current ? week.meters : 0
                    Text(units.distance(distance)).font(.title2.bold()).monospacedDigit()
                    ProgressView(value: min(1, distance / max(1, week.goal))).tint(.green)
                    Text("Цель " + units.distance(week.goal)).font(.caption)
                    Text("Бег: \(current ? week.count : 0) · \(current ? Int(week.seconds / 60) : 0) мин").font(.caption2)
                } else {
                    Text("Открой RunTracker. Если данных нет, проверь подпись App Groups.").font(.caption)
                }
            }.foregroundStyle(.white).minimumScaleFactor(0.7)
                .containerBackground(Color(white: 0.095), for: .widget)
        }
        .configurationDisplayName("Цель на неделю")
        .description("Дистанция, число тренировок и время бега.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
