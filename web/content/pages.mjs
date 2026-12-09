import { national, arkansas, countedStates, fmt } from './stats.mjs';
import { speedText } from './counties.mjs';
import { appCoverage } from './app.mjs';

export const site = {
  origin: 'https://rydar.org',
  name: 'RydAR',
  appStore: 'https://apps.apple.com/us/app/rydar-safe-driving/id6827042655',
  appStoreId: '6827042655',
  source: 'https://github.com/aravhawk/RydAR',
  // Spellings and descriptions people use when they search for the product itself.
  alternateNames: ['Rydar', 'RydAR: Safe Driving', 'RydAR Curve Map', 'RydAR app'],
  slogan: 'Safe Driving',
  // The footer line on every information page.
  tagline: 'Curve warnings and a curve map for U.S. roads.',
};

export const home = {
  path: '/',
  title: 'RydAR: Curve Map & Curve Warning App for iPhone',
  description: `RydAR maps ${fmt(national.curves)} curves on roads across the United States, each with a suggested speed. Find curvy roads by state, or get spoken curve warnings on iPhone.`,
  heading: 'RydAR',
  label: 'Curve map',
  art: 'specimens',
  intro: `A free map of ${fmt(national.curves)} curves on roads across the United States, with a suggested speed for each, and an iPhone app that speaks it before the bend.`,
  action: ['See every state', '/states'],
  blocks: [
    { type: 'stats', items: [
      [fmt(national.curves), 'mapped curves'],
      [String(countedStates.length), 'states and DC mapped'],
      ['Free', 'iPhone app, no account'],
    ] },
    { type: 'usmap' },
    { type: 'steps', items: [
      ['Pick a state', 'Every state and DC has its own page with a count and how it was built.'],
      ['Open a map', 'Arkansas has a detailed curve map. Tap a bend for its radius, turn angle, and suggested speed.'],
      ['Take it on the road', 'The iPhone app speaks the suggested speed about 12 seconds before a tight curve.'],
    ] },
    { type: 'faq', items: [
      ['Where does RydAR work?', appCoverage.nationwide
        ? 'The iPhone app warns across the United States: all 50 states and DC, with the curve data built into the app. There is nothing to download, no account, and warnings need no cell signal. They play where RydAR has curve data for the road.'
        : 'The iPhone app warns on Arkansas roads today, with its curve data built in. Curve data for the other states is built and is being added to the app.'],
      ['Is a suggested speed a speed limit?', 'No. It is a computed range for the bend, separate from any posted sign. <a href="/how-it-works">How it works</a>.'],
      ['Is the map free?', 'Yes. It works in any browser, with no account.'],
    ] },
  ],
};

// Hand-written map applications. The build rewrites only the metadata block at the top of each file.
export const mapPages = [
  {
    path: '/map/arkansas', map: true,
    title: 'Arkansas Curve Map: Every Curve by County | RydAR',
    description: `A free interactive map of ${fmt(arkansas.curves)} curves on Arkansas roads in all ${arkansas.county_count} counties, with a suggested speed for each. Search a road or pick a county.`,
    heading: 'Arkansas curve map',
    label: 'Arkansas curve map',
    parents: [['/states', 'States'], ['/states/arkansas', 'Arkansas']],
  },
];

