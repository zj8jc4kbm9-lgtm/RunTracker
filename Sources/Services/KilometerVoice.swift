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

    func announce(kilometer: Int, elapsed: Double) {
        guard UserDefaults.standard.object(forKey: "kilometerVoiceEnabled") as? Bool ?? true else { return }
        guard kilometer > 0 else { return }
        speak("Дистанция: \(kilometer) километров. Время: \(duration(elapsed)). Темп: \(duration(elapsed / Double(kilometer))).")
    }

    func speak(_ text: String, independent: Bool = false) {
        guard independent || (UserDefaults.standard.object(forKey: "kilometerVoiceEnabled") as? Bool ?? true) else { return }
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
