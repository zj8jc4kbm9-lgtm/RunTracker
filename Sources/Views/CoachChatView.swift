import SwiftUI

struct CoachChatMessage: Identifiable, Codable, Equatable {
    enum Role: String, Codable {
        case user
        case assistant
    }

    var id = UUID()
    let role: Role
    var text: String
}

struct CoachChatView: View {
    @ObservedObject var ai: CoachAIManager
    let runs: [RunRecord]
    let settings: CoachSettings
    let plan: [CoachWorkout]
    let planWeeks: Int?
    let planRationale: String?
    let tracking: Bool
    let online: Bool
    @State private var confirmClear = false
    @Binding var messages: [CoachChatMessage]
    let memoryNotes: String
    @State private var streamedText = ""

    @State private var question = ""
    @State private var busy = false
    @State private var error: String?
    @State private var job: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Диалог с тренером")
                        .font(.headline)
                    Text(online ? "Онлайн · бесплатная модель" : "История на iPhone · чат без связи")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if !messages.isEmpty {
                    Button("Очистить") { confirmClear = true }
                        .font(.caption.weight(.medium))
                        .disabled(busy)
                        .confirmationDialog("Удалить историю чата?", isPresented: $confirmClear, titleVisibility: .visible) {
                            Button("Удалить", role: .destructive) {
                                messages.removeAll()
                                error = nil
                            }
                            Button("Отмена", role: .cancel) {}
                        }
                }
            }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if messages.isEmpty {
                            welcomeMessage
                                .id("welcome")
                        }

                        ForEach(messages) { message in
                            messageBubble(message)
                                .id(message.id)
                        }

                        if busy {
                            if streamedText.isEmpty {
                                typingIndicator.id("typing")
                            } else {
                                messageBubble(CoachChatMessage(role: .assistant, text: streamedText)).id("typing")
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .frame(minHeight: 190, maxHeight: 420)
                .onChange(of: messages.count) { _, _ in
                    if let last = messages.last {
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }
                .onChange(of: streamedText) { _, _ in proxy.scrollTo("typing", anchor: .bottom) }
                .onChange(of: busy) { _, value in
                    if value {
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo("typing", anchor: .bottom)
                        }
                    }
                }
            }

            if !busy && !runs.isEmpty {
                suggestionButton("Разобрать последнюю пробежку", prompt: "Разбери мою последнюю завершённую пробежку по имеющимся данным, сопоставь её с предыдущими и предложи разумное восстановление. Не выдумывай показатели, которых нет.")
            }

            if messages.isEmpty && !busy {
                VStack(alignment: .leading, spacing: 8) {
                    Text("С чего начнём?")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    suggestionButton("Оцени мою текущую беговую форму", prompt: "Оцени мою текущую беговую форму по истории последних пробежек. Объясни, на какие данные опираешься и чего пока не хватает.")
                    suggestionButton("Как распределить нагрузку?", prompt: "Посмотри на мою историю пробежек и объясни, как разумно распределять нагрузку и восстановление.")
                    suggestionButton("Разбери мой план", prompt: "Разбери мой текущий тренировочный план. Объясни логику распределения тренировок и укажи, на что обратить внимание.")
                        .disabled(plan.isEmpty)
                }
            }

            if let error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack(alignment: .bottom, spacing: 10) {
                TextField("Напиши тренеру…", text: $question, axis: .vertical)
                    .lineLimit(1...4)
                    .textFieldStyle(.roundedBorder)
                    .disabled(!online || busy || tracking || ai.isGeneratingPlan)
                    .onSubmit { send() }

                Button {
                    send()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.black)
                        .frame(width: 42, height: 42)
                        .background(Color.runAccent, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(
                    !online || busy ||
                    tracking ||
                    ai.isGeneratingPlan ||
                    question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                )
                .accessibilityLabel("Отправить сообщение")
            }

            if tracking || ai.isGeneratingPlan {
                Text(tracking ? "Чат временно недоступен во время записи тренировки." : "Тренер занят составлением плана.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text("Тренер учитывает контекст диалога и данные пробежек. ИИ может ошибаться, не ставит диагнозы и не заменяет медицинскую оценку.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 22))
        .onChange(of: tracking) { _, value in
            if value { job?.cancel() }
        }
        .onDisappear {
            job?.cancel()
        }
    }

    private var welcomeMessage: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "sparkles")
                .foregroundStyle(Color.runAccent)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 7) {
                Text("Привет! Я RunTracker Coach.")
                    .font(.subheadline.weight(.semibold))
                Text("Можем обсудить твои пробежки, темп, восстановление, нагрузку или подготовку к конкретной дистанции. Я буду учитывать доступную историю тренировок и контекст нашего разговора, а не отвечать на каждый вопрос отдельно от предыдущих.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 18))
    }

    private var typingIndicator: some View {
        HStack(spacing: 9) {
            ProgressView()
                .tint(Color.runAccent)
            Text("Тренер обдумывает ответ…")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
    }

    private func messageBubble(_ message: CoachChatMessage) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            if message.role == .assistant {
                Image(systemName: "sparkles")
                    .font(.caption)
                    .foregroundStyle(Color.runAccent)
                    .padding(.bottom, 8)

                Text(.init(message.text))
                    .font(.body)
                    .textSelection(.enabled)
                    .padding(13)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))

                Spacer(minLength: 24)
            } else {
                Spacer(minLength: 24)

                Text(message.text)
                    .font(.body)
                    .textSelection(.enabled)
                    .padding(13)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.runAccent.opacity(0.18), in: RoundedRectangle(cornerRadius: 18))
            }
        }
    }

    private func suggestionButton(_ title: String, prompt: String) -> some View {
        Button {
            send(prompt)
        } label: {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.semibold))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .disabled(!online || busy || tracking || ai.isGeneratingPlan)
    }

    private func send(_ suppliedText: String? = nil) {
        guard online, !busy, !tracking, !ai.isGeneratingPlan else { return }

        let rawQuestion = suppliedText ?? question
        let query = String(rawQuestion.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1000))
        guard !query.isEmpty else { return }

        let history = messages.suffix(24).map { CoachOnlineMessage(role: $0.role.rawValue, content: String($0.text.prefix(6000))) }
        question = ""
        error = nil
        streamedText = ""
        let pending = CoachChatMessage(role: .user, text: query)
        messages.append(pending)
        busy = true

        let engine = CoachEngine(settings: settings, runs: runs)
        let durationContext: String
        if let planWeeks {
            durationContext = "Срок подготовки: \(planWeeks) недель. Обоснование: \(planRationale ?? "не указано")."
        } else if let raceDate = settings.raceDate {
            durationContext = "Дата целевого старта: \(raceDate.formatted(date: .numeric, time: .omitted)). План ещё не сгенерирован."
        } else {
            durationContext = "Срок подготовки ещё не рассчитан; ИИ должен определить его по истории и цели."
        }

        let recent = runs.sorted { $0.startedAt > $1.startedAt }.prefix(8).map { run in
            let pace = run.distanceKilometers > 0 ? run.duration / 60 / run.distanceKilometers : 0
            return "\(run.startedAt.formatted(date: .abbreviated, time: .omitted)): \(String(format: "%.1f км, %.0f мин, средний темп %.1f мин/км", run.distanceKilometers, run.duration / 60, pace))"
        }.joined(separator: "\n")

        let upcomingPlan = plan.filter { $0.day >= Calendar.current.startOfDay(for: Date()) }.prefix(12).map { workout in
            "\(workout.day.formatted(date: .abbreviated, time: .omitted)): \(workout.title), \(String(format: "%.1f км", workout.kilometers)) — \(workout.explanation)"
        }.joined(separator: "\n")

        let prompt = """
        Актуальный контекст спортсмена в RunTracker:
        Целевая дистанция: \(settings.distance) км.
        \(durationContext)
        Текущая недельная база (история за 28 дней или ручная оценка): \(String(format: "%.1f", engine.baseline)) км.
        Самая длинная пробежка за последние 28 дней: \(String(format: "%.1f", engine.longest)) км.
        Доступные дни для тренировок: \(settings.weekdays.sorted()) (1 — воскресенье, 2 — понедельник и далее).
        Повышенная усталость: \(settings.tired).
        Новая или усиливающаяся боль: \(settings.pain).
        Долговременные заметки, указанные спортсменом: \(String(memoryNotes.prefix(3000)))
        Последние пробежки:
        \(recent.isEmpty ? "Нет сохранённых пробежек." : recent)
        Ближайшие тренировки из плана:
        \(upcomingPlan.isEmpty ? "План пока не создан." : upcomingPlan)

        Новое сообщение пользователя:
        \(query)

        Ответь на новое сообщение с учётом предыдущего диалога. Не пересказывай весь контекст без необходимости.
        """

        job = Task { @MainActor in
            defer {
                busy = false
                streamedText = ""
                job = nil
            }

            do {
                let response = try await ai.respond(to: prompt, history: Array(history)) { text in
                    streamedText = text
                }
                try Task.checkCancellation()
                messages.append(CoachChatMessage(role: .assistant, text: response))
            } catch {
                messages.removeAll { $0.id == pending.id }
                question = query
                self.error = Task.isCancelled ? nil : error.localizedDescription
            }
        }
    }
}
