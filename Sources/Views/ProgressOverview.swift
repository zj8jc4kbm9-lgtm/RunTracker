import SwiftUI

struct ProgressOverview: View {
    let latest: RunRecord
    let history: [RunRecord]
    let network: NetworkMonitor
    @State private var analysis: RunAnalysis?
    @AppStorage("runMiles") private var miles = false

    var body: some View {
        let units = RunUnits(miles: miles)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Последняя пробежка").font(.headline)
                Spacer()
                Text(latest.startedAt, style: .date).font(.caption).foregroundStyle(.secondary)
            }
            Text(units.distance(latest.distanceMeters) + "  ·  " + ContentView.timeString(latest.duration))
                .font(.title2.bold().monospacedDigit()).minimumScaleFactor(0.75)
            if let analysis {
                Text(analysis.observation).font(.subheadline)
                NavigationLink {
                    ProgressReport(analysis: analysis, latest: latest, history: history, network: network)
                } label: {
                    HStack { Text("Разбор и динамика"); Spacer(); Image(systemName: "chevron.right") }
                        .font(.subheadline.weight(.semibold)).frame(minHeight: 40)
                }
            }
        }
        .padding(16).background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 20))
        .task(id: latest.id) {
            analysis = nil
            let value = await Task.detached { [latest] in RunAnalysis(latest) }.value
            if !Task.isCancelled { analysis = value }
        }
    }
}

private struct ProgressReport: View {
    let analysis: RunAnalysis
    let latest: RunRecord
    @State private var memory: RunMemory?
    let history: [RunRecord]
    let network: NetworkMonitor
    @State private var now = Date()
    var body: some View {
        let periods = ProgressPeriod.periods(history, now: now)
        let current = periods[0], previous = periods[1]
        let facts = "Последняя пробежка. " + analysis.facts + "\nПоследние 30 дней: " + current.facts +
            "\nПредыдущие 30 дней в истории: " + previous.facts
        List {
            Section("Последняя пробежка") {
                Text(analysis.observation)
                if let pace = RunUnits.current.pace(analysis.pace) {
                    LabeledContent("Средний темп", value: ContentView.paceString(pace) + " /" + RunUnits.current.label)
                }
                if let fastest = analysis.splits.min(), let slowest = analysis.splits.max(), analysis.splits.count >= 2 {
                    LabeledContent("Лучший полный км", value: ContentView.timeString(fastest))
                    LabeledContent("Разброс по километрам", value: "\(Int((slowest - fastest).rounded())) с")
                }
            }
            if let memory { MemorySummary(memory: memory) }
            Section("Последние 30 дней") {
                periodRows(current)
                if previous.count > 0 {
                    let change = current.meters - previous.meters
                    Text("Изменение дистанции за 30 дней: " + (change < 0 ? "−" : "+") + RunUnits.current.distance(abs(change)))
                        .font(.subheadline.weight(.semibold))
                }
            }
            if previous.count > 0 {
                Section("Предыдущие 30 дней") { periodRows(previous) }
            }
            Section { AnalysisLink(facts: facts, network: network) }
        }.navigationTitle("Разбор и динамика").navigationBarTitleDisplayMode(.inline)
        .task(id: [latest.id] + history.map(\.id)) {
            memory = nil
            let job = Task.detached(priority: .userInitiated) { [latest, history] in
                RunMemory.analyze(latest, history: history)
            }
            let result = await withTaskCancellationHandler(operation: { await job.value }, onCancel: { job.cancel() })
            if !Task.isCancelled { memory = result }
        }
    }
    @ViewBuilder private func periodRows(_ value: ProgressPeriod) -> some View {
        LabeledContent("Пробежки", value: "\(value.count)")
        LabeledContent("Дни с пробежками", value: "\(value.days.count)")
        LabeledContent("Дистанция", value: RunUnits.current.distance(value.meters))
        LabeledContent("Время", value: ContentView.timeString(value.seconds))
    }
}

