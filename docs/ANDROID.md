# Android and Android Auto

Status: **out of scope for the Jan 3 launch. No code was written for it** (gap C2).

RydAR is an iPhone app. There is no Android app, so there is no Android Auto. The site already says so and sends Android drivers to the web map.

## Cheapest path today: the web map

- `https://rydar.org/map/arkansas` shows the curve data on a phone browser. It needs no install and works on any Android phone.
- `https://rydar.org/curve-speed-calculator` turns a radius into a suggested speed with the same formula the app uses.
- What it cannot do: warn while driving. A web page cannot read location in the background or speak while the screen is off, and a browser tab is a poor thing to look at while driving. The map is for planning a route before the drive.

A Progressive Web App wrapper would add an install icon and offline map tiles, but it has the same background and speech limits, so it does not close the gap. It is cheap, but it would suggest a safety feature that is not there.

## What a real Android version would take

1. **Android app (Kotlin).** Foreground service with a persistent notification for location (`ACCESS_FINE_LOCATION` and, for background, `FOREGROUND_SERVICE_LOCATION`), a port of `TripMatcher` and the screening formula, bundled curve data, and `TextToSpeech` with audio focus requested as `AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK` (the counterpart of `.duckOthers`).
2. **Shared logic.** The matching code is about 1,400 lines of Swift and is already pure enough to replay on Linux (`tools/replay`). Porting it to Kotlin and checking it against the replay fixtures is the main cost.
3. **Android Auto.** Needs the Car App Library and a category approval from Google Play (navigation, point of interest, or similar). Google reviews car apps separately, like Apple. Templates would mirror the CarPlay plan in `docs/CARPLAY.md`.

Order if it ever goes ahead: Android phone app first, Android Auto after. Estimated effort is a month or more for one developer, and every piece needs real-device testing that this repo cannot do.
