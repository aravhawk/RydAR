# v3 Spanish strings: review

The 52 Spanish strings for Curve Brief and Trip Recap were machine-drafted with PR #81. This pass checked them against the wording the app already uses. I changed 22 strings and left 30 as drafted. This is not a native-speaker review. Every v3 entry keeps "pending native review" in its catalog comment, the same as the 2.0.1 build 9 strings.

All 483 catalog keys pass the rules `LocalizationTests` enforces: same placeholders as the English key, a non-empty value, and at most twice the English length plus 8 characters.

## Terminology and register

| Concept | Spanish | Why |
|---|---|---|
| Curve Brief (the screen) | **Repaso de curvas** | The draft's "Resumen de curvas" clashed with v2's **Review** screen, which is already "Resumen". Trip Recap is shown just before Review, so two "Resumen" screens back to back would be confusing. |
| Trip Recap | **Balance del viaje** | Distinct from "Resumen" (Review) and "Repaso" (the brief) |
| brief (noun) | **repaso** | Used the same way throughout: Repaso listo, Leer el repaso, Usar este repaso |
| cue | **aviso** | The catalog already says "Un solo aviso para curvas seguidas" for the grouped preset |
| warning (live) | **advertencia** | As in every v2 string ("Advertencias habladas") |
| bend | **curva** | Spanish has one word for both "curve" and "bend" |
| advice (speed) | **consejo** | As in "Consejo de velocidad" |
| under N mph | **a menos de N** | Natural for a speed limit. The draft's "por debajo de" is correct but heavier |
| open road | **carretera despejada** | The catalog says "carretera" for road. "Camino abierto" reads as "open path" |
| Passenger | **vista de pasajero** | v2's name for the mode |
| Register | **tú** on screen | Matches the app's UI ("Elige", "Escribe", "Puedes"). Only the live voice warnings use usted ("Reduzca", "Mantenga"), and v3 does not touch them |

## Changed

| English key | Draft | Now |
|---|---|---|
| Curve Brief | Resumen de curvas | Repaso de curvas |
| Brief ready | Resumen listo | Repaso listo |
| Use this brief for the next trip | Usar este resumen en el próximo viaje | Usar este repaso en el próximo viaje |
| Curve brief for %@. Bends with curve data: %lld. | Resumen de curvas para %@. … | Repaso de curvas para %@. … |
| Trip Recap | Resumen del viaje | Balance del viaje |
| Cues for bends off the briefed route: %lld | … fuera de la ruta: %lld | … fuera de la ruta del repaso: %lld |
| %@ at %@ | %@ a %@ | %@ (a %@ del inicio). "a 1,6 km" alone could read as a distance from the driver. |
| %@ at %@, slow from about %@ to %@. | %@ a %@, baja de unos %@ a %@. | %@, a %@ del inicio: reduce de unos %@ a %@. |
| After %@ of open road you could arrive near %@. | … de camino abierto … | … de carretera despejada … |
| Only %@ after a %@ bend, so you will likely still be near %@. | … irás a unos %@. | … aún irás a unos %@. |
| Expect a cue: slow to %@. | … baja a %@. | … reduce a %@. ("reducir", as in the spoken warning) |
| Expect one grouped cue for %lld bends, under %@. | … por debajo de %@. | … a menos de %@. |
| Covered by the grouped cue at %@. | Cubierta por el aviso agrupado a %@. | Incluida en el aviso agrupado de la curva a %@ del inicio. |
| Likely quiet: you should already be under %@. | … por debajo de %@. | … a menos de %@. |
| No cue: you were already under %@ | … por debajo de %@ | … a menos de %@ |
| Missed: no cue, though you reached %@ near it (over %@) | Faltó: sin aviso, aunque llegaste a %@ cerca (más de %@) | Omitida: sin aviso, aunque ibas a %@ cerca de ella (más de %@). "Llegaste a" read as arriving at a place. |
| Clear | Borrar | Quitar. The button removes the brief from Home; it does not delete data. |
| Sharp-turn cautions: %lld | Avisos de curva cerrada: %lld | Precauciones por curva cerrada: %lld (matches "Precaución en curvas cerradas") |
| Passenger trips speak no cues, … | Los viajes de pasajero no dan avisos, … | La vista de pasajero no da avisos, … |
| Forecasts assume you cruise … | … camino abierto … aceleras suave … resumen. | … carretera despejada … aceleras con suavidad … repaso. |
| Where the drive differed | Dónde el viaje fue distinto | En qué fue distinto el viaje |

The import footer ("Importa una ruta GPX…") also had "El resumen usa", now "El repaso usa".

## For the native reviewer

- Is "Repaso de curvas" right for a pre-trip briefing in US Spanish? The alternative is "Informe de curvas".
- Is "Balance del viaje" natural for a post-trip recap, or does it read as financial? The alternative is "Recuento del viaje".
- Download line: "Mira las curvas cerradas antes de salir. Escúchalas llegar incluso sin cobertura móvil."

## Candidate changes after this review

The read-aloud brief was removed in the v3 candidate, because RydAR cannot confirm the car is parked while Home is open. Its strings are gone. New strings are the Drive Ready low-volume line, the no-bends line, the agency credit line and four license labels, and saved routes in the two reset texts. All are machine-drafted and pending native review.