struct RunComparison: View {
    let runs: [RunRecord]
    let network: NetworkMonitor
    @State private var first: UUID?
    @State private var second: UUID?
    private func picker(_ title: String, _ selection: Binding<UUID?>, excluding other: UUID) -> some View {
        Picker(title, selection: selection) {
            ForEach(runs.filter { $0.id != other }) { run in
                Text(run.startedAt.formatted(date: .abbreviated, time: .shortened) + " · " +
                     RunUnits.current.distance(run.distanceMeters)).tag(Optional(run.id))
            }
        }.pickerStyle(.navigationLink)
    }
    var body: some View {
        List {
            if let a = runs.first(where: { $0.id == first }), let b = runs.first(where: { $0.id == second }) {
                Section {
                    picker("А", $first, excluding: b.id)
                    picker("Б", $second, excluding: a.id)
                    Button("Поменять местами") { first = b.id; second = a.id }
                }
                ComparisonRows(a: RunAnalysis(a), b: RunAnalysis(b), network: network)
            }
        }.navigationTitle("Сравнение")
        .task(id: runs.map(\.id)) {
            if !runs.contains(where: { $0.id == second }) { second = runs.first?.id }
            if first == second || !runs.contains(where: { $0.id == first }) {
                first = runs.first(where: { $0.id != second })?.id
            }
        }
    }
}

private struct ComparisonRows: View {
    let a: RunAnalysis
    let b: RunAnalysis
    let network: NetworkMonitor
    private var units: RunUnits { .current }
    private var difference: String {
        guard a.continuous, b.continuous, let before = units.pace(a.pace), let after = units.pace(b.pace) else {
            return "Для сравнения темпа нужны две непрерывные записи от 100 м."
        }
        let delta = Int((after - before).rounded())
        if delta == 0 { return "Средний темп совпадает с точностью до секунды." }
        return "В пробежке Б средний темп на \(abs(delta)) с/\(units.label) " + (delta < 0 ? "быстрее." : "медленнее.")
    }
    var body: some View {
        Section {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 14) {
                GridRow { Text("Показатель"); Text("А"); Text("Б") }.font(.caption.bold())
                row("Дистанция", units.distance(a.meters), units.distance(b.meters))
                row("Время", ContentView.timeString(a.seconds), ContentView.timeString(b.seconds))
                row("Темп /\(units.label)", ContentView.paceString(units.pace(a.pace)), ContentView.paceString(units.pace(b.pace)))
                if let x = a.splits.min(), let y = b.splits.min() {
                    row("Лучший км", ContentView.timeString(x), ContentView.timeString(y))
                }
            }.font(.subheadline.monospacedDigit()).minimumScaleFactor(0.75)
            Text(difference)
        } footer: { Text("Маршрут и условия могут различаться.") }
        Section { AnalysisLink(facts: "Пробежка А: \(a.facts)\nПробежка Б: \(b.facts)\n\(difference)", network: network) }
    }
    private func row(_ title: String, _ x: String, _ y: String) -> some View {
        GridRow { Text(title).foregroundStyle(.secondary); Text(x); Text(y) }
    }
}

private struct AnalysisLink: View {
    let facts: String
    let network: NetworkMonitor
    var body: some View {
        NavigationLink {
            OnlineAnalysis(facts: facts, network: network).id(facts)
        } label: { Label("Углублённый ИИ-разбор", systemImage: "sparkles") }
    }
}

private struct OnlineAnalysis: View {
    let facts: String
    @ObservedObject var network: NetworkMonitor
    @StateObject private var ai = CoachAIManager()
    @Environment(\.openURL) private var openURL
    @State private var code = ""
    @State private var answer = ""
    @State private var failed = false
    @State private var question = "Какие выводы можно сделать?"
    @State private var request: UUID?
    var body: some View {
        Form {
            Section {
                Picker("Вопрос", selection: $question) {
                    ForEach(["Какие выводы можно сделать?", "Как менялся темп?", "На что обратить внимание в следующий раз?"], id: \.self) {
                        Text($0).tag($0)
                    }
                }.disabled(request != nil)
                DisclosureGroup("Что будет отправлено") { Text(facts).font(.footnote) }
            } footer: {
                Text("По кнопке отправим вопрос и сводку в OpenRouter и провайдеру модели. Без дат, координат, имени и истории чата.")
            }
            if !network.isConnected {
                Text("Для ИИ нужен интернет. Обычный разбор доступен офлайн.")
            } else if !ai.isReady {
                Section {
                    Button("Подключить OpenRouter") {
                        if let url = ai.beginAuthorization() { openURL(url) }
                    }.disabled(ai.isConnecting)
                    if ai.authorizationPending {
                        SecureField("Одноразовый код OpenRouter", text: $code)
                        Button("Подтвердить код") {
                            Task { await ai.connect(code: code); code = "" }
                        }.disabled(ai.isConnecting || code.isEmpty)
                    }
                    if let error = ai.errorMessage { Text(error).font(.footnote) }
                    Link("Конфиденциальность OpenRouter", destination: URL(string: "https://openrouter.ai/privacy")!)
                } header: { Text("Подключение") }
            } else {
                Section {
                    if request != nil { ProgressView("Готовим разбор…") }
                    else {
                        Button("Отправить сводку и получить разбор") {
                            answer = ""; failed = false; request = UUID()
                        }
                    }
                    if failed { Text("Модель не ответила. Попробуй позже. Локальная статистика сохранена.") }
                }
            }
            if !answer.isEmpty {
                Section {
                    Text(verbatim: answer).textSelection(.enabled)
                } header: { Text("Выводы ИИ") } footer: { Text("Модель может ошибаться. Сверяй выводы с цифрами.") }
            }
            if ai.isReady {
                Section {
                    LabeledContent("Модель", value: ai.modelDisplayName)
                    Button("Отключить OpenRouter", role: .destructive) { ai.disconnect(); answer = "" }
                        .disabled(request != nil)
                }
            }
        }
        .navigationTitle("ИИ-разбор").navigationBarTitleDisplayMode(.inline)
        .onChange(of: question) { _, _ in answer = ""; failed = false }
        .task(id: request) {
            guard let request else { return }
            defer { if self.request == request { self.request = nil } }
            do { answer = try await ai.analyze(facts: facts, question: question) }
            catch { failed = !Task.isCancelled }
        }
    }
}

