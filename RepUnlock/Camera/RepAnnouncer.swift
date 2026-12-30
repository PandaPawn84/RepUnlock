import AVFoundation

/// Says each rep count out loud, since the phone is usually across the room.
final class RepAnnouncer {
    private let synthesizer = AVSpeechSynthesizer()

    func begin() {
        let audio = AVAudioSession.sharedInstance()
        try? audio.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? audio.setActive(true)
    }

    func end() {
        synthesizer.stopSpeaking(at: .immediate)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func announce(_ count: Int) {
        say("\(count)")
    }

    func say(_ text: String) {
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = 0.55
        synthesizer.speak(utterance)
    }
}
