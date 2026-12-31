import { datasetCurves } from './totals.ts';
import { fmt } from './stats.ts';
import { speedText } from './counties.ts';
import { lab, labRows, labGitHub, batch } from './lab.ts';

export const site = {
  origin: 'https://rydar.org',
  name: 'RydAR',
  appStore: 'https://apps.apple.com/us/app/rydar-safe-driving/id6827042655',
  appStoreId: '6827042655',
  source: 'https://github.com/aravhawk/RydAR',
  supportEmail: 'support@rydar.org',
  // Spellings and descriptions people use when they search for the product itself.
  alternateNames: ['Rydar', 'RydAR: Safe Driving', 'RydAR Curve Map', 'RydAR app'],
  slogan: 'Safe Driving',
  // The footer line on every information page.
  tagline: 'Curve warnings and a curve map for U.S. roads.',
};

export type Card = { title: string | string[]; sub?: string | string[] };
export type Paragraph = string | {list: string[]};
export type Block =
  | {type: 'steps'; items: string[][]; art?: ('points' | 'formula' | 'timing')[]}
  | {type: 'tiles'; items: string[][]}
  | {type: 'sentence'; title: string; line: string; speak: string; text: string}
  | {type: 'modes'; title: string; text: string; items: [string, string][]}
  | {type: 'measure'; value: string; unit: string; text: string[]; link: [string, string]}
  | {type: 'brief'; since: string; title: string; text: string[]}
  | {type: 'limits'; title: string; items: [string, string][]; close: string}
  | {type: 'ledger'; title: string; text: string; items: [string, string, string[]][]; link?: [string, string]}
  | {type: 'cta'; title: string; text: string; action: [string, string]}
  | {type: 'faq'; items: [string, string, string?][]; title?: string}
  | {type: 'table'; title: string; text: string; head: string[]; rows: string[][]; numeric?: number[]; bars?: boolean}
  | {type: 'calculator'; radius: number}
  | {type: 'lab'}
  | {type: 'formula'; formula: string; terms: string[]; text: string}
  | {type: 'policy'; sections: [string, Paragraph[]][]; updated: string}
  | {type: 'note'; text: string};
export type Page = {
  path: string; heading: string; title: string; description: string; label: string; parents?: string[][];
  card?: Card; blocks?: Block[]; script?: boolean;
};
export type InfoPage = Page & {
  heading: string; intro: string; action?: string[]; secondary?: string[]; blocks: Block[]; card: Card;
  // The drawing under the opening: the drive demo on /iphone-app, the measured bend on /how-it-works.
  hero?: 'drive' | 'curve';
};

export const home: Page = {
  path: '/',
  title: 'RydAR: Curve Map & Curve Warning App for iPhone',
  description: `Explore ${fmt(datasetCurves)} U.S. curve records and suggested speeds, or get spoken bend warnings on iPhone.`,
  heading: 'RydAR',
  label: 'Curve map',
};

