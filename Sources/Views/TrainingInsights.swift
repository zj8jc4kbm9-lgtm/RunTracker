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
    private var fraction: Double { min(1, total / max(1, goal)) }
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
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text("ТРЕНИРОВОЧНАЯ ЦЕЛЬ").font(.caption2.weight(.heavy)).tracking(2).foregroundStyle(Color.runAccent)
                    Text("Эта неделя").font(.title2.bold()).foregroundStyle(.white)
                    Text(String(format: "%.1f / %.0f км", total, goal)).font(.title3.monospacedDigit()).foregroundStyle(.white)
                    Button("Изменить цель") { draftGoal = goal; showGoal = true }
                        .font(.caption.weight(.semibold)).foregroundStyle(Color.runAccent)
                }
                Spacer()
                ZStack {
                    Circle().stroke(.white.opacity(0.13), lineWidth: 9)
                    Circle().trim(from: 0, to: visible ? fraction : 0)
                        .stroke(Color.runAccent, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(Int(fraction * 100))%").font(.title3.bold().monospacedDigit()).foregroundStyle(.white)
                }.frame(width: 92, height: 92)
            }.padding(20)
                .background(.black, in: RoundedRectangle(cornerRadius: 28))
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
                        Stepper(value: $draftGoal, in: 5...200, step: 5) { Text("\(Int(draftGoal)) км").monospacedDigit() }
                    }
                }.navigationTitle("Цель").toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Готово") { goal = draftGoal; showGoal = false } }
                }
            }.presentationDetents([.medium])
        }
    }
}
