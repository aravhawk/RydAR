# App Store Connect copy — RydAR 2.0.0

These fields are for the Arkansas-only build. No account is required. If release coverage or report delivery changes, update the copy and review notes before pasting.

## English (U.S.)

**What's New**

RydAR adds Teen Driver mode with spoken warnings and haptics, an optional parent passcode, and Spanish support. You can review a trip after you park and save reports about wrong or missing curves. Sharing is off until you choose to turn it on, and teen trips are never shared. Curve warnings work on Arkansas roads with built-in curve data.

**Promotional Text**

Hear suggested speeds before tight curves on Arkansas roads. Curve data is built in. A guide, not a posted limit. Set up while parked.

**Keywords**

curve,bend,speed,driving,road,warning,teen driver,navigation,advisory speed,turn

**Description**

RydAR speaks a suggested speed before tight curves on Arkansas roads. Arkansas curve data is built in, so warnings don't need a data connection.

Driver mode shows curve information and offers an optional camera check for road surface conditions. The camera frames are processed on your iPhone and never saved or uploaded. Teen Driver mode gives spoken warnings and haptics without a driving display or camera. An optional parent passcode keeps the app in Teen Driver mode.

No accounts or ads. Sharing anonymous curve data is off by default and never applies to teen trips. Road reports stay on your iPhone until you choose to share them.

The map uses a saved road snapshot and doesn't know about construction, closures, or detours. Suggested speeds aren't posted limits or a reason to drive faster. Set up while parked, follow posted signs, and drive for the conditions.

## Español

**Novedades**

RydAR añade el modo Conductor adolescente, con avisos de voz y vibración, un código parental opcional y compatibilidad con español. Puedes revisar un viaje al estacionar y guardar informes de curvas incorrectas o ausentes. El intercambio de datos está desactivado hasta que decidas activarlo y nunca se aplica a viajes de adolescentes. Los avisos funcionan en carreteras de Arkansas con datos integrados.

**Texto promocional**

Escucha velocidades sugeridas antes de curvas cerradas en Arkansas. Los datos vienen incluidos. Son una guía, no un límite. Configura la app al estacionar.

**Palabras clave**

curva,giro,velocidad,carretera,conducir,aviso,adolescente,navegación,seguridad

**Descripción**

RydAR anuncia una velocidad sugerida antes de curvas cerradas en carreteras de Arkansas. Los datos de curvas de Arkansas vienen incluidos y los avisos no requieren conexión de datos.

El modo Conductor muestra información sobre las curvas y permite usar la cámara para revisar la superficie de la carretera. Las imágenes se procesan en el iPhone y nunca se guardan ni se suben. El modo Conductor adolescente da avisos de voz y vibración sin pantalla de conducción ni cámara. Un código parental opcional mantiene la app en ese modo.

No hay cuentas ni anuncios. El intercambio de datos anónimos está desactivado inicialmente y nunca se aplica a viajes de adolescentes. Los informes de carretera permanecen en el iPhone hasta que decidas compartirlos.

Los datos reflejan las carreteras en un momento dado; no incluyen obras, cierres ni desvíos. Las velocidades sugeridas no son límites señalizados ni una razón para acelerar. Configura la app al estacionar, respeta la señalización y conduce según las condiciones.

## App Review Notes (paste as one block)

RydAR provides optional spoken curve-speed advisories. It is not a navigation app, does not replace posted signs, and asks drivers to set it up while parked. This version has built-in coverage for Arkansas roads only. Outside Arkansas it shows “Outside Arkansas” and does not issue curve warnings. No account, credentials, or payment is needed. No Study mode is available.

The location background mode lets an explicitly started trip receive precise location fixes while Maps or another app is open. The background location indicator is shown. Audio background mode allows a short spoken cue during that trip, including over music or navigation. RydAR requests When In Use, not Always. End the trip to stop these trip services. The optional adult-mode camera check processes frames on the phone without saving or uploading them.

Teen Driver mode has spoken warnings and haptics, no driving display, no camera and no upload. An optional parent passcode is stored locally. Anonymous curve sharing is off by default and never applies to teen trips. Reset all data deletes local app data. Already shared aggregate counters cannot be tied back to an individual; the App Attest key record is removed after 180 idle days.

To test while parked, complete onboarding with Precise Location allowed While Using the App, keep sharing off and start a trip. Choose the adult mode first, then end the trip and repeat with Teen Driver mode. For an Arkansas Xcode location simulation, use the public Old Wire Road fixture: https://github.com/aravhawk/RydAR/blob/main/fixtures/old-wire-approach.gpx . If the PR hasn't merged yet, use the pinned candidate link supplied with the submission. Inject the first waypoint before opening Home, then run the route as a moving GPX simulation during the trip. A stationary phone or a location outside Arkansas isn't expected to issue a warning. The simulator harness runs the same fixture at a preset speed; its test tooling is not included in the reviewed build.

To verify offline operation, switch on Airplane Mode and turn Wi-Fi off before launching for the same Arkansas location test. Offline curve matching uses the bundled data; the online map background may be blank. For a non-Arkansas comparison, start a trip without the Arkansas simulated location: no curve warning should play there.