export const pages: InfoPage[] = [
  {
    path: '/iphone-app',
    title: 'RydAR for iPhone: Curve Warning App for Drivers',
    description: 'RydAR is a free iPhone app that speaks a suggested speed before tight curves. Works across the US with the curve data on the phone, plus a Teen driver mode.',
    heading: 'A heads-up for the next bend.',
    label: 'RydAR for iPhone',
    card: { title: 'A heads-up for the next bend.', sub: 'Spoken curve warnings for iPhone' },
    intro: 'RydAR speaks a suggested speed before tight curves, on roads across the United States.',
    action: ['Download on the App Store', site.appStore],
    hero: 'drive',
    secondary: ['Open the curve map', '/'],
    blocks: [
      { type: 'sentence', title: 'What you hear',
        line: '“Slow to <b>25</b> mph for the curve ahead.”',
        speak: 'Slow to 25 miles per hour for the curve ahead.',
        text: 'One short line before a tight curve, spoken over music or navigation. The number is the low end of the suggested range, rounded down.' },
      { type: 'modes', title: 'Two ways to drive with it', text: 'Pick a mode when you start a trip.', items: [
        ['Driver mode', 'Curve info on screen, plus an optional camera road check.'],
        ['Teen driver mode', 'Spoken warnings and two buzzes. No screen, no camera.'],
      ] },
      { type: 'measure', value: fmt(datasetCurves), unit: 'curve records, built into the app',
        text: ['The curve data for the whole US lives inside the app. Nothing to download.', 'All 50 states and DC, offline, with no account. Warnings play only where RydAR has curve data for the road.'],
        link: ['See them on the curve map', '/'] },
      { type: 'brief', since: 'Curve Brief and Trip Recap, from version 3.0.', title: 'Look over the route before you leave.', text: [
        'Curve Brief ranks the tight bends on a GPX route you import while parked, using the curve data on your phone. It works in Airplane Mode and gives no directions.',
        'After the drive, Trip Recap puts that forecast next to the cues the engine reports issuing, misses first. Both stay on your phone.',
      ] },
      { type: 'limits', title: 'What RydAR can’t know', items: [
        ['Roads that changed', 'Construction, closures, detours and new roads. The road data is a saved snapshot.'],
        ['Signs', 'Posted limits and advisory signs. The suggested speed comes from the shape of the road.'],
        ['Conditions', 'Gravel, rain, worn tires or GPS error can call for slower.'],
        ['Silence', 'A quiet stretch is not a safe one. It can mean no curve data, lost GPS or a missed cue.'],
      ], close: 'Set up while parked. <b>Drive for what you see.</b>' },
      { type: 'ledger', title: 'What leaves your phone', text: 'No account and no ads. Curve sharing is off until you turn it on.', items: [
        ['phone', 'Stays on your iPhone', ['<strong>Camera frames.</strong> Checked on the phone, never saved or uploaded.', '<strong>Trips and Trip Recap.</strong> Your trip history stays on the phone.', '<strong>Imported GPX routes.</strong> The app does not send them to RydAR.', '<strong>Road reports.</strong> Saved on the phone until you choose to email or share them.']],
        ['share', 'Sent only if you turn on sharing', ['<strong>After an eligible Driver trip:</strong> curve ID, direction, approach speed, hour of day and app version, in one shuffled batch.', '<strong>Never from Teen driver mode.</strong>', '<strong>Turn it off anytime</strong> in Settings. Pending uploads are discarded.']],
      ], link: ['Read the privacy policy', '/data-and-privacy'] },
      { type: 'faq', items: [
        ['Is RydAR free?', 'Yes. RydAR is a free download on the App Store, with no account and no ads.'],
        ['Does it need a cell signal?', 'No. The curve data lives on the phone, so warnings don’t wait on the network.'],
        ['How do I preview a route before I drive?', 'From version 3.0, Curve Brief can show the tight bends on a drive you plan. It is optional: you don’t need a route file to get warnings while driving, and it gives no directions. While parked, plan the drive in a route planner that exports a GPX file, which is a saved path. On the <a href="https://ridewithgps.com">Ride with GPS</a> website, for example, open the saved route, choose More, then Export as File, and pick GPX Track. On an iPhone, save the download to Files. Then in RydAR, tap Import a route file and pick it. The route stays on your phone, and the preview lists only bends that have RydAR curve data.'],
        ['Where does it warn?', 'Across the United States, all 50 states and DC, offline, with no account. Warnings play only where RydAR has curve data for the road. Outside the area its curve data covers, the app says no warnings will play there. Inside that area, a road or curve missing from the data gets no warning and no notice, so drive for what you see. The curve data comes from public sources, and suggested speeds are estimates.'],
        ['Is the suggested speed a speed limit?', 'No. It is a computed range for the bend, separate from any posted sign. <a href="/how-it-works">How it works</a>.'],
        ['Is it good for teen drivers?', 'Teen driver mode speaks the same curve warnings and buzzes twice before each one, with no screen to look at and no camera. Teen trips are never shared, and a parent can set a passcode on the phone that keeps it in Teen driver mode. RydAR does not track or report where a teen drives.'],
        ['What about construction, closures, or a wrong curve?', 'RydAR’s roads are a saved snapshot. It does not know about construction, closures, detours, or new or re-aligned roads, so a curve can differ from what the app says. Drive for what you see. If a warning is wrong or a curve is missing, use Report a wrong or missing curve in Settings. The report stays on your phone until you choose to email or share it.'],
        ['Where do I get help?', `Email <a href="mailto:${site.supportEmail}">${site.supportEmail}</a> for support or privacy questions. To flag a wrong or missing curve, use Report a wrong or missing curve in Settings. Use <a href="${site.source}/issues">GitHub Issues</a> for non-sensitive open-source bugs only; do not post private reports there. The privacy policy is at <a href="/data-and-privacy">Data and privacy</a>.`],
        ['Is RydAR iPhone only?', 'Yes. RydAR is an iPhone app that speaks warnings in the background, so you do not need to look at the screen. The <a href="/">curve map</a> works in any browser.'],
      ] },
      { type: 'cta', title: 'Free on the App Store. Set up while parked.', text: 'No account, no ads. iOS 17 or later.', action: ['Download on the App Store', site.appStore] },
    ],
  },
  {
    path: '/how-it-works',
    title: 'How RydAR Estimates Curve Speeds | RydAR',
    description: 'How RydAR finds curves in public road data, calculates a suggested curve speed from radius, banking, and friction, and times each warning.',
    heading: 'What goes into a curve warning.',
    label: 'How it works',
    card: { title: 'What goes into a curve warning.', sub: ['Road shape, a simple formula,', 'and your position'] },
    intro: 'Road shape, a simple formula, and your position.',
    action: ['Open the map', '/'],
    secondary: ['Try the calculator', '/curve-speed-calculator'],
    hero: 'curve',
    blocks: [
      { type: 'steps', art: ['points', 'formula', 'timing'], items: [
        ['Road data', `Bends are measured from public road lines: <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> for most states and the Arkansas GIS Office <a href="https://gis.arkansas.gov/arcgis/rest/services/FEATURESERVICES/Transportation/MapServer/18">road lines</a> for Arkansas. The iPhone app bundles curve data for the whole US from public sources, including OpenStreetMap, US Census TIGER/Line, and FHWA HPMS.`],
        ['Suggested speed', 'Radius, banking, and friction give a range.'],
        ['Timing', 'Warning timing varies with speed, position and direction. The app may stay quiet if a bend is behind you or too close.'],
      ] },
      { type: 'formula', formula: 'V = √(15 · R · (e + f))', terms: ['V speed, mph', 'R radius, ft', 'e banking', 'f friction'], text: 'A 300 ft paved curve gives about 24–27 mph.' },
      { type: 'faq', items: [
        ['Why a range and not one number?', 'Banking is rarely recorded, so the formula runs from −2% to +2%. The app speaks the low end, rounded down.'],
        ['What friction does RydAR use?', '0.15 on paved roads and 0.10 on unpaved roads. Worn tires lower both.'],
        ['How early does the warning come?', 'The engine looks ahead based on speed, position and direction. Some bends get no warning, and lead time can vary.'],
        ['Where did RydAR start?', 'RydAR began as a map of Arkansas roads and now covers all 50 states and DC.'],
        ['How current is the road data?', 'It is a snapshot, not live, and the app does not show the date it was built from. Roads change, and construction and closures are not in it, so treat the suggested speed as a guide and drive for what you see.'],
        ['Can I try the formula?', 'Yes. The <a href="/curve-speed-calculator">curve speed calculator</a> uses the same one.'],
        ['What is the camera check trained on?', 'The optional camera road check uses a model trained on the Road Surface Classification Dataset (RSCD), Zhao et al., <em>IEEE Transactions on Intelligent Transportation Systems</em>, 2023, <a href="https://doi.org/10.1109/TITS.2023.3264588">doi 10.1109/TITS.2023.3264588</a>, plus RTK, RTK-Q, Unpaved and Paved Road Surface with Seasons, Gravel Roads of Loudoun County, and Weather Adverse Road Defect. The model weights are licensed under CC BY-NC for non-commercial use, not under MIT. On 2026-12-01, dataset author Dr. Tong Zhao gave written permission to use the model only in RydAR, which is free. The permission does not cover commercial use. Credits are in the app under Settings, About, Camera model credits.', '<strong>Español.</strong> Road Surface Classification Dataset (RSCD): Zhao et al., <em>IEEE Transactions on Intelligent Transportation Systems</em>, 2023, doi <a href="https://doi.org/10.1109/TITS.2023.3264588">10.1109/TITS.2023.3264588</a>. Los pesos del modelo se distribuyen bajo la licencia CC BY-NC para uso no comercial, no bajo la licencia MIT. El 2026-12-01, el Dr. Tong Zhao, autor del conjunto de datos, dio permiso por escrito para usar el modelo únicamente en RydAR, que es una app gratuita. El permiso no cubre el uso comercial.'],
      ] },
      { type: 'note', text: `A guide, not a posted limit. Gravel, weather, tires, or GPS error can call for slower. <a href="${site.source}/blob/main/ios/RydAR/Screening.swift">Read the code</a>.` },
    ],
  },
  {
    path: '/curve-speed-calculator',
    title: 'Curve Speed Calculator: Estimate from Radius | RydAR',
    description: 'Free curve speed calculator. Enter a curve’s radius to get a estimated advisory speed in mph for paved or unpaved roads, from V = √(15R(e + f)).',
    heading: 'How fast for this curve?',
    label: 'Curve speed calculator',
    card: { title: 'How fast for this curve?', sub: 'A suggested speed from a curve’s radius' },
    intro: 'Enter a bend’s radius for a suggested speed, from the same formula RydAR uses.',
    script: true,
    blocks: [
      { type: 'calculator', radius: 300 },
      { type: 'table', title: 'Suggested speed by radius', text: 'Banking from −2% to +2%. Friction 0.15 paved, 0.10 unpaved.',
        head: ['Radius', 'Paved', 'Unpaved'], numeric: [0, 1, 2], bars: true,
        rows: [50, 75, 100, 150, 200, 250, 300, 400, 500, 600, 800, 1000].map((r) => [`${fmt(r)} ft`, speedText(r, 'paved'), speedText(r, 'unpaved')]) },
      { type: 'faq', items: [
        ['How is the advisory speed estimate calculated?', 'V = √(15 · R · (e + f)), with V in mph, R the radius in feet, e the banking, and f the side friction. Engineers use the same relation to design curves.'],
        ['How do I find a curve’s radius?', 'Each curve in the RydAR data has a radius. In the field, measure a chord C and the middle ordinate M; then R = C² ÷ 8M + M ÷ 2.'],
        ['Why is unpaved slower?', 'Gravel and dirt grip less, so the formula uses 0.10 friction instead of 0.15.'],
        ['Is this the advisory speed on the yellow sign?', 'Not necessarily. Posted advisory speeds are set by the road agency. Use this as a guide, and drive slower in rain, on gravel, or with worn tires.'],
      ] },
    ],
  },
  {
    path: '/validation-lab',
    title: 'RydAR Validation Lab: Replays of the Warning Engine',
    description: 'Replays of RydAR’s real warning code on invented test bends: the true path, the noisy GPS it was fed, and the cue text it produced.',
    heading: 'Watch the warning engine drive.',
    label: 'Validation Lab',
    card: { title: 'Watch the warning engine drive.', sub: ['Simulated replays of RydAR’s', 'real warning code'] },
    intro: 'Replays of the real RydAR warning code on invented test roads, with the true path, the noisy GPS it was fed, and the cue text it produced.',
    script: true,
    blocks: [
      { type: 'lab' },
      { type: 'note', text: `<strong>Batch run, separate from the replays above:</strong> ${fmt(batch.paired_episodes)} paired synthetic simulations, ${fmt(batch.engine_runs)} runs of the real engine code (2.0.1 ${batch.ref_commit.slice(0, 7)} and 3.0 candidate ${batch.cand_commit.slice(0, 7)}), ${batch.parity.mismatch} paired-output mismatches, ${batch.wall_minutes} min on ${batch.workers} workers. Invented geometry only. It checks that both builds give identical output; it has no independent labels and is not evidence of warning accuracy or field safety. Plan sha256 ${batch.config_sha256.slice(0, 12)}, receipts chain ${batch.receipts_chain_sha256.slice(0, 12)}.` },
      { type: 'table', title: `A separate study: ${fmt(lab.episodes_per_arm)} simulated episodes per build`,
        text: `Not the replays above. This lab run (seed ${lab.seed}) drove simulated GPS along stored curves from the Arkansas GIS Office centerlines in the app’s first curve file. Both builds, ${lab.ref_commit.slice(0, 7)} (2.0.1) and ${lab.cand_commit.slice(0, 7)} (3.0 candidate), got the same ${fmt(lab.fixes_per_arm)} fixes and gave identical output on ${fmt(lab.parity.identical ?? 0)} of ${fmt(lab.episodes_per_arm)} episodes. Only these counts are published. Episodes repeat roads with new noise, so count roads for coverage.`,
        head: ['Outcome', 'What the lab expected', 'Episodes'], numeric: [2],
        rows: labRows },
      { type: 'faq', title: 'About the lab', items: [
        ['Is this a real drive?', 'No. The roads above are invented: quarter-circle bends of 70, 120 and 180 ft radius and a straight road, at made-up positions with no real place behind them. The drives are simulated, one GPS fix per second, with generated noise. The cues are what two pinned builds of the real engine code produced for those fixes on a Linux computer. Nothing here was measured in a car or on a phone.'],
        ['Is the cue spoken?', 'No. The page shows the engine’s cue text. Speech, sound and haptics are not part of these replays.'],
        ['What did the larger study find?', `With drifting GPS the engine missed ${lab.by_label['must-warn'].outcomes.miss ?? 0} of ${fmt(lab.by_label['must-warn'].episodes)} warnings the lab required, and cued the wrong bend ${lab.by_label['must-warn'].outcomes['wrong-road'] ?? 0} times. Its drives are not shown here. On the invented bends above, the engine cued every bend in every profile.`],
        ['Who decides what is correct in the study?', 'A rule written before the engine runs. Isolated, eligible bends of 200 ft radius or less, approached at 45 mph or faster, must get a cue at least 2 seconds before the bend. Straight lines far from any curve, and bends the data rule excludes, must stay silent. No label comes from the engine’s own output.'],
        ['Does this show RydAR is safe?', 'No. It is a software check of how the warning code behaves on simulated input. It is not a field test, a safety rating, or a substitute for a driving simulator, and it does not cover speech audio, the camera, or braking. Drive for what you see.'],
      ] },
      { type: 'note', text: `Simulated replays of software, not road tests. Study run ${lab.run}, aggregate sha256 ${lab.aggregate_sha256.slice(0, 12)}. <a href="${labGitHub}">Code and how to reproduce the replays</a>.` },
    ],
  },
  {
    path: '/data-and-privacy',
    title: 'RydAR Privacy Policy | Camera, Location & Anonymous Sharing',
    description: 'RydAR’s privacy policy: what the iPhone app and curve map collect, how anonymous curve passes are signed and kept, and how to turn sharing off.',
    heading: 'What your drive shares.',
    label: 'Data and privacy',
    card: { title: 'What your drive shares.', sub: ['Very little.', 'Here is exactly what.'] },
    intro: 'Very little. Here is exactly what, in the app and on this site.',
    blocks: [
      { type: 'ledger', title: 'The short version', text: 'What stays on your devices and what may be sent. The full policy follows.', items: [
        ['phone', 'Stays with you', ['<strong>Camera stays on the phone.</strong> Frames are checked on the phone. Never saved or uploaded.', '<strong>Map location is optional.</strong> Your browser may offer to center the map on you. It stays in your browser.', '<strong>Trips, routes and road reports stay on your iPhone.</strong> A report goes out only if you email or share it.']],
        ['share', 'Anonymous curve data, your choice', ['Off until you tap Share on the Help map curves step in the app.', '<strong>After a trip:</strong> curve, direction, speed, and hour.', '<strong>Never from Teen driver mode.</strong> Change it anytime in Settings.']],
      ] },
      { type: 'policy', updated: 'December 23, 2026', sections: [
        ['What the app sends', [
          'Only after you tap <strong>Share</strong> on the <strong>Help map curves</strong> step that follows setup, or turn on <strong>Share anonymous curve data</strong> in Settings, can RydAR receive curve-pass batches. It starts off, and no curve-pass batches are sent until you agree. You can change it anytime in Settings. Trips in Teen driver mode are never sent to RydAR, whatever this switch says. Apple’s separate place-name service is described below.',
          'After an eligible Driver trip with sharing on, the app may send these fields for qualifying curve passes:',
          { list: [
            'the curve’s ID in the road data',
            'your direction of travel (N, NE, E, and so on)',
            'your speed approaching the curve',
            'the hour of day (0 to 23)',
            'the app version',
          ] },
          'The passes from a trip go in one batch, in random order, after that trip ends.',
          'Not sent to RydAR by the app: your name, contact details, raw GPS traces, imported GPX files, route names, trip start or end times, camera frames, motion data, or an advertising identifier. Curve IDs identify road locations. RydAR has no accounts.',
        ]],
        ['How the server knows a batch came from RydAR', [
          'The first time the app shares, it makes a signing key inside your iPhone’s Secure Enclave, and Apple’s App Attest confirms the key belongs to the genuine RydAR app on a real iPhone. Each trip’s batch is then signed with that key, which shows nothing in it was changed and that it isn’t a copy of an earlier batch.',
          'For each key, the server keeps a one-way fingerprint of the key’s ID, its public key, a counter that blocks replays, and the week it was last used (not the day). That record is never stored with or linked to your passes, and it is deleted after 180 days without use. The key itself never leaves your iPhone and isn’t backed up.',
          'Turning sharing off or resetting all data removes the old signing key. If local cleanup fails, curve sharing stays paused until you successfully retry Reset all data. When you share again after cleanup, the app makes a new key, so later trips can’t be connected to earlier ones.',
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
            '<strong>Netlify</strong> hosts this site and the upload service. It handles network connections, including IP addresses, to deliver requests.',
            '<strong>Neon</strong> hosts the database of anonymous passes.',
            '<strong>Apple</strong> provides App Attest and Apple Maps. In a foreground Driver or Passenger trip, when a measured speed indicates a stop or near-stop, the app may ask Apple to turn your position into a street and town name for the screen. It does not request this in Teen driver mode, while paused, or in the background. Apple’s privacy policy covers those requests.',
            '<strong>OpenFreeMap</strong> serves the map tiles on this site.',
            '<strong>Hugging Face</strong> hosts the curve tiles that the map on this site loads from huggingface.co. It sees your IP address and the tiles you request. We set no cookies there and have no accounts.',
          ] },
          'These providers handle data to provide their service to RydAR and are expected to protect it at least as well as this policy does. Email you choose to send is handled separately, as described below.',
        ]],
        ['What stays on your iPhone', [
          'Your full trip history, imported GPX files and route names, learned braking behavior, tire answer, and settings stay on your phone. With curve sharing on, eligible pass records may be uploaded as described above.',
          'The camera check reads frames in memory and never saves them. Motion data is used during a trip only to notice braking. Location is used for the trip and for the map.',
          'If you tap Report a wrong or missing curve, the report (an optional curve ID, a kind of problem, a note you write, and the day) is saved on the phone only. The app never sends it by itself. You can email or share the list yourself from Settings, or delete it.',
          'If a trip’s batch can’t be sent right away, it waits on the phone and is tried again later. It is deleted once sent, after five tries, or after 14 days, whichever comes first. It is never included in backups.',
        ]],
        ['Email and road reports you choose to send', [
          `For private support, privacy questions, or road reports, email <a href="mailto:${site.supportEmail}">${site.supportEmail}</a>. If you send a message, RydAR receives your sender email address and the message content. Your email provider and RydAR’s email service process the message to deliver it.`,
          'The in-app road report email opens a draft in your mail app containing the app version and up to 20 recent reports (problem category, optional curve ID, date, and optional note). It does not send automatically. Curve IDs and notes may reveal precise locations and may be associated with your sender email address. Optional pass counters are not linked to your support messages. Review the draft and omit unnecessary personal information before sending. RydAR uses messages to respond to requests and investigate reports, separately from optional anonymous curve sharing.',
          'Deleting a report or resetting the app does not recall an email you sent. Support correspondence may be retained to handle the request. You can contact support about deletion. Do not post private messages or road reports to public GitHub Issues.',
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
            '<strong>Stop sharing:</strong> turn off Share anonymous curve data in Settings. No new uploads start. A request already started may finish. The app removes waiting batches and the signing key; if cleanup fails, sharing remains paused until Reset all data succeeds.',
            '<strong>Delete what’s on your phone:</strong> Settings → Reset all data (this also deletes the signing key), or delete the app.',
            '<strong>Permissions:</strong> change location, camera, and motion access anytime in the iPhone’s Settings → RydAR.',
          ] },
          '<strong>What Reset all data removes:</strong> your trips and passes, what RydAR learned about your braking, passes waiting to be shared, the signing key, your road reports, the teen lock, and your tire, sharing, and camera choices. From version 3.0, it also deletes the GPX routes you imported for Curve Brief. Road data stays, because it isn’t about you. Deleting the app removes the same things.',
          '<strong>What it can’t remove:</strong> passes that were already sent carry no name or device ID. The server adds them to counters rather than keeping individual pass records. A pass cannot be retrieved or deleted one by one. The server also keeps a one-way fingerprint of your signing key and its public key, with a replay counter, and deletes that record after 180 days without use. Turning curve sharing off prevents new uploads; an already-started request may finish.',
        ]],
        ['Children and teens', [
          'Teen driver mode is meant for learners and new drivers. RydAR has no accounts and does not ask children under 13 to send personal information. A parent or guardian should handle support requests on their behalf. Trips in Teen driver mode are never uploaded to RydAR: their data stays on the phone, and the sharing switch does not apply to them. The app also does not request Apple place names in Teen driver mode.',
          'A parent can optionally set a passcode in Settings that keeps the phone on Teen driver mode. It works only on that phone. RydAR has no parent account and shows a parent no map, trip list, or live location. A teen can choose to share a weekly summary of counts through the share sheet. It has no places, roads, or times.',
        ]],
        ['This website', [
          'The site uses no cookies, analytics, or ads. If you allow it, your browser centers the map on you, and that location stays in your browser.',
        ]],
        ['Changes and questions', [
          'If this policy changes, the date below changes too. A change that would share more will ask you in the app first.',
          `Private support, privacy questions, or deletion requests: <a href="mailto:${site.supportEmail}">${site.supportEmail}</a>. GitHub Issues are public and intended for non-sensitive open-source bugs only.`,
        ]],
      ] },
    ],
  },
];
