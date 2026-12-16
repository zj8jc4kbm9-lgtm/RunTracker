import SwiftUI
import Charts
import Pow

struct TrainingInsights: View {
    let runs: [RunRecord]
    @AppStorage("weeklyDistanceGoal") private var goal = 40.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showGoal = false
    @State private var draftGoal = 40.0
    @State private var visible = false
    private var calendar: Calendar { .current }
    private var weekRuns: [RunRecord] {
        guard let interval = calendar.dateInterval(of: .weekOfYear, for: Date()) else { return [] }
        return runs.filter { interval.contains($0.startedAt) }
    }
    private var total: Double { weekRuns.reduce(0) { $0 + $1.distanceKilometers } }
    private var ratio: Double { max(0, total / max(1, goal)) }
    private var fraction: Double { min(1, ratio) }
    private var progressPercent: Int { Int((ratio * 100).rounded(.down)) }
    private var days: [Date] {
        let today = calendar.startOfDay(for: Date())
        return (0..<84).compactMap { calendar.date(byAdding: .day, value: $0 - 83, to: today) }
    }
    private var daily: [Date: Double] {
        Dictionary(grouping: runs, by: { calendar.startOfDay(for: $0.startedAt) })
            .mapValues { $0.reduce(0) { $0 + $1.distanceKilometers } }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Label("Цель на неделю", systemImage: "target")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Button {
                        draftGoal = goal
                        showGoal = true
                    } label: {
                        Image(systemName: "pencil")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(width: 44, height: 44)
                            .background(.secondary.opacity(0.1), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Изменить недельную цель")
                }
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(String(format: "%.1f", total))
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                    Text(String(format: "/ %.0f км", goal))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(progressPercent)%")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                }
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.secondary.opacity(0.12))
                        Capsule().fill(Color.runAccent)
                            .frame(width: geometry.size.width * (visible ? fraction : 0))
                    }
                }
                .frame(height: 8)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: fraction)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Прогресс недельной цели")
                .accessibilityValue("\(progressPercent)%")
                Text(total >= goal ? "Цель выполнена" : String(format: "Осталось %.1f км до цели", ceil((goal - total) * 10) / 10))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
            .background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 22))
            VStack(alignment: .leading, spacing: 12) {
                Text("Календарь активности").font(.headline)
                Text("Последние 12 недель").font(.caption).foregroundStyle(.secondary)
                let values = daily
                LazyHGrid(rows: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                    ForEach(days, id: \.self) { date in
                        let km = values[date] ?? 0
                        RoundedRectangle(cornerRadius: 4)
                            .fill(km == 0 ? Color.secondary.opacity(0.12) : Color.runAccent.opacity(min(1, 0.35 + km / 25)))
                            .frame(minWidth: 12, maxWidth: .infinity, minHeight: 15, maxHeight: 15)
                            .accessibilityLabel(date.formatted(date: .abbreviated, time: .omitted) + String(format: ", %.1f км", km))
                    }
                }.frame(height: 130)
                HStack { Text("Нет пробежек"); Spacer(); Text("Больше километров") }.font(.caption2).foregroundStyle(.secondary)
            }.padding(16).background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 22))
        }
        .onAppear { withAnimation(reduceMotion ? nil : .spring(response: 0.9, dampingFraction: 0.8)) { visible = true } }
        .sheet(isPresented: $showGoal) {
            NavigationStack {
                Form {
                    Section("Километров в неделю") {
                        Slider(value: $draftGoal, in: 5...200, step: 5)
                            .accessibilityLabel("Километров в неделю")
                            .accessibilityValue("\(Int(draftGoal)) км")
                        Stepper(value: $draftGoal, in: 5...200, step: 5) { Text("\(Int(draftGoal)) км").monospacedDigit() }
                        Text(total >= draftGoal ? "Эта цель уже выполнена" : String(format: "До цели на этой неделе осталось %.1f км", ceil((draftGoal - total) * 10) / 10))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }.navigationTitle("Недельная цель").navigationBarTitleDisplayMode(.inline).toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Отмена") { showGoal = false } }
                    ToolbarItem(placement: .confirmationAction) { Button("Готово") { goal = draftGoal; showGoal = false } }
                }
            }.presentationDetents([.medium, .large])
        }
    }
}
