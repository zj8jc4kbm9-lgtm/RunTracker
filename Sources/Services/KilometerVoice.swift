import AVFoundation
import Foundation

@MainActor
final class KilometerVoice: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var audioActive = false

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    private func duration(_ seconds: Double) -> String {
        let formatter = DateComponentsFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "ru_RU")
        formatter.calendar = calendar
        formatter.allowedUnits = seconds >= 3600 ? [.hour, .minute, .second] : [.minute, .second]
        formatter.unitsStyle = .full
        formatter.zeroFormattingBehavior = .dropAll
        return formatter.string(from: max(1, seconds.rounded())) ?? "0 секунд"
    }

    func announce(distanceKilometers: Double, elapsed: Double) {
        guard UserDefaults.standard.object(forKey: "kilometerVoiceEnabled") as? Bool ?? true else { return }
        guard distanceKilometers > 0 else { return }

        let roundedDistance = distanceKilometers.rounded()
        let distanceDescription: String
        if abs(distanceKilometers - roundedDistance) < 0.001 {
            let value = Int(roundedDistance)
            let lastTwoDigits = value % 100
            let lastDigit = value % 10
            let unit: String
            if (11...14).contains(lastTwoDigits) {
                unit = "километров"
            } else if (2...4).contains(lastDigit) {
                unit = "километра"
            } else if lastDigit == 1 {
                unit = "километр"
            } else {
                unit = "километров"
            }
            distanceDescription = "\(value) \(unit)"
        } else {
            let formatter = NumberFormatter()
            formatter.locale = Locale(identifier: "ru_RU")
            formatter.maximumFractionDigits = 1
            formatter.minimumFractionDigits = 0
            let value = formatter.string(from: NSNumber(value: distanceKilometers)) ?? String(format: "%.1f", distanceKilometers)
            distanceDescription = "\(value) километра"
        }

        speak("Дистанция: \(distanceDescription). Время: \(duration(elapsed)). Темп: \(duration(elapsed / distanceKilometers)).")
    }

    func preview() {
        speak("Проверка голосовых уведомлений. Голос работает.")
    }

    func speak(_ text: String) {
        guard UserDefaults.standard.object(forKey: "kilometerVoiceEnabled") as? Bool ?? true else { return }
        let utterance = AVSpeechUtterance(string: text)
        let russian = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("ru") }
        utterance.voice = russian.first { $0.gender == .male && $0.quality == .premium }
            ?? russian.first { $0.gender == .male && $0.quality == .enhanced }
            ?? russian.first { $0.gender == .male }
            ?? AVSpeechSynthesisVoice(language: "ru-RU")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
            try AVAudioSession.sharedInstance().setActive(true)
            audioActive = true
        } catch { }
        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        releaseAudio()
    }

    private func releaseAudio() {
        guard audioActive, !synthesizer.isSpeaking else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        audioActive = false
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in self?.releaseAudio() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in self?.releaseAudio() }
    }
}
