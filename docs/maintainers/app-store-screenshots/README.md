# Historical App Store screenshot fixtures

[Apple's December 2026 screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/) require at least one screenshot in the **iPhone with Dynamic Island (medium display)** slot and a 13-inch iPad screenshot only for apps supporting iPadOS. RydAR targets iPhone only. Upload the native **1206 × 2622** medium images and **1320 × 2868** large images per locale. The large Face ID (6.5-inch) slot can use automatic scaling from the large Dynamic Island set; it only becomes mandatory if the large Dynamic Island set is missing. Do not resize the SE captures into either class. Apple accepts one to ten JPEG or PNG images per slot; images must have no alpha channel.

Do not upload the eight examples below for 3.0. They are historical simulator captures of an Arkansas-only build. For 3.0, capture the exact upload-candidate app UI in English and Spanish, confirm each localization and native image size, and review the files for personal data and outdated copy. A simulator image is not proof of on-device audio or field behavior.

Captures use the existing screenshot tour on a Mac with Xcode 27.2 and iOS 27.2, with light appearance and default text size. The source revision is `617d7cf`; the app and widget view sources match the initial release draft. The tour mounts simulator-only test fixtures; these captures predate the nationwide copy; see the regeneration note below.

| Locale | Large Dynamic Island (iPhone 18 Pro Max in the 17 Pro Max size class) | Medium Dynamic Island (iPhone 18 Pro) |
| --- | --- | --- |
| English (U.S.) | [Home](en/promax-03-home.jpg), [Settings](en/promax-06-settings-top.jpg) | [Home](en/pro-03-home.jpg), [Settings](en/pro-06-settings-top.jpg) |
| Spanish | [Inicio](es/promax-03-home.jpg), [Ajustes](es/promax-06-settings-top.jpg) | [Inicio](es/pro-03-home.jpg), [Ajustes](es/pro-06-settings-top.jpg) |

To regenerate on macOS from the exact integration app revision before rebuilding the release branch, boot the applicable simulator, then run:

```sh
bash tools/ci/prepare_sim_assets.sh "$UDID"
TAG=promax bash tools/ci/run_ui_tests.sh "$UDID" ui-ws25-promax \
  -parallel-testing-enabled NO \
  -only-testing:RydARUITests/ScreenshotTourUITests/testTourLightEnglish \
  -only-testing:RydARUITests/ScreenshotTourUITests/testTourLightSpanish
```

Use `TAG=pro` and a distinct run name for the medium class. Export Home and Settings from `build/ws18/screens/$TAG/{en-light,es-light}/` as JPEG using `sips -s format jpeg -s formatOptions 88 INPUT.png --out OUTPUT.jpg`. Confirm each file's dimensions with `sips -g pixelWidth -g pixelHeight OUTPUT.jpg` and view both locales before uploading.

## Replacement required for 3.0

Use the exact release candidate, with nationwide data loaded and a covered demo route. For each locale, put the Home/Drive Ready view first, then a populated Curve Brief and Trip Recap. Add a live-alert shot only if reproduced from the actual app; label the demo as simulated where relevant. The tour commands above are a starting point. Confirm the 3.0 UI, pixel dimensions and export before any upload. Leave the old examples under this historical label unless moving the full evidence archive in a separate change.
