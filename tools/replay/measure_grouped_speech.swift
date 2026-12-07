import AVFoundation
import Foundation

private struct Comparison {
    let feet: Double
    let before: Int
    let after: Int
    let newFeet: Double?
}

private func inputMeters(_ feet: Double) -> Double {
    if feet == 1320 { return 400 }
    if feet == 2640 { return 800 }
    return (feet - 0.001) / 3.28084
}

private func render(_ text: String, voice: AVSpeechSynthesisVoice) -> Double? {
    let synth = AVSpeechSynthesizer()
    let utterance = AVSpeechUtterance(string: text)
    utterance.voice = voice
    utterance.rate = AVSpeechUtteranceDefaultSpeechRate
    utterance.preUtteranceDelay = 0
    utterance.postUtteranceDelay = 0
    let lock = NSLock()
    var duration = 0.0
    var done = false
    synth.write(utterance) { buffer in
        guard let pcm = buffer as? AVAudioPCMBuffer else { return }
        lock.lock()
        defer { lock.unlock() }
        if pcm.frameLength == 0 {
            done = true
        } else {
            duration += Double(pcm.frameLength) / pcm.format.sampleRate
        }
    }
    let deadline = Date().addingTimeInterval(15)
    while Date() < deadline {
        lock.lock()
        let complete = done
        let seconds = duration
        lock.unlock()
        if complete { return seconds > 0 ? seconds : nil }
        RunLoop.current.run(until: Date().addingTimeInterval(0.01))
    }
    _ = synth.stopSpeaking(at: .immediate)
    return nil
}

@main
enum SpeechTiming {
    static func main() {
        let comparisons: [Comparison] = [
            .init(feet: 550, before: 8, after: 8, newFeet: 750),
            .init(feet: 550, before: 8, after: 8, newFeet: 800),
            .init(feet: 950, before: 17, after: 15, newFeet: nil),
            .init(feet: 2640, before: 11, after: 10, newFeet: nil),
            .init(feet: 2640, before: 15, after: 14, newFeet: nil),
            .init(feet: 2640, before: 18, after: 13, newFeet: nil),
            .init(feet: 1320, before: 11, after: 7, newFeet: nil),
        ]
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { voice in
            SpeechVoicePicker.best(
                from: [voice], languageCode: voice.language,
                quality: { $0.quality }, language: { $0.language },
                identifier: { $0.identifier }, novelty: { $0.voiceTraits.contains(.isNoveltyVoice) }
            ) != nil && ["en", "es"].contains(String(voice.language.prefix(2)))
        }.sorted { $0.identifier < $1.identifier }
        print("voice\tlocale\toriginal\trewrite\toriginal_s\trewrite_s\tdelta_s")
        for voice in voices {
            let copy = SpokenCopy(language: .resolve(voice.language), speedUnits: .imperial,
                                  distanceUnits: .imperial, locale: Locale(identifier: voice.language))
            for c in comparisons {
                let original = copy.groupedWarning(limitMPH: c.before, endMeters: inputMeters(c.feet))
                let rewrite = copy.groupedWarning(limitMPH: c.after, endMeters: inputMeters(c.newFeet ?? c.feet))
                let old = render(original, voice: voice)
                let new = render(rewrite, voice: voice)
                let values = [old, new, old.flatMap { before in new.map { $0 - before } }]
                    .map { $0.map { String(format: "%.6f", $0) } ?? "unavailable" }
                print(([voice.identifier, voice.language, original, rewrite] + values).joined(separator: "\t"))
                fflush(stdout)
            }
        }
    }
}
