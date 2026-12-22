# v3 speech polish: full unit words and voice choice

Owner-reported on the simulator (2026-12-22, 5:12 CT): warnings were read as "M-P-H" / "K-M-H", and the default voice sounded robotic.

## What changed (speech boundary only)

- `ios/RydAR/SpeechRendering.swift`: `utteranceText(for:language:)` rewrites a speed unit written directly after a whole number (`25 mph`, `40 km/h`, `kph`, `kmh`) into full words: "miles per hour" ("mile" for 1), "kilometers per hour", or in Spanish "millas por hora" and "kilómetros por hora". Nothing else in the line changes.
- `ios/RydAR/SpeechPrompt.swift`: `speakWarning` builds the `AVSpeechUtterance` from that text and sets `prefersAssistiveTechnologySettings`, so a VoiceOver user's voice and rate settings apply. The line it was given still goes to the fallback banner unchanged.
- Voice choice (`SpeechVoicePicker`): Personal Voice is excluded, as are novelty voices; the existing Eloquence exclusion stays. The quality order is premium, then enhanced, then default, within the warning language. Ties are broken by an exact locale match, then by identifier, so the result doesn't depend on list order. The "siri" bonus is removed: Apple doesn't make Siri voices available to `AVSpeechSynthesizer`. The voice is still resolved once per trip, off the main thread, and now also when `AVSpeechSynthesizer.availableVoicesDidChangeNotification` fires. When no voice is listed, `AVSpeechSynthesisVoice(language:)` is used as before.

## What did not change

`SpokenCopy`, `TripEngine`, `TripUpdate.spokenLine`, the banner, the Live Activity, the logs, replay output, timing and cooldown rules, the audio session, interruptions and fallbacks are all unchanged. Spanish warning lines already used full words when spoken and are read unchanged.

## Evidence and limits

- `tools/brief/parity.sh --full` engine outputs (121 + 11,724 warnings) stay byte-identical to v2. The gate's file check reports `ios/RydAR/SpeechPrompt.swift` as changed. That is this intentional change, not hidden.
- Every recorded parity line rendered (Linux `SpeechRenderingLinuxTests`): 11,841 expanded, and 4 "Sharp turn ahead. Slow down." left unchanged because they have no unit.
- `SpeechRenderingTests` (iOS) covers every single and grouped template in both languages, both unit systems and every advice from 0 to 90, plus voice-choice rules on synthetic voice lists and the simulator's installed list.
- `SpeechDurationTests` renders to memory with `AVSpeechSynthesizer.write`, with no playback, and logs the spoken length of v2 and v3 text with the voice the simulator has. These are simulator numbers, not iPhone numbers. Expanded units make each cue somewhat longer; the logged delta is the measurement.
- Nobody has listened on an iPhone. Voice quality depends on which voices the phone has installed.

## A more natural voice on a phone

RydAR never downloads a voice or changes settings. While parked, a driver can download an Enhanced or Premium voice: iPhone Settings → Accessibility → Spoken Content → Voices → English or Spanish. RydAR picks it up the next time voices change or a trip starts. Without one, the default voice still speaks every warning.
