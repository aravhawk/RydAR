# simmute

macOS 14.2+. Uses private, per-process Core Audio taps to mute Simulator audio.
It uses executable paths, not command-line arguments, to select Simulator
processes. It checks Core Audio's process list every two seconds, so new audio
clients can briefly be audible before they are discovered. It doesn't change
the default device or volume, alter app/test behavior, or save audio.

Build from the repository root:

```sh
mkdir -p "$HOME/rydar-swarm-simmute"
xcrun swiftc tools/mac/simmute/simmute.swift \
  -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist \
  -Xlinker tools/mac/simmute/Info.plist -o "$HOME/rydar-swarm-simmute/simmute"
```

Start: `sh -c 'echo $$ > "$HOME/rydar-swarm-simmute.pid"; exec "$HOME/rydar-swarm-simmute/simmute"'` (foreground or supervised detached; no launchd).

Stop: `kill -TERM "$(cat "$HOME/rydar-swarm-simmute.pid")"` after checking `ps -p "$(cat "$HOME/rydar-swarm-simmute.pid")" -o command=` still identifies simmute. A stopped process leaves a stale PID file.

Use only one instance. `simmute --list` shows matching Core Audio clients
without creating taps or requesting capture permission; an empty list
doesn't mean there are no Simulator processes. The first tap can require
System Audio Recording permission for the app macOS attributes the
launch to (use Terminal for a manual first run). The Mac owner
must grant it in System Settings → Privacy & Security → Screen & System
Audio Recording. Do not start a job just because the PID exists: verify
the permission and mute behavior on the Mac first. A successful tap
creation log is not an audio measurement.
