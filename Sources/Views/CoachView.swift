import SwiftUI
import Pow

struct CoachView: View {
    let runs: [RunRecord]
    let tracking: Bool
    let apply: (CoachWorkout) -> Void
    @State private var settings = CoachSettings.load()
    @State private var plan: [CoachWorkout] = []
    @State private var generation = 0
    @State private var week = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var engine: CoachEngine { CoachEngine(settings: settings, runs: runs) }
    private var weekPlan: [CoachWorkout] {
        let start = week * settings.weekdays.count
        return Array(plan.dropFirst(start).prefix(settings.weekdays.count))
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("RUNTRACKER COACH", systemImage: "sparkles").font(.caption.bold()).tracking(2).foregroundStyle(Color.runAccent)
                        Text("Твой план. Твой темп.").font(.system(size: 30, weight: .heavy, design: .rounded)).foregroundStyle(.white)
                        Text("Персональная подготовка без интернета и подписки").font(.subheadline).foregroundStyle(.white.opacity(0.75))
                        Text(String(format: "База: %.1f км/нед", engine.baseline)).font(.headline.monospacedDigit()).foregroundStyle(Color.runAccent)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(22)
                    .background(.black, in: RoundedRectangle(cornerRadius: 28))
                    VStack(alignment: .leading, spacing: 15) {
                        Text("Настройки подготовки").font(.headline)
                        Picker("Дистанция", selection: $settings.distance) {
                            ForEach([5.0, 10, 21.1, 42.2, 60, 80, 100], id: \.self) { Text(String(format: "%g км", $0)).tag($0) }
                        }.pickerStyle(.menu)
                        Stepper("Срок: \(settings.weeks) нед.", value: $settings.weeks, in: 4...52, step: 2)
                        if engine.recentWeekly == 0 {
                            Stepper("Привычный объём: \(Int(settings.baseline)) км/нед", value: $settings.baseline, in: 0...200, step: 5)
                        }
                        Text("Дни тренировок").font(.subheadline.weight(.medium))
                        HStack(spacing: 5) {
                            ForEach([2,3,4,5,6,7,1], id: \.self) { day in
                                let chosen = settings.weekdays.contains(day)
                                Button {
                                    if chosen { settings.weekdays.removeAll { $0 == day } } else { settings.weekdays.append(day) }
                                } label: {
                                    Text(["Вс","Пн","Вт","Ср","Чт","Пт","Сб"][day-1]).font(.caption.bold())
                                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                                        .background(chosen ? Color.runAccent : Color.secondary.opacity(0.1), in: Capsule())
                                        .foregroundStyle(chosen ? Color.black : Color.primary)
                                }.buttonStyle(.plain)
                            }
                        }
                        Toggle("Повышенная усталость", isOn: $settings.tired).tint(.green)
                        Toggle("Новая или усиливающаяся боль", isOn: $settings.pain).tint(.green)
                        if let warning = engine.warning { Text(warning).font(.footnote).foregroundStyle(.secondary) }
                        Button {
                            settings.save()
                            withAnimation(reduceMotion ? nil : .spring(response: 0.55, dampingFraction: 0.8)) { plan = engine.generate(); week = 0; generation += 1 }
                        } label: {
                            Label("Сгенерировать план", systemImage: "sparkles").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
                        }.modifier(RunGlassButton(prominent: true)).tint(.runAccent).foregroundStyle(.black)
                        .changeEffect(.shine(duration: 0.8), value: generation, isEnabled: !reduceMotion)
                    }.padding(16).background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 22))
                    if !plan.isEmpty {
                        HStack {
                            Button { week = max(0, week - 1) } label: { Image(systemName: "chevron.left") }.disabled(week == 0)
                            Spacer()
                            Text("Неделя \(week + 1)").font(.headline)
                            Spacer()
                            Button { week += 1 } label: { Image(systemName: "chevron.right") }.disabled((week + 1) * settings.weekdays.count >= plan.count)
                        }.modifier(RunGlassButton())
                        Text(String(format: "Объём: %.1f км", weekPlan.reduce(0) { $0 + $1.kilometers })).font(.title2.bold())
                        ForEach(weekPlan) { workout in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(workout.day.formatted(.dateTime.weekday(.wide).day().month())).font(.caption).foregroundStyle(.secondary)
                                Text(workout.title).font(.headline)
                                Text(String(format: "%.1f км", workout.kilometers)).font(.system(size: 32, weight: .heavy, design: .rounded))
                                Text(workout.explanation).font(.subheadline).foregroundStyle(.secondary)
                                Button("Выбрать тренировку") { apply(workout) }.modifier(RunGlassButton()).disabled(tracking)
                            }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
                            .background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 20))
                        }
                    }
                    CoachChatView(runs: runs, settings: settings, tracking: tracking)
                    Text("Алгоритмический план, не медицинская рекомендация и не гарантия готовности к дистанции. Перегенерируй после изменения самочувствия или объёма.").font(.footnote).foregroundStyle(.secondary)
                }.padding()
            }.navigationTitle("Тренер")
        }
        .onAppear { if plan.isEmpty { plan = engine.generate() } }
        .onChange(of: settings) { _, value in value.save(); plan = []; week = 0 }
    }
}
