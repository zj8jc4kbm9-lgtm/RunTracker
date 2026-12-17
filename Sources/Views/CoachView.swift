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
    let connected: Bool
    @AppStorage("coachUseOnlinePlan") private var useAI = true
    @State private var planJob: Task<Void, Never>?
    private var onlinePlan: Bool { ai.isReady && connected && useAI }
    let apply: (CoachWorkout) -> Void

    @StateObject private var ai = CoachAIManager()
    @State private var settings = CoachSettings.load()
    @State private var plan: [CoachWorkout] = CoachPersistence.loadPlan()?.workouts ?? []
    @State private var generation = 0
    @State private var week = 0
    @State private var isGeneratingPlan = false
    @State private var generationError: String?
    @State private var durationRationale: String? = CoachPersistence.loadPlan()?.durationRationale
    @State private var selectedSection: CoachSection = .chat
    @State private var chatMessages: [CoachChatMessage] = CoachPersistence.loadChat()
    @State private var consent = false
    @State private var authorizationCode = ""
    @State private var showCoachOptions = false
    @AppStorage("coachMemoryNotes") private var memoryNotes = ""
    @AppStorage("coachPlanNeedsReview") private var planNeedsReview = false
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var engine: CoachEngine { CoachEngine(settings: settings, runs: runs) }

    private var groupedWeeks: [[CoachWorkout]] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: plan) { calendar.dateInterval(of: .weekOfYear, for: $0.day)?.start ?? $0.day }
        return grouped.keys.sorted().map { key in (grouped[key] ?? []).sorted { $0.day < $1.day } }
    }

    private var weekPlan: [CoachWorkout] {
        let groups = groupedWeeks
        guard groups.indices.contains(week) else { return [] }
        return groups[week]
    }

    private var weekCount: Int { max(1, groupedWeeks.count) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    hero

                    sectionPicker
                    if selectedSection == .plan {
                        planSection
                    } else {
                        if !ai.isReady { modelSetup }
                        if ai.isReady || !chatMessages.isEmpty {
                            CoachChatView(
                                ai: ai,
                                runs: runs,
                                settings: settings,
                                plan: plan,
                                planWeeks: plan.isEmpty ? nil : weekCount,
                                planRationale: durationRationale,
                                tracking: tracking,
                                online: ai.isReady && connected,
                                messages: $chatMessages,
                                memoryNotes: memoryNotes
                            )
                        }
                    }
                }
                .padding()
                .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: selectedSection)
            }
            .navigationTitle("ИИ-тренер")
            .toolbar {
                if ai.isReady {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { showCoachOptions = true } label: { Image(systemName: "ellipsis.circle") }
                            .accessibilityLabel("Подключение и память тренера")
                    }
                }
            }
        }
        .task(id: connected) { if connected && ai.isReady { await ai.refreshModels() } }
        .onChange(of: tracking) { _, recording in if recording { planJob?.cancel() } }
        .sheet(isPresented: $showCoachOptions) { coachOptions }
        .onChange(of: runs.count) { _, _ in if !plan.isEmpty { planNeedsReview = true } }
        .onChange(of: chatMessages) { _, value in CoachPersistence.saveChat(value) }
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
                generationError = nil
                if !plan.isEmpty { planNeedsReview = true }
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
                    Label(connected ? "Онлайн" : "Офлайн", systemImage: connected ? "cloud" : "wifi.slash")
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
        .background(Color.runPanel, in: RoundedRectangle(cornerRadius: 28))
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
            preparationSettings.disabled(isGeneratingPlan)
            if isGeneratingPlan {
                Button("Отменить составление плана", role: .cancel) { planJob?.cancel() }
            }

            if let generationError {
                Text(generationError)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
            }

            if !plan.isEmpty {
                if planNeedsReview {
                    Label("Есть новые тренировки или изменились условия. При необходимости обнови план — текущий сохранится до успешной замены.", systemImage: "arrow.triangle.2.circlepath")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                generatedPlan
            } else if !isGeneratingPlan {
                VStack(alignment: .leading, spacing: 8) {
                    Label("План ещё не создан", systemImage: "calendar.badge.plus")
                        .font(.headline)
                    Text("Укажи цель и доступные дни. План можно создать без интернета и сохранить на iPhone.")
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
                if ai.isReady && connected {
                    Toggle("Подобрать стратегию с ИИ", isOn: $useAI)
                        .tint(.runAccent)
                }
                Text(onlinePlan ? "Параметры и сводка пробежек отправятся в OpenRouter. Если сервис недоступен, iPhone рассчитает базовый план." : "Расчёт на iPhone без отправки данных. Подключение к ИИ не требуется.")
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
                Text("Без даты срок зависит от цели и текущего объёма.")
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

                let requestedSettings = settings
                let requestOnline = onlinePlan
                planJob = Task {
                    defer { isGeneratingPlan = false; planJob = nil }
                    do {
                        let generated = try await ai.generatePlan(settings: requestedSettings, runs: runs, previousPlan: plan, memoryNotes: memoryNotes, useOnline: requestOnline)
                        try Task.checkCancellation()
                        guard settings == requestedSettings, !tracking else { return }
                        CoachPersistence.savePlan(generated)
                        withAnimation(reduceMotion ? nil : .spring(response: 0.55, dampingFraction: 0.8)) {
                            plan = generated.workouts
                            planNeedsReview = false
                            settings.weeks = generated.weeks
                            settings.save()
                            durationRationale = generated.durationRationale
                            week = 0
                            generation += 1
                        }
                    } catch is CancellationError {
                        return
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
                        isGeneratingPlan ? "Составляем план…" : (plan.isEmpty ? "Составить мой план" : "Обновить план"),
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
                Text("Подбираем стратегию. Ожидание ответа ИИ ограничено двумя попытками по 25 секунд.")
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
                Text("Недель в плане — \(weekCount)")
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
                    .disabled(tracking || settings.pain || workout.day < Calendar.current.startOfDay(for: Date()))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 20))
            }
        }
    }

    private var modelSetup: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Подключить ИИ-тренера", systemImage: "sparkles").font(.headline)
            Text("RunTracker использует бесплатные онлайн-модели через OpenRouter. Войди в свой аккаунт или создай бесплатный — подписка RunTracker и загрузка нейросети не нужны.")
                .font(.subheadline)
            Label("Требуется интернет", systemImage: "wifi")
            Label("Только бесплатные модели; доступность и лимиты зависят от OpenRouter", systemImage: "checkmark.circle")
            Label("GPS и запись тренировок работают отдельно, без интернета", systemImage: "location")
            Text("При запросах к тренеру сообщения, сводка пробежек (дата, расстояние, время, темп), цель, план и сведения, которые ты сам укажешь, передаются OpenRouter и выбранному поставщику ИИ. GPS-координаты маршрутов не отправляются. Политики хранения данных зависят от сервиса.")
                .font(.caption).foregroundStyle(.secondary)
            Link("Политика конфиденциальности OpenRouter", destination: URL(string: "https://openrouter.ai/privacy")!)
                .font(.caption)
            Toggle("Согласен на передачу данных для работы тренера", isOn: $consent)
                .font(.subheadline)
                .tint(.runAccent)
            Button {
                if let url = ai.beginAuthorization() { openURL(url) }
            } label: {
                Label(ai.authorizationPending ? "Начать вход заново" : "Подключить через OpenRouter", systemImage: "arrow.up.right.square")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
            }
            .modifier(RunGlassButton(prominent: true))
            .tint(.runAccent).foregroundStyle(.black)
            .disabled(!consent || ai.isConnecting)
            if ai.authorizationPending {
                Text("После входа и подтверждения доступа OpenRouter покажет одноразовый код. Скопируй его сюда (это не API-ключ). Код действует 10 минут.")
                    .font(.caption).foregroundStyle(.secondary)
                TextField("Одноразовый код", text: $authorizationCode)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder)
                Button(ai.isConnecting ? "Подключение…" : "Подтвердить код") {
                    Task { await ai.connect(code: authorizationCode); if ai.isReady { authorizationCode = "" } }
                }.buttonStyle(.borderedProminent).tint(.runAccent).foregroundStyle(.black)
                    .disabled(!consent || ai.isConnecting || authorizationCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let error = ai.errorMessage { Text(error).font(.footnote).foregroundStyle(.red) }
        }
        .padding(18)
        .background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 22))
    }

    private var coachOptions: some View {
        NavigationStack {
            Form {
                Section("Подключение") {
                    Picker("Бесплатная модель", selection: Binding(get: { ai.selectedModel }, set: { ai.selectModel($0) })) {
                        ForEach(ai.models) { model in Text(model.name).tag(model.id) }
                    }.disabled(ai.isResponding || ai.isGeneratingPlan)
                    Button("Обновить список моделей") { Task { await ai.refreshModels() } }
                    Link("Условия и лимиты OpenRouter", destination: URL(string: "https://openrouter.ai/pricing")!)
                    Button("Отключить аккаунт", role: .destructive) {
                        ai.disconnect()
                        consent = false
                        showCoachOptions = false
                    }.disabled(ai.isResponding || ai.isGeneratingPlan)
                    Text("Отключение удаляет ключ с устройства. При необходимости отозвать его можно в аккаунте OpenRouter. История чата и план остаются на iPhone.")
                        .font(.caption)
                    if let error = ai.errorMessage { Text(error).foregroundStyle(.red).font(.caption) }
                }
                Section("Память тренера") {
                    Text("Укажи важные цели, опыт, привычки и ограничения. Эти заметки сохраняются на iPhone и передаются модели при запросах. Их можно исправить или удалить в любое время.")
                        .font(.caption)
                    TextEditor(text: $memoryNotes).frame(minHeight: 140)
                    Button("Очистить заметки", role: .destructive) { memoryNotes = "" }
                }
            }
            .navigationTitle("ИИ-тренер").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { showCoachOptions = false } } }
        }
    }
}