// Reuse the report's text rows. No map, extra tab or cloud request.
private struct MemorySummary: View {
    let memory: RunMemory
    private var units: RunUnits { .current }
    private func interval(_ section: RunMemory.Section) -> String {
        String(format: "%.2f–%.2f %@", section.start / units.meters, section.end / units.meters, units.label)
    }

    private func movement(_ seconds: Double) -> String {
        if abs(seconds) < 2 { return "ровно" }
        return (seconds > 0 ? "быстрее" : "медленнее") + " на \(Int(abs(seconds).rounded())) с"
    }

    var body: some View {
        Section {
            LabeledContent("Прошлых пробежек", value: "\(memory.matches)")
            let usable = memory.sections.filter { $0.gain != nil }
            LabeledContent("Сравнено участков", value: "\(usable.count) из \(memory.sections.count)")
            if let seconds = memory.theoreticalSeconds {
                LabeledContent("Сумма лучших участков", value: ContentView.timeString(seconds.rounded()))
            }
            if let gain = usable.max(by: { ($0.gain ?? 0) < ($1.gain ?? 0) }),
               let delta = gain.gain, delta >= 2 {
                Text("\(interval(gain)) · быстрее на \(Int(delta.rounded())) с")
            }
            if let loss = usable.min(by: { ($0.gain ?? 0) < ($1.gain ?? 0) }),
               let delta = loss.gain, delta <= -2 {
                Text("\(interval(loss)) · медленнее на \(Int(abs(delta).rounded())) с")
            }
            let weakCount = memory.sections.filter(\.recurringWeakGPS).count
            if weakCount > 0 {
                Label("Участков с повторными сбоями GPS: \(weakCount)", systemImage: "location.slash")
                    .font(.subheadline)
            }
            DisclosureGroup("Все участки") {
                ForEach(memory.sections.indices, id: \.self) { i in
                    let part = memory.sections[i]
                    VStack(alignment: .leading, spacing: 4) {
                        LabeledContent(interval(part), value: part.seconds.map { ContentView.timeString($0.rounded()) } ?? "Пропуск")
                        if let usual = part.usual {
                            Text("Ранее: \(ContentView.timeString(usual.rounded())) · пробежек: \(part.priorCount)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if let change = part.change, abs(change) >= 2 {
                            Text("К предыдущему участку: \(movement(change))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if let trend = part.usualChange, abs(trend) >= 2 {
                            Text("Обычно здесь \(movement(trend))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if part.recurringWeakGPS {
                            Label("Слабый GPS: \(part.weakCount) из \(memory.matches + 1)", systemImage: "location.slash")
                                .font(.caption)
                        }
                    }
                }
            }
        } header: {
            Text("Память маршрута")
        } footer: {
            Text("Сравнение с медианой прошлых пробежек в том же направлении. Участки с паузой или ненадёжным GPS исключены. Сумма лучших времён — ориентир, а не рекорд.")
        }
    }
}
