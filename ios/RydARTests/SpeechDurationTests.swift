import AVFoundation
import XCTest
@testable import RydAR

/// Renders warning lines to memory with AVSpeechSynthesizer.write (no playback, no audio session) and reports
/// spoken length and time to the first buffer for the v2 text and the v3 spoken text, with the voice SpeechPrompt
/// would choose on this machine. Numbers are from whatever voices this simulator has; they are not iPhone numbers.
final class SpeechDurationTests: XCTestCase {
    private struct Rendered { var seconds: Double; var firstBuffer: Double; var buffers: Int }

    private func render(_ text: String, voice: AVSpeechSynthesisVoice?) -> Rendered? {
        let synthesizer = AVSpeechSynthesizer()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = SpeechPrompt.speechRate
        let done = expectation(description: text)
        var frames = 0.0
        var rate = 0.0
        var first: Double?
        var buffers = 0
        var finished = false
        let start = Date()
        synthesizer.write(utterance) { buffer in
            guard let pcm = buffer as? AVAudioPCMBuffer else { return }
            if pcm.frameLength == 0 {
                if !finished { finished = true; done.fulfill() }
                return
            }
            if first == nil { first = Date().timeIntervalSince(start) }
            buffers += 1
            frames += Double(pcm.frameLength)
            rate = pcm.format.sampleRate
        }
        let result = XCTWaiter.wait(for: [done], timeout: 20)
        guard result == .completed, rate > 0, let first else { return nil }
        return Rendered(seconds: frames / rate, firstBuffer: first, buffers: buffers)
    }

    func testSpokenLengthOfV2TextAgainstFullUnitWords() throws {
        let lines = [
            "Slow to 25 mph for the curve ahead.",
            "Slow to 13 mph for the curve ahead.",
            "Curves ahead for the next 550 feet, keep it under 17 mph.",
            "Curves ahead for the next half mile, keep it under 11 mph.",
            "Slow to 40 km/h for the curve ahead.",
        ]
        let voice = SpeechPrompt.resolvedVoice(languageCode: "en-US")
        print("RYDAR-SPEECH-VOICE \(voice?.identifier ?? "nil") \(voice?.language ?? "") quality=\(voice.map { SpeechVoicePicker.rank($0.quality) } ?? 0)")
        var measured = 0
        for line in lines {
            let spoken = SpeechRendering.utteranceText(for: line, language: .english)
            guard let before = render(line, voice: voice), let after = render(spoken, voice: voice) else {
                print("RYDAR-SPEECH-DURATION unavailable for \(line)")
                continue
            }
            measured += 1
            print(String(format: "RYDAR-SPEECH-DURATION v2=%.3fs v3=%.3fs delta=%+.3fs first_buffer v2=%.3fs v3=%.3fs | %@ -> %@",
                         before.seconds, after.seconds, after.seconds - before.seconds, before.firstBuffer, after.firstBuffer, line, spoken))
            XCTAssertGreaterThan(after.seconds, 0.3)
            // A sanity bound only: spelling the unit out must not double the cue.
            XCTAssertLessThan(after.seconds, before.seconds * 1.6 + 0.5, line)
        }
        try XCTSkipIf(measured == 0, "AVSpeechSynthesizer.write produced no audio on this machine")
    }
}
