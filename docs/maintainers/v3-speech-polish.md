# v3 speech polish: full unit words and voice choice

Owner-reported on the simulator (2026-12-22, 5:12 CT): warnings were read as "M-P-H" / "K-M-H", and the default voice sounded robotic.

## What changed (speech boundary only)

- `ios/RydAR/SpeechRendering.swift`: `utteranceText(for:language:)` rewrites a speed unit written directly after a whole number (`25 mph`, `40 km/h`, `kph`, `kmh`) into full words: "miles per hour" ("mile" for 1), "kilometers per hour", or in Spanish "millas por hora" and "kilómetros por hora". Nothing else in the line changes.
- `ios/RydAR/SpeechPrompt.swift`: `speakWarning` builds the `AVSpeechUtterance` from that text and sets `prefersAssistiveTechnologySettings`, so a VoiceOver user's voice and rate settings apply. The line it was given still goes to the fallback banner unchanged.
- Voice choice is **unchanged from v2**. `SpeechVoicePicker` (2.0.1) already picks the best installed voice in the warning language, in the order premium, then enhanced, then default. It skips novelty and Eloquence voices and prefers the exact locale. `SpeechPrompt` resolves the voice once per trip, off the main thread, and falls back to `AVSpeechSynthesisVoice(language:)`. A phone with only the compact default voice therefore gets that voice. The robotic sound comes from that voice, and only installing a better one changes it (see below). No Siri voice is requested; Apple does not offer Siri voices to `AVSpeechSynthesizer`.
- `prefersAssistiveTechnologySettings = true` on the warning utterance. Apple's default is false. With VoiceOver on, warnings then follow the user's VoiceOver voice and speaking rate instead of RydAR's choice. When VoiceOver is off, nothing changes. A VoiceOver user with a fast speaking rate will hear warnings faster.

## What did not change

Voice selection, `SpokenCopy`, `TripEngine`, `TripUpdate.spokenLine`, the banner, the Live Activity, the logs, replay output, timing and cooldown rules, the audio session, interruptions and fallbacks are all unchanged. Spanish warning lines already used full words when spoken and are read unchanged.

## Evidence and limits

- `tools/brief/parity.sh --full` engine outputs (121 + 11,724 warnings) stay byte-identical to v2. The gate's file check reports `ios/RydAR/SpeechPrompt.swift` as changed. That is this intentional change, not hidden.
- Every recorded parity line rendered (Linux `SpeechRenderingLinuxTests`): 11,841 expanded, and 4 "Sharp turn ahead. Slow down." left unchanged because they have no unit.
- `SpeechRenderingTests` (iOS) covers every single and grouped template in both languages, both unit systems and every advice from 0 to 90. It also checks the v2 voice rules on synthetic lists, including the compact-only fallback, and logs (`RYDAR-VOICE`) what the simulator's installed list resolves to.
- `SpeechDurationTests` renders to memory with `AVSpeechSynthesizer.write`, with no playback, and logs the spoken length of v2 and v3 text with the voice the simulator has. These are simulator numbers, not iPhone numbers. Expanded units make each cue somewhat longer; the logged delta is the measurement.
- Nobody has listened on an iPhone. Voice quality depends on which voices the phone has installed.

## A more natural voice on a phone

RydAR never downloads a voice or changes settings. While parked, a driver can download an Enhanced or Premium voice: iPhone Settings → Accessibility → Spoken Content → Voices → English or Spanish. RydAR picks it up at the next trip start. Without one, the default voice still speaks every warning.
