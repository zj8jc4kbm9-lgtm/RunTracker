import SwiftUI

@MainActor
struct VoiceSettingsView: View {
    @AppStorage("kilometerVoiceEnabled") private var voiceEnabled = true
    @AppStorage("distanceVoiceIntervalMeters") private var distanceIntervalMeters = 1_000
    @AppStorage("intervalStageVoiceEnabled") private var intervalStageVoiceEnabled = true
    @AppStorage("intervalCompletionVoiceEnabled") private var intervalCompletionVoiceEnabled = true
    @AppStorage("paceVoiceEnabled") private var paceVoiceEnabled = true
    @AppStorage("paceVoiceIntervalSeconds") private var paceVoiceIntervalSeconds = 60

    @Environment(\.dismiss) private var dismiss
    @State private var previewVoice = KilometerVoice()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Голосовые уведомления", isOn: $voiceEnabled)
                } footer: {
                    Text("Главный переключатель отключает всю голосовую озвучку во время пробежки.")
                }

                Section("Прогресс пробежки") {
                    Picker("Озвучивать каждые", selection: $distanceIntervalMeters) {
                        Text("Выключено").tag(0)
                        Text("500 м").tag(500)
                        Text("1 км").tag(1_000)
                        Text("2 км").tag(2_000)
                        Text("5 км").tag(5_000)
                    }
                } footer: {
                    Text("На каждом рубеже приложение сообщит пройденную дистанцию, время и средний темп.")
                }

                Section("Интервальная тренировка") {
                    Toggle("Начало каждого этапа", isOn: $intervalStageVoiceEnabled)
                    Toggle("Завершение тренировки", isOn: $intervalCompletionVoiceEnabled)
                }

                Section("Целевой темп") {
                    Toggle("Голосовые предупреждения", isOn: $paceVoiceEnabled)
                    Picker("Повторять", selection: $paceVoiceIntervalSeconds) {
                        Text("30 секунд").tag(30)
                        Text("1 минута").tag(60)
                        Text("2 минуты").tag(120)
                        Text("5 минут").tag(300)
                    }
                    .disabled(!paceVoiceEnabled)
                } footer: {
                    Text("Предупреждения произносятся, если текущий темп заметно отличается от заданного.")
                }

                Section {
                    Button {
                        previewVoice.preview()
                    } label: {
                        Label("Проверить голос", systemImage: "speaker.wave.2.fill")
                    }
                    .disabled(!voiceEnabled)
                }
            }
            .navigationTitle("Голосовые уведомления")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
