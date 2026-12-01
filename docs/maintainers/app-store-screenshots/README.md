# App Store screenshots

[Apple's December 2026 screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/) require at least one screenshot in the **iPhone with Dynamic Island (medium display)** slot and a 13-inch iPad screenshot only for apps supporting iPadOS. RydAR targets iPhone only. Upload the native **1206 × 2622** medium images and **1320 × 2868** large images per locale. The large Face ID (6.5-inch) slot can use automatic scaling from the large Dynamic Island set; it only becomes mandatory if the large Dynamic Island set is missing. Do not resize the SE captures into either class. Apple accepts one to ten JPEG or PNG images per slot; images must have no alpha channel.

Use English images for English (U.S.) and Spanish images for the selected Spanish localizations. Use Home first and Settings next. These are unsigned simulator captures; they do not establish physical haptics, audible playback, or on-road performance.

To regenerate on macOS from the exact integration app revision before rebuilding the release branch, boot the applicable simulator, then run:

```sh
bash tools/ci/prepare_sim_assets.sh "$UDID"
TAG=promax bash tools/ci/run_ui_tests.sh "$UDID" ui-ws25-promax \
  -parallel-testing-enabled NO \
  -only-testing:RydARUITests/ScreenshotTourUITests/testTourLightEnglish \
  -only-testing:RydARUITests/ScreenshotTourUITests/testTourLightSpanish
```

Use `TAG=pro` and a distinct run name for the medium class. Export Home and Settings from `build/ws18/screens/$TAG/{en-light,es-light}/` as JPEG using `sips -s format jpeg -s formatOptions 88 INPUT.png --out OUTPUT.jpg`. Confirm each file's dimensions with `sips -g pixelWidth -g pixelHeight OUTPUT.jpg` and view both locales before uploading.
