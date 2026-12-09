# App Store Connect copy: RydAR 2.0.0 (build 7)

Use only with the nationwide build 7 archive pinned in [RydAR#41](https://github.com/aravhawk/RydAR/pull/41). Regenerate all eight store screenshots on that build; the hosted screens tour can seed them. Have a native Spanish reviewer approve the Spanish strings and screenshots before submission.

These fields are for the nationwide build: the licensed US road file (50 states and DC, offline; Arkansas through its original bundled store) with the offline US setting on by default. No account is required. The privacy label answers are unchanged. If coverage or report delivery changes, update the copy and review notes before pasting.

TODO before pasting: the bundled-file curve count is stated in `docs/results/national-offline-validation.md` (10,339,070 warnable curves in the licensed app candidate). It is not quoted in the copy below; add it only if the final shipped file's count is confirmed there.

## What’s New — 2.0.1

A new Help map curves step asks adults whether they want to share anonymous curve data. Sharing stays off unless you choose Share or turn it on in Settings.
Teen trips are never shared. You can turn sharing off anytime in Settings.

## English (U.S.)

**Subtitle** (30 max)

Curve warnings for U.S. roads

**What's New**

RydAR now works across the United States, all 50 states and DC, offline. The curve data is built into the app: nothing to download, no account, and no network needed for warnings. Teen Driver mode adds spoken warnings and haptics with an optional parent passcode, plus Spanish support. You can save reports about wrong or missing curves. Sharing is off until you choose to turn it on, and teen trips are never shared.

**Promotional Text** (170 max)

Hear a suggested speed before tight curves, across the US, offline. Curve data for all 50 states and DC is built in. A guide, not a posted limit.

**Keywords**

curve,bend,speed,driving,road,warning,teen driver,navigation,advisory speed,turn

**Description**

RydAR speaks a suggested speed before tight curves on roads across the United States. The curve data for all 50 states and DC is built into the app, so there is nothing to download and warnings don't need a data connection. Warnings play where RydAR has curve data for the road.

Driver mode shows curve information and offers an optional camera check for road surface conditions. The camera frames are processed on your iPhone and never saved or uploaded. Teen Driver mode gives spoken warnings and haptics without a driving display or camera. An optional parent passcode keeps the app in Teen Driver mode.

No accounts or ads. Sharing anonymous curve data starts only after you tap Share on the Help map curves step and never applies to teen trips. Road reports stay on your iPhone until you choose to share them.

Curve data comes from public sources: OpenStreetMap contributors (ODbL), US Census TIGER/Line, FHWA HPMS and the Arkansas GIS Office. Suggested speeds are estimates computed from the shape of the road. The data is a saved snapshot and doesn't know about construction, closures, or detours. Suggested speeds aren't posted limits or a reason to drive faster. Set up while parked, follow posted signs, and drive for the conditions.

© OpenStreetMap contributors, openstreetmap.org/copyright. Full credits are in Settings > About > Credits.

## Español

**Subtítulo** (máx. 30)

Avisos de curvas en EE. UU.

**Novedades**

RydAR ahora funciona en todo Estados Unidos, los 50 estados y DC, sin conexión. Los datos de curvas vienen incluidos: no hay nada que descargar, no se necesita cuenta ni red para los avisos. El modo Conductor adolescente añade avisos de voz y vibración con un código parental opcional, y hay compatibilidad con español. Puedes guardar informes de curvas incorrectas o ausentes. El intercambio de datos está desactivado hasta que decidas activarlo y nunca se aplica a viajes de adolescentes.

**Texto promocional**

Escucha una velocidad sugerida antes de curvas cerradas en EE. UU., sin conexión. Datos de los 50 estados y DC incluidos. Una guía, no un límite.

**Palabras clave**

curva,giro,velocidad,carretera,conducir,aviso,adolescente,navegación,seguridad

**Descripción**

RydAR anuncia una velocidad sugerida antes de curvas cerradas en carreteras de todo Estados Unidos. Los datos de curvas de los 50 estados y DC vienen incluidos en la app, así que no hay nada que descargar y los avisos no requieren conexión de datos. Los avisos suenan donde RydAR tiene datos de curvas de la carretera.

El modo Conductor muestra información sobre las curvas y permite usar la cámara para revisar la superficie de la carretera. Las imágenes se procesan en el iPhone y nunca se guardan ni se suben. El modo Conductor adolescente da avisos de voz y vibración sin pantalla de conducción ni cámara. Un código parental opcional mantiene la app en ese modo.

No hay cuentas ni anuncios. El intercambio de datos anónimos está desactivado inicialmente y nunca se aplica a viajes de adolescentes. Los informes de carretera permanecen en el iPhone hasta que decidas compartirlos.

Los datos de curvas provienen de fuentes públicas: colaboradores de OpenStreetMap (ODbL), US Census TIGER/Line, FHWA HPMS y la Oficina GIS de Arkansas. Las velocidades sugeridas son estimaciones calculadas a partir de la forma de la carretera. Los datos reflejan las carreteras en un momento dado; no incluyen obras, cierres ni desvíos. Las velocidades sugeridas no son límites señalizados ni una razón para acelerar. Configura la app al estacionar, respeta la señalización y conduce según las condiciones.

© colaboradores de OpenStreetMap, openstreetmap.org/copyright. Los créditos completos están en Ajustes > Acerca de > Créditos.

Spanish copy is pending native review.

## App Review Notes (paste as one block)

RydAR provides optional spoken curve-speed advisories. It is not a navigation app, does not replace posted signs, and asks drivers to set it up while parked. This version has built-in curve data for the whole United States (50 states and DC) that works offline. Where the app has no curve data for an area it shows “Outside coverage” and does not issue curve warnings. No account, credentials, or payment is needed. No Study mode is available.

The location background mode lets an explicitly started trip receive precise location fixes while Maps or another app is open. The background location indicator is shown. Audio background mode allows a short spoken cue during that trip, including over music or navigation. RydAR requests When In Use, not Always. End the trip to stop these trip services. The optional adult-mode camera check processes frames on the phone without saving or uploading them.

Teen Driver mode has spoken warnings and haptics, no driving display, no camera and no upload. An optional parent passcode is stored locally. Anonymous curve sharing starts only after the user taps Share on the Help map curves step and never applies to teen trips. Reset all data deletes local user data. Already shared aggregate counters cannot be tied back to an individual; the App Attest key record is removed after 180 idle days.

To test while parked, complete onboarding with Precise Location allowed While Using the App, tap Not now on the Help map curves step and start a trip. Choose the adult mode first, then end the trip and repeat with Teen Driver mode. Any US location works. In Xcode, use Debug > Simulate Location with a GPX route, or in the Simulator use Features > Location with a custom location or route, and run it as a moving simulation during the trip. A stationary phone or a location outside the US isn't expected to issue a warning. An Arkansas example is the public Old Wire Road fixture: https://github.com/aravhawk/RydAR/blob/main/fixtures/old-wire-approach.gpx . If the PR hasn't merged yet, use the pinned candidate link supplied with the submission. TODO: add a non-Arkansas GPX fixture link here if one is shipped; the Old Wire Road file only exercises Arkansas. The simulator harness runs the same fixture at a preset speed; its test tooling is not included in the reviewed build.

To verify offline operation, switch on Airplane Mode and turn Wi-Fi off before launching, then repeat the location test. Curve matching uses the bundled data, so no download or network is needed; the online map background may be blank. Settings > About > Credits lists the data sources: OpenStreetMap contributors (ODbL), US Census TIGER/Line and FHWA HPMS (public domain), and the Arkansas GIS Office.