export const pages = [
  {
    path: '/iphone-app',
    title: 'RydAR for iPhone: Curve Warning App for Drivers',
    description: 'RydAR is a free iPhone app that speaks a suggested speed before tight curves. Works across the US with the curve data on the phone, plus a Teen driver mode.',
    heading: 'A heads-up for the next bend.',
    label: 'RydAR for iPhone',
    nav: 'iPhone app',
    art: 'warning',
    card: { title: 'A heads-up for the next bend.', sub: 'Spoken curve warnings for iPhone' },
    intro: appCoverage.nationwide
      ? 'RydAR speaks a suggested speed before tight curves, on roads across the United States.'
      : 'RydAR speaks a suggested speed before tight curves. It works on Arkansas roads today. Other states are not in the app yet.',
    action: ['Download on the App Store', site.appStore],
    blocks: [
      { type: 'tiles', items: [
        ['speaker', 'Spoken warnings', '“Slow to 25 mph for the curve ahead.”'],
        ['database', 'Curves on the phone', appCoverage.nationwide ? 'The curve data for the whole US lives inside the app. Nothing to download.' : 'The Arkansas curve database lives inside the app. Other states install as state packs.'],
        ['wheel', 'Driver mode', 'Curve info on screen, plus an optional camera road check.'],
        ['person', 'Teen driver mode', 'Spoken warnings and two buzzes. No screen, no camera.'],
      ] },
      { type: 'faq', items: [
        ['Is RydAR free?', 'Yes. RydAR is a free download on the App Store, with no account and no ads.'],
        ['Does it need a cell signal?', 'No. The curve data lives on the phone, so warnings don’t wait on the network.'],
        ['Where does it warn?', appCoverage.nationwide ? 'Across the United States, all 50 states and DC, offline, with no account. Warnings play where RydAR has curve data for the road; where it has none, the app says so instead of guessing. The curve data comes from public sources, and suggested speeds are estimates.' : 'On Arkansas roads today, with the data built in. Curve data for the other states is built and is being added; a trip outside Arkansas keeps running and says it has no curve data there.'],
        ['Is the suggested speed a speed limit?', 'No. It is a computed range for the bend, separate from any posted sign. <a href="/how-it-works">How it works</a>.'],
        ['Is it good for teen drivers?', 'Teen driver mode speaks the same curve warnings and buzzes twice before each one, with no screen to look at and no camera. Teen trips are never shared, and a parent can set a passcode on the phone that keeps it in Teen driver mode. RydAR does not track or report where a teen drives.'],
        ['What about construction, closures, or a wrong curve?', 'RydAR’s roads are a saved snapshot. It does not know about construction, closures, detours, or new or re-aligned roads, so a curve can differ from what the app says. Drive for what you see. If a warning is wrong or a curve is missing, use Report a wrong or missing curve in Settings. The report stays on your phone until you choose to email or share it.'],
        ['Is RydAR iPhone only?', 'Yes. RydAR is an iPhone app that speaks warnings in the background, so you do not need to look at the screen. The <a href="/states">curve map</a> works in any browser.'],
      ] },
      { type: 'note', text: 'Free on the App Store. Set up while parked.' },
    ],
  },
  {
    path: '/how-it-works',
    title: 'How RydAR Calculates a Safe Curve Speed | RydAR',
    description: 'How RydAR finds curves in public road data, calculates a suggested curve speed from radius, banking, and friction, and times each warning.',
    heading: 'What goes into a curve warning.',
    label: 'How it works',
    art: 'example',
    card: { title: 'What goes into a curve warning.', sub: ['Road shape, a simple formula,', 'and your position'] },
    intro: 'Road shape, a simple formula, and your position.',
    action: ['Open the map', '/'],
    blocks: [
      { type: 'steps', items: [
        ['Road data', `Bends are measured from public road lines: the Arkansas GIS Office <a href="https://gis.arkansas.gov/arcgis/rest/services/FEATURESERVICES/Transportation/MapServer/18">road lines</a> for Arkansas and <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> for other states. The iPhone app bundles curve data for the whole US from public sources, including OpenStreetMap, US Census TIGER/Line, and FHWA HPMS.`],
        ['Suggested speed', 'Radius, banking, and friction give a range.'],
        ['Timing', 'The app speaks up about 12 seconds ahead. It stays quiet if the bend is behind you or too close.'],
      ] },
      { type: 'formula', formula: 'V = √(15 · R · (e + f))', terms: ['V speed, mph', 'R radius, ft', 'e banking', 'f friction'], text: 'A 300 ft paved curve gives about 24–27 mph.' },
      { type: 'faq', items: [
        ['Why a range and not one number?', 'Banking is rarely recorded, so the formula runs from −2% to +2%. The app speaks the low end, rounded down.'],
        ['What friction does RydAR use?', '0.15 on paved roads and 0.10 on unpaved roads. Worn tires lower both.'],
        ['How early does the warning come?', 'About 12 seconds of travel ahead, kept between 100 and 450 m. With less than 3 seconds left, it stays quiet.'],
        ['How current is the road data?', 'It is a snapshot, not live. The app shows the date of the data in Settings under About. Roads change, and construction and closures are not in it, so treat the suggested speed as a guide and drive for what you see.'],
        ['Can I try the formula?', 'Yes. The <a href="/curve-speed-calculator">curve speed calculator</a> uses the same one.'],
        ['What is the camera check trained on?', 'The optional camera road check uses a model trained on the Road Surface Classification Dataset (RSCD), Zhao et al., <em>IEEE Transactions on Intelligent Transportation Systems</em>, 2023, <a href="https://doi.org/10.1109/TITS.2023.3264588">doi 10.1109/TITS.2023.3264588</a>, plus RTK, RTK-Q, Unpaved and Paved Road Surface with Seasons, Gravel Roads of Loudoun County, and Weather Adverse Road Defect. The model weights are licensed under CC BY-NC for non-commercial use, not under MIT. On 2026-12-01, dataset author Dr. Tong Zhao gave written permission to use the model only in RydAR, which is free. The permission does not cover commercial use. Credits are in the app under Settings, About, Camera model credits.</p><p lang="es"><strong>Español.</strong> Road Surface Classification Dataset (RSCD): Zhao et al., <em>IEEE Transactions on Intelligent Transportation Systems</em>, 2023, doi <a href="https://doi.org/10.1109/TITS.2023.3264588">10.1109/TITS.2023.3264588</a>. Los pesos del modelo se distribuyen bajo la licencia CC BY-NC para uso no comercial, no bajo la licencia MIT. El 2026-12-01, el Dr. Tong Zhao, autor del conjunto de datos, dio permiso por escrito para usar el modelo únicamente en RydAR, que es una app gratuita. El permiso no cubre el uso comercial.'],
      ] },
      { type: 'note', text: `A guide, not a posted limit. Gravel, weather, tires, or GPS error can call for slower. <a href="${site.source}/blob/main/ios/RydAR/Screening.swift">Read the code</a>.` },
    ],
  },
  {
    path: '/curve-speed-calculator',
    title: 'Curve Speed Calculator: Safe Speed from Radius | RydAR',
    description: 'Free curve speed calculator. Enter a curve’s radius to get a suggested safe speed in mph for paved or unpaved roads, from V = √(15R(e + f)).',
    heading: 'How fast for this curve?',
    label: 'Curve speed calculator',
    nav: 'Calculator',
    card: { title: 'How fast for this curve?', sub: 'A suggested speed from a curve’s radius' },
    intro: 'Enter a bend’s radius for a suggested speed, from the same formula RydAR uses.',
    script: true,
    blocks: [
      { type: 'calculator', radius: 300 },
      { type: 'table', title: 'Suggested speed by radius', text: 'Banking from −2% to +2%. Friction 0.15 paved, 0.10 unpaved.',
        head: ['Radius', 'Paved', 'Unpaved'], numeric: [0, 1, 2],
        rows: [50, 75, 100, 150, 200, 250, 300, 400, 500, 600, 800, 1000].map((r) => [`${fmt(r)} ft`, speedText(r, 'paved'), speedText(r, 'unpaved')]) },
      { type: 'faq', items: [
        ['How is a safe curve speed calculated?', 'V = √(15 · R · (e + f)), with V in mph, R the radius in feet, e the banking, and f the side friction. Engineers use the same relation to design curves.'],
        ['How do I find a curve’s radius?', 'Tap any curve on the <a href="/map/arkansas">Arkansas map</a> to see its radius. In the field, measure a chord C and the middle ordinate M; then R = C² ÷ 8M + M ÷ 2.'],
        ['Why is unpaved slower?', 'Gravel and dirt grip less, so the formula uses 0.10 friction instead of 0.15.'],
        ['Is this the advisory speed on the yellow sign?', 'Not necessarily. Posted advisory speeds are set by the road agency. Use this as a guide, and drive slower in rain, on gravel, or with worn tires.'],
      ] },
    ],
  },
  {
    path: '/data-and-privacy',
    title: 'RydAR Privacy Policy | Camera, Location & Anonymous Sharing',
    description: 'RydAR’s privacy policy: what the iPhone app and curve map collect, how anonymous curve passes are signed and kept, and how to turn sharing off.',
    heading: 'What your drive shares.',
    label: 'Data and privacy',
    nav: 'Privacy',
    card: { title: 'What your drive shares.', sub: ['Very little.', 'Here is exactly what.'] },
    intro: 'Very little. Here is exactly what, in the app and on this site.',
    blocks: [
      { type: 'tiles', items: [
        ['camera', 'Camera stays on the phone', 'Frames are checked on the phone. Never saved or uploaded.'],
        ['share', 'Anonymous curve data, your choice', 'Off until you tap Share on the Help map curves step in the app. After a trip: curve, direction, speed, and hour. Never from Teen driver mode. Change it anytime in Settings.'],
        ['pin', 'Map location is optional', 'Your browser may offer to center the map on you. It stays in your browser.'],
      ] },
      { type: 'policy', updated: 'November 29, 2026', sections: [
        ['What the app sends', [
          'Only after you tap <strong>Share</strong> on the <strong>Help map curves</strong> step that follows setup, or turn on <strong>Share anonymous curve data</strong> in Settings. It starts off, and nothing is sent until you agree. You can change it anytime in Settings. Trips in Teen driver mode are never sent, whatever this switch says.',
          'After each trip, for each curve you passed, the app sends:',
          { list: [
            'the curve’s ID in the road data',
            'your direction of travel (N, NE, E, and so on)',
            'your speed approaching the curve',
            'the hour of day (0 to 23)',
            'the app version',
          ] },
          'They go in one batch, in random order, after the trip ends. Nothing is sent during a drive.',
          'Never sent: your name, contact details, route, GPS coordinates, trip start or end times, camera frames, motion data, or an advertising identifier. RydAR has no accounts.',
        ]],
        ['How the server knows a batch came from RydAR', [
          'The first time the app shares, it makes a signing key inside your iPhone’s Secure Enclave, and Apple’s App Attest confirms the key belongs to the genuine RydAR app on a real iPhone. Each trip’s batch is then signed with that key, which shows nothing in it was changed and that it isn’t a copy of an earlier batch.',
          'For each key, the server keeps a one-way fingerprint of the key’s ID, its public key, a counter that blocks replays, and the week it was last used (not the day). That record is never stored with or linked to your passes, and it is deleted after 180 days without use. The key itself never leaves your iPhone and isn’t backed up.',
          'Turning sharing off or resetting all data deletes the key. If you share again, the app makes a new one, so later trips can’t be connected to earlier ones.',
        ]],
        ['What the server keeps', [
          'The server doesn’t keep passes as separate rows. For each pass it adds one to a counter for that exact combination of curve, direction, hour of day, speed (rounded to the nearest mph), app version, and the day it arrived (the day, not the time). Passes from different trips on the same day land in the same counter, so no stored row belongs to one trip, and the database holds no trip, batch, key, or timestamp that could join rows back together. To keep the physical order of the rows from showing which arrived together, the server periodically rewrites the table sorted by curve.',
          'A counter that only one pass has reached is still stored. It doesn’t say who drove, but a curve few people drive is a small crowd. The public downloads leave out curves with fewer than 3 passes.',
          'RydAR doesn’t store IP addresses. To stop abuse, the server counts requests under a scrambled name made from your network address (or your key’s fingerprint) mixed with a secret that changes every day. The name can’t be turned back into an address without that secret, and these counters are deleted after 2 days. A scrambled fingerprint of each batch is kept for 15 days, only so a batch that is sent twice is counted once.',
        ]],
        ['How it’s used', [
          'To show how drivers take each curve on the public map at rydar.org and in per-county downloads, which list how many passes each curve has and in how many different hours (curves with fewer than 3 passes are left out). It is not sold, not used for advertising, not used to track you, and not combined with other data.',
        ]],
        ['Who else handles data', [
          { list: [
            '<strong>Vercel</strong> hosts this site and the upload service. It handles network connections, including IP addresses, to deliver requests.',
            '<strong>Neon</strong> hosts the database of anonymous passes.',
            '<strong>Apple</strong> provides App Attest and Apple Maps. During a trip, when you’re stopped, the app asks Apple to turn your position into a street and town name for the screen. Apple’s privacy policy covers those requests.',
            '<strong>OpenFreeMap</strong> serves the map tiles on this site.',
          ] },
          'These providers handle data only to provide their service to RydAR, and they are expected to protect it at least as well as this policy does. Nobody else receives it.',
        ]],
        ['What stays on your iPhone', [
          'Your trips, the curves you passed, where you tend to brake (used to time later warnings), your tire answer, and your settings stay on the phone. They are not uploaded.',
          'The camera check reads frames in memory and never saves them. Motion data is used during a trip only to notice braking. Location is used for the trip, for the map, and to check that you’re in Arkansas.',
          'If you tap Report a wrong or missing curve, the report (a curve ID, a kind of problem, a note you write, and the day) is saved on the phone only. The app never sends it. You can email or share the list yourself from Settings, or delete it.',
          'If a trip’s batch can’t be sent right away, it waits on the phone and is tried again later. It is deleted once sent, after five tries, or after 14 days, whichever comes first. It is never included in backups.',
        ]],
        ['How long data is kept', [
          { list: [
            'Anonymous pass counters on the server: kept indefinitely to build the map.',
            'Abuse-limit counters: deleted after 2 days. Batch fingerprints: deleted after 15 days.',
            'Signing-key records on the server: deleted after 180 days without use.',
            'Data on your iPhone: until you reset it or delete the app.',
          ] },
        ]],
        ['Your choices', [
          { list: [
            '<strong>Stop sharing:</strong> turn off Share anonymous curve data in Settings. Future trips aren’t shared, and batches still waiting on your phone and the signing key are deleted.',
            '<strong>Delete what’s on your phone:</strong> Settings → Reset all data (this also deletes the signing key), or delete the app.',
            '<strong>Permissions:</strong> change location, camera, and motion access anytime in the iPhone’s Settings → RydAR.',
          ] },
          '<strong>What Reset all data removes:</strong> your trips and passes, what RydAR learned about your braking, passes waiting to be shared, the signing key, your road reports, the teen lock, and your tire, sharing, and camera choices. Road data stays, because it isn’t about you. Deleting the app removes the same things.',
          '<strong>What it can’t remove:</strong> passes that were already sent carry no name or device ID. They are counters on the server, so they can’t be linked to you, found, or deleted one by one. The server also keeps a one-way fingerprint of your signing key and its public key, with a replay counter, and deletes that record after 180 days without use. Turning sharing off stops all further collection.',
        ]],
        ['Children and teens', [
          'Teen driver mode is meant for learners and new drivers. RydAR has no accounts and doesn’t knowingly collect personal information from anyone, including children under 13. Trips in Teen driver mode are never uploaded: their data stays on the phone, and the sharing switch does not apply to them.',
          'A parent can optionally set a passcode in Settings that keeps the phone on Teen driver mode. It works only on that phone. RydAR has no parent account and shows a parent no map, trip list, or live location. A teen can choose to share a weekly summary of counts through the share sheet. It has no places, roads, or times.',
        ]],
        ['This website', [
          'The site uses no cookies, analytics, or ads. If you allow it, your browser centers the map on you, and that location stays in your browser.',
        ]],
        ['Changes and questions', [
          'If this policy changes, the date below changes too. A change that would share more will ask you in the app first.',
          `Questions or requests: <a href="${site.source}/issues">open an issue on GitHub</a>.`,
        ]],
      ] },
    ],
  },
];
