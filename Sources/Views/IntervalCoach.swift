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
    let stage: IntervalPlan.Stage?
    private var tracking: Bool { stage != nil }
    var compact = false
    @State private var editing = false
    @State private var draft = IntervalPlan()
    @State private var warmText = ""
    @State private var coolText = ""

    private func openEditor() {
        draft = plan
        warmText = kilometers(plan.warmupMeters ?? 1000)
        coolText = kilometers(plan.cooldownMeters ?? 1000)
        editing = true
    }

    private func kilometers(_ meters: Int) -> String {
        (Double(meters) / 1000).formatted(.number.locale(Locale(identifier: "ru_RU"))
            .grouping(.never).precision(.fractionLength(0...3)))
    }

    private var validFields: Bool {
        (draft.warmupMeters == nil || IntervalPlan.parseKilometers(warmText) != nil) &&
        (draft.cooldownMeters == nil || IntervalPlan.parseKilometers(coolText) != nil)
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Group {
            if compact {
                Button { openEditor() } label: {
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
                    openEditor()
                }.disabled(tracking)
            }
            if plan.enabled {
                if let stage {
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(stage.title).font(.subheadline.weight(.semibold))
                            Text(stage.remainingText)
                                .font(.system(size: 38, weight: .heavy, design: .rounded))
                                .monospacedDigit().contentTransition(.numericText())
                                .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: stage.remaining)
                        }
                        Spacer()
                        ZStack {
                            Circle().stroke(Color.secondary.opacity(0.15), lineWidth: 6)
                            Circle().trim(from: 0, to: stage.target > 0 ? 1 - CGFloat(stage.remaining) / CGFloat(stage.target) : 1)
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
                    Text(summary(plan)).font(.caption).foregroundStyle(.secondary)
                }
            }
        }.padding(16).background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 20))
    }

    private func summary(_ value: IntervalPlan) -> String {
        let seconds = value.workSeconds + (value.warmupMeters == nil ? value.warmup : 0)
            + (value.cooldownMeters == nil ? value.cooldown : 0)
        let meters = (value.warmupMeters ?? 0) + (value.cooldownMeters ?? 0)
        let time = ContentView.timeString(Double(seconds))
        if meters == 0 { return "Всего: \(time)" }
        return "По времени: \(time) · По дистанции: \(IntervalPlan.distanceLabel(meters))"
    }

    private func edge(_ title: String, seconds: Binding<Int>, meters: Binding<Int?>, text: Binding<String>) -> some View {
        Section {
            Picker(title, selection: Binding<Bool>(
                get: { meters.wrappedValue != nil },
                set: { meters.wrappedValue = $0 ? (IntervalPlan.parseKilometers(text.wrappedValue) ?? 1000) : nil }
            )) {
                Text("Время").tag(false)
                Text("Дистанция").tag(true)
            }.pickerStyle(.segmented)
            if meters.wrappedValue != nil {
                HStack {
                    Text("Дистанция")
                    TextField("1,5", text: text)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .accessibilityLabel("\(title) в километрах")
                        .onChange(of: text.wrappedValue) { _, value in
                            if let parsed = IntervalPlan.parseKilometers(value) { meters.wrappedValue = parsed }
                        }
                    Text("км").foregroundStyle(.secondary)
                }
                if IntervalPlan.parseKilometers(text.wrappedValue) == nil {
                    Text("Введи от 0 до 100 км, до трёх знаков после запятой.").font(.caption).foregroundStyle(.red)
                }
            } else {
                Stepper("Время: \(seconds.wrappedValue / 60) мин", value: seconds, in: 0...3600, step: 60)
            }
        } header: {
            Text(title)
        } footer: {
            if (meters.wrappedValue ?? seconds.wrappedValue) == 0 { Text("Этап будет пропущен.") }
        }
    }

    private var editor: some View {
        NavigationStack {
            Form {
                Toggle("Интервальная тренировка", isOn: $draft.enabled)
                edge("Разминка", seconds: $draft.warmup, meters: $draft.warmupMeters, text: $warmText)
                Section("Интервалы") {
                    Stepper("Быстрый отрезок: \(draft.effort) с", value: $draft.effort, in: 15...1800, step: 15)
                    Stepper("Восстановление: \(draft.recovery) с", value: $draft.recovery, in: 15...900, step: 15)
                    Stepper("Повторы: \(draft.repetitions)", value: $draft.repetitions, in: 1...40)
                }
                edge("Заминка", seconds: $draft.cooldown, meters: $draft.cooldownMeters, text: $coolText)
                if validFields { Text(summary(draft)).font(.footnote).foregroundStyle(.secondary) }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Интервалы").navigationBarTitleDisplayMode(.inline).toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { editing = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        if draft.warmupMeters != nil { draft.warmupMeters = IntervalPlan.parseKilometers(warmText) }
                        if draft.cooldownMeters != nil { draft.cooldownMeters = IntervalPlan.parseKilometers(coolText) }
                        plan = draft
                        editing = false
                    }.disabled(!validFields || !draft.isValid)
                }
            }
        }
    }
}
