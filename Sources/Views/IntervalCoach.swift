import SwiftUI
import Pow

struct RunOption: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    let title: String
    let icon: String
    let value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: icon).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                .lineLimit(1).minimumScaleFactor(0.8)
                .contentTransition(.opacity)
                .animation(reduced ? nil : .smooth(duration: 0.23), value: value)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(.secondary.opacity(0.09), in: RoundedRectangle(cornerRadius: 16))
        .contentShape(Rectangle())
    }
}

struct IntervalCoach: View {
    @Binding var plan: IntervalPlan
    let elapsed: Double
    let tracking: Bool
    var compact = false
    @State private var editing = false
    @State private var draft = IntervalPlan()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Group {
            if compact {
                Button { draft = plan; editing = true } label: {
                    RunOption(title: "Интервалы", icon: "timer",
                              value: plan.enabled ? "\(plan.repetitions) × \(ContentView.timeString(Double(plan.effort)))" : "Выключены")
                }.buttonStyle(RunPressStyle())
            } else { details }
        }
        .sheet(isPresented: $editing) { editor }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Интервалы", systemImage: "timer").font(.headline)
                Spacer()
                Button(plan.enabled ? "Настроены" : "Настроить") {
                    draft = plan; editing = true
                }.disabled(tracking)
            }
            if plan.enabled {
                if tracking {
                    let stage = plan.stage(at: elapsed)
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(stage.title).font(.subheadline.weight(.semibold))
                            Text(ContentView.timeString(Double(stage.remaining)))
                                .font(.system(size: 38, weight: .heavy, design: .rounded))
                                .monospacedDigit().contentTransition(.numericText())
                                .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: stage.remaining)
                        }
                        Spacer()
                        ZStack {
                            Circle().stroke(Color.secondary.opacity(0.15), lineWidth: 6)
                            Circle().trim(from: 0, to: stage.duration > 0 ? 1 - CGFloat(stage.remaining) / CGFloat(stage.duration) : 1)
                                .stroke(Color.runAccent, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                            Image(systemName: stage.remaining == 0 ? "checkmark" : "figure.run").font(.title2)
                        }.frame(width: 62, height: 62)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: stage.remaining)
                        .changeEffect(.ping(shape: Circle(), style: Color.runAccent, count: 2), value: stage.index, isEnabled: !reduceMotion)
                    }
                } else {
                    Text("\(plan.repetitions) × \(ContentView.timeString(Double(plan.effort))) / \(ContentView.timeString(Double(plan.recovery)))")
                        .font(.title3.bold().monospacedDigit())
                    Text("Всего: \(ContentView.timeString(Double(plan.total)))").font(.caption).foregroundStyle(.secondary)
                }
            }
        }.padding(16).background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 20))
    }

    private var editor: some View {
        NavigationStack {
            Form {
                Toggle("Интервальная тренировка", isOn: $draft.enabled)
                Section("Продолжительность") {
                    Stepper("Разминка: \(draft.warmup / 60) мин", value: $draft.warmup, in: 0...1800, step: 60)
                    Stepper("Быстрый отрезок: \(draft.effort) с", value: $draft.effort, in: 15...1800, step: 15)
                    Stepper("Восстановление: \(draft.recovery) с", value: $draft.recovery, in: 15...900, step: 15)
                    Stepper("Повторы: \(draft.repetitions)", value: $draft.repetitions, in: 1...40)
                    Stepper("Заминка: \(draft.cooldown / 60) мин", value: $draft.cooldown, in: 0...1800, step: 60)
                }
            }.navigationTitle("Интервалы").toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { editing = false } }
                ToolbarItem(placement: .confirmationAction) { Button("Сохранить") { plan = draft; editing = false } }
            }
        }
    }
}
