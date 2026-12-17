import SwiftUI
import Charts
import Pow

struct TrainingInsights: View {
    @AppStorage("launchVibration") private var vibration = true
    let runs: [RunRecord]
    var calendarOnly = false
    @AppStorage("weeklyDistanceGoal") private var goal = 40.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showGoal = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var visible = false
    private var calendar: Calendar { .current }
    private var weekRuns: [RunRecord] {
        let now = Date()
        guard let interval = calendar.dateInterval(of: .weekOfYear, for: now) else { return [] }
        return runs.filter { $0.startedAt >= interval.start && $0.startedAt < interval.end && $0.startedAt <= now }
    }
    private var total: Double { weekRuns.reduce(0) { $0 + $1.distanceKilometers } }
    @AppStorage("runMiles") private var miles = false
    private var units: RunUnits { RunUnits(miles: miles) }
    private func display(_ km: Double) -> String { WeeklyGoal.label(km * 1000 / units.meters) }
    private var ratio: Double { max(0, total / max(0.1, goal)) }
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
            if !calendarOnly { goalCard } else {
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
                                .accessibilityLabel(date.formatted(date: .abbreviated, time: .omitted) + ", " + units.distance(km * 1000))
                        }
                    }.frame(height: 130)
                    HStack { Text("Нет пробежек"); Spacer(); Text("Больше километров") }.font(.caption2).foregroundStyle(.secondary)
                }.padding(16).background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 22))
            }
        }
        .onAppear { withAnimation(reduceMotion ? nil : .spring(response: 0.9, dampingFraction: 0.8)) { visible = true } }
        .sensoryFeedback(.success, trigger: goal) { _, _ in vibration }
        .sheet(isPresented: $showGoal) {
            WeeklyGoalEditor(goal: goal, total: total) { goal = $0 }
        }
    }

    private var goalCard: some View {
        Button {
            showGoal = true
        } label: {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
                : AnyLayout(HStackLayout(spacing: 16))
            layout {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Text("ЦЕЛЬ НА НЕДЕЛЮ")
                            .font(.caption2.weight(.heavy)).tracking(1.3)
                        Image(systemName: "pencil").font(.caption.bold())
                    }
                    .foregroundStyle(.white.opacity(0.8))

                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 5) { distance }
                        VStack(alignment: .leading, spacing: 2) { distance }
                    }
                    Text(miles && total < goal ? "Осталось " + units.distance((goal - total) * 1000) : WeeklyGoal.remaining(goal, total: total))
                        .font(.subheadline)
                        .foregroundStyle(total >= goal ? Color.runAccent : .white.opacity(0.72))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                ZStack {
                    Circle().stroke(.white.opacity(0.11), lineWidth: 9)
                    Circle().trim(from: 0, to: visible ? fraction : 0)
                        .stroke(Color.runAccent, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.55), value: fraction)
                    Text("\(visible || reduceMotion ? progressPercent : 0)%")
                        .contentTransition(.numericText())
                        .animation(reduceMotion ? nil : .smooth(duration: 0.55), value: progressPercent)
                        .font(.title3.bold().monospacedDigit())
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .padding(9)
                }
                .frame(width: 92, height: 92)
                .padding(5)
            }
            .foregroundStyle(.white)
            .padding(20)
            .background {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(LinearGradient(colors: [Color.runPanel, .black], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay {
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .strokeBorder(.white.opacity(0.12))
                    }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(RunPressStyle())
        .accessibilityLabel("Цель на неделю")
        .accessibilityValue("\(display(total)) из \(display(goal)) \(units.label), \(progressPercent)%")
        .accessibilityHint("Изменить недельную цель")
    }

    @ViewBuilder private var distance: some View {
        Text(display(total))
            .contentTransition(.numericText())
            .animation(reduceMotion ? nil : .smooth(duration: 0.4), value: total)
            .font(.system(size: 34, weight: .bold, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.65)
        Text("из \(display(goal)) \(units.label)")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.white.opacity(0.72))
    }
}

private struct WeeklyGoalEditor: View {
    @AppStorage("launchVibration") private var vibration = true
    let total: Double
    let save: (Double) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft: String
    @State private var tick = 0

    init(goal: Double, total: Double, save: @escaping (Double) -> Void) {
        self.total = total
        self.save = save
        _draft = State(initialValue: WeeklyGoal.label(goal))
    }

    private var value: Double? { WeeklyGoal.parse(draft) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    HStack(spacing: 12) {
                        adjust(-1)
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            TextField("0", text: $draft)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.center)
                                .font(.system(size: 38, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .minimumScaleFactor(0.55)
                                .accessibilityLabel("Километров в неделю")
                            Text("км").font(.headline).foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
                        adjust(1)
                    }
                    Slider(value: Binding(
                        get: { max(1, value ?? 1) },
                        set: { draft = WeeklyGoal.label($0) }
                    ), in: 1...200, step: 1)
                    .accessibilityLabel("Цель в целых километрах")

                    if let value {
                        Text(WeeklyGoal.remaining(value, total: total))
                            .font(.headline).foregroundStyle(.primary)
                        Text("Кнопки меняют цель на 1 км. Для точного значения нажми на число и введи, например, 7,5.")
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Введи от 0,1 до 200 км с одной цифрой после запятой или целое число.")
                            .foregroundStyle(.orange)
                    }
                }
                .multilineTextAlignment(.center)
                .font(.subheadline)
                .padding(22)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Цель на неделю")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") {
                        guard let value else { return }
                        save(value)
                        dismiss()
                    }
                    .disabled(value == nil)
                }
            }
        }
        .tint(.primary)
        .sensoryFeedback(.selection, trigger: tick) { _, _ in vibration }
        .presentationDetents([.medium, .large])
    }

    private func adjust(_ amount: Double) -> some View {
        let next = (value ?? 0) + amount
        return Button {
            draft = WeeklyGoal.label(next)
            tick += 1
        } label: {
            Image(systemName: amount > 0 ? "plus" : "minus")
                .font(.title3.bold())
                .frame(width: 48, height: 48)
                .foregroundStyle(.white)
                .background(Color.runPanel, in: Circle())
        }
        .disabled(value == nil || !WeeklyGoal.limits.contains(next))
        .accessibilityLabel(amount > 0 ? "Добавить километр" : "Убавить километр")
    }
}
