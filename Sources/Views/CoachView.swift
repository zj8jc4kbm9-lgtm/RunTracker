import SwiftUI
import Pow

private enum CoachSection: String, CaseIterable, Identifiable {
    case chat = "Чат"
    case plan = "Мой план"

    var id: String { rawValue }
}

struct CoachView: View {
    let runs: [RunRecord]
    let tracking: Bool
    let apply: (CoachWorkout) -> Void

    @StateObject private var ai = CoachAIManager()
    @State private var settings = CoachSettings.load()
    @State private var plan: [CoachWorkout] = []
    @State private var generation = 0
    @State private var week = 0
    @State private var isGeneratingPlan = false
    @State private var generationError: String?
    @State private var durationRationale: String?
    @State private var selectedSection: CoachSection = .chat
    @State private var chatMessages: [CoachChatMessage] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var engine: CoachEngine { CoachEngine(settings: settings, runs: runs) }

    private var weekPlan: [CoachWorkout] {
        let start = week * settings.weekdays.count
        return Array(plan.dropFirst(start).prefix(settings.weekdays.count))
    }

    private var weekCount: Int {
        max(1, Int(ceil(Double(plan.count) / Double(max(1, settings.weekdays.count)))))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    hero

                    if !ai.isReady {
                        modelSetup
                    } else {
                        sectionPicker

                        if selectedSection == .chat {
                            CoachChatView(
                                ai: ai,
                                runs: runs,
                                settings: settings,
                                plan: plan,
                                planWeeks: plan.isEmpty ? nil : settings.weeks,
                                planRationale: durationRationale,
                                tracking: tracking,
                                messages: $chatMessages
                            )
                        } else {
                            planSection
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("ИИ-тренер")
        }
        .onChange(of: settings) { oldValue, value in
            value.save()
            let preparationChanged =
                oldValue.distance != value.distance ||
                oldValue.raceDate != value.raceDate ||
                oldValue.weekdays != value.weekdays ||
                oldValue.baseline != value.baseline ||
                oldValue.tired != value.tired ||
                oldValue.pain != value.pain

            if preparationChanged {
                plan = []
                week = 0
                generationError = nil
                durationRationale = nil
            }
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 11) {
            Label("RUNTRACKER COACH", systemImage: "sparkles")
                .font(.caption.bold())
                .tracking(2)
                .foregroundStyle(Color.runAccent)

            Text("Беговой тренер, который знает твой контекст.")
                .font(.system(size: 27, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)

            Text("Обсуждай тренировки в чате или строй подготовку в разделе «Мой план». ИИ учитывает историю пробежек, цели и выбранный график.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.76))
                .fixedSize(horizontal: false, vertical: true)

            if ai.isReady {
                HStack(spacing: 8) {
                    Label(ai.modelDisplayName, systemImage: "cpu")
                    Text("·")
                    Text(String(format: "База %.1f км/нед", engine.baseline))
                        .monospacedDigit()
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.runAccent)
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(22)
        .background(.black, in: RoundedRectangle(cornerRadius: 28))
    }

    private var sectionPicker: some View {
        Picker("Раздел тренера", selection: $selectedSection) {
            ForEach(CoachSection.allCases) { section in
                Text(section.rawValue).tag(section)
            }
        }
        .pickerStyle(.segmented)
        .accessibilityLabel("Раздел ИИ-тренера")
    }

    private var planSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            preparationSettings

            if let generationError {
                Text(generationError)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
            }

            if !plan.isEmpty {
                generatedPlan
            } else if !isGeneratingPlan {
                VStack(alignment: .leading, spacing: 8) {
                    Label("План ещё не создан", systemImage: "calendar.badge.plus")
                        .font(.headline)
                    Text("Укажи цель и доступные дни. Vento Coach оценит твою текущую базу, самостоятельно определит срок подготовки и составит план.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 20))
            }

            Text("План проходит программную проверку структуры и ограничений нагрузки. Он не является медицинской рекомендацией и не гарантирует готовность к старту.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var hasRaceDate: Binding<Bool> {
        Binding(
            get: { settings.raceDate != nil },
            set: { enabled in
                if enabled {
                    settings.raceDate = Calendar.current.date(byAdding: .weekOfYear, value: 24, to: Date()) ?? Date()
                } else {
                    settings.raceDate = nil
                }
            }
        )
    }

    private var raceDateBinding: Binding<Date> {
        Binding(
            get: { settings.raceDate ?? Calendar.current.date(byAdding: .weekOfYear, value: 24, to: Date()) ?? Date() },
            set: { settings.raceDate = $0 }
        )
    }

    private var preparationSettings: some View {
        VStack(alignment: .leading, spacing: 15) {
            VStack(alignment: .leading, spacing: 5) {
                Label("Параметры подготовки", systemImage: "target")
                    .font(.headline)
                Text("Эти данные вместе с историей пробежек получает ИИ — отдельная настройка тренера не нужна.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Picker("Целевая дистанция", selection: $settings.distance) {
                ForEach([5.0, 10, 21.1, 42.2, 60, 80, 100], id: \.self) {
                    Text(String(format: "%g км", $0)).tag($0)
                }
            }
            .pickerStyle(.menu)

            Toggle("У меня уже есть дата старта", isOn: hasRaceDate)
                .tint(.runAccent)

            if settings.raceDate != nil {
                DatePicker("Дата соревнования", selection: raceDateBinding, in: Date()..., displayedComponents: .date)
            } else {
                Text("Если даты нет, срок подготовки определит ИИ по цели и истории пробежек.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if engine.recentWeekly == 0 {
                Stepper("Привычный объём: \(Int(settings.baseline)) км/нед", value: $settings.baseline, in: 0...200, step: 5)
            } else {
                HStack {
                    Label("Средний объём за 28 дней", systemImage: "figure.run")
                        .font(.subheadline)
                    Spacer()
                    Text(String(format: "%.1f км/нед", engine.recentWeekly))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                }
            }

            Text("Дни, когда можешь тренироваться")
                .font(.subheadline.weight(.medium))

            HStack(spacing: 5) {
                ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { day in
                    let chosen = settings.weekdays.contains(day)
                    Button {
                        if chosen {
                            settings.weekdays.removeAll { $0 == day }
                        } else {
                            settings.weekdays.append(day)
                        }
                    } label: {
                        Text(["Вс", "Пн", "Вт", "Ср", "Чт", "Пт", "Сб"][day - 1])
                            .font(.caption.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(chosen ? Color.runAccent : Color.secondary.opacity(0.1), in: Capsule())
                            .foregroundStyle(chosen ? Color.black : Color.primary)
                    }
                    .buttonStyle(.plain)
                    .disabled(!chosen && settings.weekdays.count >= 6)
                }
            }

            Text("Выбери от двух до шести дней. Остальные дни останутся днями восстановления.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Toggle("Повышенная усталость", isOn: $settings.tired)
                .tint(.runAccent)
            Toggle("Новая или усиливающаяся боль", isOn: $settings.pain)
                .tint(.runAccent)

            if let warning = engine.warning {
                Text(warning)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Button {
                settings.save()
                generationError = nil
                isGeneratingPlan = true

                Task {
                    defer { isGeneratingPlan = false }
                    do {
                        let generated = try await ai.generatePlan(settings: settings, runs: runs)
                        withAnimation(reduceMotion ? nil : .spring(response: 0.55, dampingFraction: 0.8)) {
                            plan = generated.workouts
                            settings.weeks = generated.weeks
                            settings.save()
                            durationRationale = generated.durationRationale
                            week = 0
                            generation += 1
                        }
                    } catch {
                        generationError = error.localizedDescription
                    }
                }
            } label: {
                HStack {
                    if isGeneratingPlan {
                        ProgressView().tint(.black)
                    }
                    Label(
                        isGeneratingPlan ? "ИИ составляет план…" : (plan.isEmpty ? "Составить мой план" : "Пересоставить план"),
                        systemImage: "sparkles"
                    )
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            .modifier(RunGlassButton(prominent: true))
            .tint(.runAccent)
            .foregroundStyle(.black)
            .disabled(
                isGeneratingPlan ||
                ai.isResponding ||
                tracking ||
                settings.pain ||
                engine.baseline <= 0 ||
                settings.weekdays.count < 2 ||
                settings.weekdays.count > 6
            )
            .changeEffect(.shine(duration: 0.8), value: generation, isEnabled: !reduceMotion)

            if isGeneratingPlan {
                ProgressView(value: ai.planProgress)
                    .tint(.runAccent)
                Text("Vento Coach формирует план блоками и проверяет нагрузку. \(Int(ai.planProgress * 100))%")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 22))
    }

    private var generatedPlan: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Срок определил ИИ: \(settings.weeks) недель")
                    .font(.headline)
                if let durationRationale {
                    Text(durationRationale)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.runAccent.opacity(0.10), in: RoundedRectangle(cornerRadius: 18))

            HStack {
                Button {
                    week = max(0, week - 1)
                } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled(week == 0)

                Spacer()
                Text("Неделя \(week + 1) из \(weekCount)")
                    .font(.headline)
                Spacer()

                Button {
                    week = min(weekCount - 1, week + 1)
                } label: {
                    Image(systemName: "chevron.right")
                }
                .disabled(week >= weekCount - 1)
            }
            .modifier(RunGlassButton())

            Text(String(format: "Объём: %.1f км", weekPlan.reduce(0) { $0 + $1.kilometers }))
                .font(.title2.bold())

            ForEach(weekPlan) { workout in
                VStack(alignment: .leading, spacing: 8) {
                    Text(workout.day.formatted(.dateTime.weekday(.wide).day().month()))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(workout.title)
                        .font(.headline)
                    Text(String(format: "%.1f км", workout.kilometers))
                        .font(.system(size: 32, weight: .heavy, design: .rounded))
                    Text(workout.explanation)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button("Выбрать тренировку") {
                        apply(workout)
                    }
                    .modifier(RunGlassButton())
                    .disabled(tracking)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 20))
            }
        }
    }

    private var modelSetup: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("ИИ-тренер пока не установлен", systemImage: "lock.fill")
                .font(.headline)

            Text("Скачай Vento Coach один раз. После установки анализ пробежек, генерация планов и общение с тренером будут работать непосредственно на iPhone — без обязательного интернета и облачной подписки.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                Image(systemName: "cpu")
                    .font(.title2)
                    .foregroundStyle(Color.runAccent)
                VStack(alignment: .leading, spacing: 3) {
                    Text(ai.modelDisplayName)
                        .font(.headline)
                    Text(ai.modelSizeDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if ai.isDownloading {
                    Text("\(Int(ai.downloadProgress * 100))%")
                        .font(.headline.monospacedDigit())
                }
            }

            if ai.isDownloading {
                ProgressView(value: ai.downloadProgress)
                    .tint(.runAccent)
                Text("Загрузка модели… Не закрывай приложение до завершения.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Button {
                Task { await ai.download() }
            } label: {
                Label(ai.isDownloading ? "Загрузка…" : "Скачать модель ИИ", systemImage: "arrow.down.circle.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .modifier(RunGlassButton(prominent: true))
            .tint(.runAccent)
            .foregroundStyle(.black)
            .disabled(ai.isDownloading)

            if let error = ai.errorMessage {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
        .padding(18)
        .background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 22))
    }
}
