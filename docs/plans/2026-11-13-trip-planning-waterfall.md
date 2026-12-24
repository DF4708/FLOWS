# Trip planning, windows, voice and first-run walkthrough: waterfall plan (2026-11-13)

Draft for the owner's review. Nothing is built yet. Once the owner answers the
open questions, this list is frozen as the cycle's requirements and is not
changed during construction.

## How the cycle runs

One pass, each phase done once for the whole list and then frozen:

1. **Requirements.** Freeze the numbered list below with the owner's answers.
   Each item gets one plain test of "done". The research (R1 Siri, which of
   the six voices each device can have, and the data sources for rest areas,
   meals and summaries) is answered here, before any design.
2. **Design.** One design for everything: the planner's state (Routes view vs
   Trip Options view), the window layout rules (sizes, places, no overlap), the
   Rust engines (fuel points, meal windows, stop insertion, traffic-ahead
   choice, share link format), and the walkthrough screens.
3. **Construction.** Two Sonnet coders build at the same time, on separate
   parts, each with at most two Haiku helpers for lookups. Each reviews the
   other's finished part. I assign the work, check it and break ties.
   - Coder A: routing and trip engines (Rust behind Swift facades, like the
     migration): items T1 to T3, P5, P7 to P12, D1 to D4, V3, S1 to S3.
   - Coder B: the screens: items P1 to P4, P6, W1 to W14, V1, V2, V4, O1 to O6.
4. **Integration.** Wire both parts together and check them in the real app on
   Mac, iPhone and iPad (simulators), with the trip from Green Bay WI to
   Superior WI as the main walk-through.
5. **Quality campaign.** Tests, the mutation check, the tap-delay measurement
   (under half a second), the no-overlap sweep on every screen size, and a
   review of the whole change.
6. **Release.** The land gate (tests, all four builds, push, reinstall, 30 s
   launch check). Anything that fails becomes the next cycle's list.

## The list

### Routing bugs
- **T1** GPS switch off, "Planning…" hangs (Green Bay WI to Superior WI).
  Find the cause and fix it; the plan ends in routes or a plain error, never
  an endless "Planning…".
- **T2** The selected route is always drawn above the grey routes.
- **T3** When the vehicle limits (height, weight and so on) cut the drive
  routes below three, FLOWS searches for more routes that obey every limit
  until there are three. Rail and ferry may stay at one.

### Planner menu (Routes view)
- **P1** Under "Routes" (Drive / Walk) add "Plan Trip" (Yes / No). The two rows
  stacked together are as tall as the buttons to their right (Rail and so on).
- **P2** Remove "Avoid traffic" (always on, with live re-routing that obeys
  every limit) and "Tourist stops" (moves to Trip Options).
- **P3** With Plan Trip on Yes, pressing Go keeps the menu open and changes it
  to Trip Options: the title "Trip Options" replaces "Routes", and the No
  tolls / No highways buttons are replaced by: Tourist stops, Fuel stations,
  Food, Showers, Weigh stations, Hotels, Add stop, Rest stops, Truck parking.
- **P4** Trip Options has a printer button in place of the top-right
  settings-style button. It offers: print a turn-by-turn PDF, email the plan
  as a PDF, save the PDF, or share a link that opens the same plan in another
  person's FLOWS.
- **P5** The share link carries everything needed to rebuild the plan (start,
  end, stops, vehicle limits, route choices) and opens FLOWS on tap.
- **P6** A GO button floats at the bottom right corner of the left menu when
  the trip plan is done.

### Trip Options buttons
- **P7** Each button lists its places along the route; the driver adds them to
  the route (as Tourist stops does now). Lists do not reload just because the
  map moved.
- **P8** Tourist stop info window: never covers another window; "their
  website" becomes a button with a computer symbol and the word "Website"
  under it, to the right of the entry cost; a 2 to 4 sentence summary from
  Wikipedia when one exists.
- **P9** Fuel stations: lines across the route where FLOWS expects the driver
  to reach the last third (yellow) and last tenth (red) of fuel or charge, with
  a fuel icon on the right of each line in its colour, a white border at night
  and a black border by day. The estimate uses: the current tank or battery
  level, the maker's range, the maker's highway and city economy, the
  driver's learned efficiency, the highway vs city share of the route, and
  fuel lost in traffic on the route. Picking a station moves the lines to the
  next yellow and red points, until the stops cover the whole trip, including
  the drive from the destination to its nearest station. Leaving the fuel list
  short shows a 5-second warning: "Not enough fuel stations were selected to
  safely reach your destination. Please consider adding more."
- **P10** Food: black ovals on the route where the driver will be around
  breakfast, lunch and dinner, and three lists headed "Breakfast", "Lunch",
  "Dinner" (centred, underlined) with the places in each oval. A "Meal timing"
  switch sits under the buttons. Off: a typed or spoken search ("Starbucks")
  shows matches along the route as green stars with a pick list; with nothing
  typed, cuisine buttons laid out as in driving mode lead to a pick list.
- **P11** Add stop: type or speak any place, even off the route. FLOWS
  re-plans the best route through it that still obeys every limit, and shows
  it on the map.
- **P12** Showers, Weigh stations, Hotels, Rest stops and Truck parking work
  like Tourist stops for their own kind of place.

### Driving
- **D1** The fuel lines and icons stay on the route while driving. Crossing
  one without a fuel stop shows a pop-up: "FLOWS hasn't recorded a stop for
  fuel, please consider stopping at the next station. Please correct me if
  this is incorrect and you're at least:" with four wide buttons, red, yellow,
  yellow-green, green, reading 10%, 33%, 50%, 75%, each with a fuel icon. A
  press sets the live fuel level, the same way a "Yes, I refuelled" does.
- **D2** Electric cars: after more than 6 hours at a home address, FLOWS asks
  at the next use whether the car was charged, when it cannot read the charge
  from the car.
- **D3** Traffic ahead: when FLOWS is fairly sure the driver will reach a jam
  before it clears, a 5-second pop-up and the voice: "Traffic up ahead, expect
  to slow down in X minutes to X miles per hour and an X minute delay. If a
  faster route appears, I will automatically re-route you to it." FLOWS
  re-routes only when going around is faster than going through (weighing
  side-road traffic, the jam's speed and FLOWS's learned clearing time), and
  never onto a road that breaks a vehicle limit.
- **D4** Too long without a stop (by the trip-needs default rule): a 5-second
  pop-up: "Drive safely, consider pulling over for a break. You've been
  driving without a stop for longer than recommended. You are worth more than
  a 10-minute delay." The rest window or its icon breathes red during it, and
  breathes yellow when the driver passes 75% of the time before a rest is due.

### Windows and buttons
- **W1** Settings (gear), on the planner and the Trip Options view: opens over
  the gear, as wide as the Risk and Vehicle Limits windows, as tall as the left
  menu. Full screen on a phone.
- **W2** The left menu's X button is the same size as the Rail, Ferry and
  Rental buttons.
- **W3** The top-right buttons are evenly spaced under the gear, and the gear
  is spaced the same way.
- **W4** "Current location" window (bottom right): same width as Settings,
  Vehicle Limits and Risk; an X that shrinks it to its icon.
- **W5** No window covers another unless the owner said so (W1 is the one
  case). Checked on every screen size.
- **W6** The Vehicle Limits window or its icon is always on screen. Find every
  way both could vanish (the owner saw it after Tourist stops and fast
  open/close) and close each one.
- **W7** Risk window: "Checking this area…" sits on the right, on the same
  line as "Hazards", so the window does not change height.
- **W8** Coloured traffic shows on the map under the selected route, the live
  route and the grey routes.
- **W9** While driving: the gear sits top right, as in planning. Only on a
  small screen, where the directions window and the bottom bar run edge to
  edge, does it sit under the directions window. On a Mac every window icon
  is top right.
- **W10** Settings while driving: from the bottom bar to the directions window,
  with the same gaps as each window has to the screen edges.
- **W11** "Rest in X mi": a small X (as big as the text) shrinks it into a round
  bed icon top right. The icon counts down the minutes to the next rest (no
  seconds), shown only for the last 99 minutes.
- **W12** Rest button content: official state rest areas, public restrooms by
  the road (blue toilet icon) and places where a car, RV or truck can stop,
  stretch, use a restroom or sleep (Buc-ee's and Love's are examples). Amtrak
  stations and paid parking come out.
- **W13** Every button opens its menu in under half a second (measured).
- **W14** While driving, pressing a button closes the one that was open, so
  windows never stack and cut each other off.

### Music and voice
- **V1** Swap the Streaming button (left of back / play / forward) with the
  Trucker Radio button.
- **V2** Trucker Radio list: scrolling past the end moves the whole menu.
- **V3** All spoken text says words, not letters ("miles per hour", not
  "M P H").
- **V4** Voices: Tessa (South Africa) is the default female voice, then Moira
  (Ireland), Karen (Australia), Samantha (US); Daniel (UK) is the default male,
  then Rishi (India). Every other voice is removed. "Hear it" becomes a proper,
  easy-to-press button.
- **V5** "Trucker radio switches to the nearest weather station as you drive"
  applies only while the driver listens to a weather station, or while FLOWS
  itself monitors one.
- **R1** Research: can "Hey Flows, play Taylor Swift" work, or "Siri, play
  Taylor Swift in FLOWS"? Answer from Apple's own documents, then build what is
  possible.

### First-run walkthrough
- **O1** Shown once after install; "Redo Walkthrough" at the bottom of
  Settings shows it again. Back and forward buttons bottom left and right (no
  back on the first screen). A local pop station plays from the first screen
  until the end.
- **O2** Screen 1: the FLOWS icon, "FLOWS" under it, the words the letters
  stand for in small type, then a short line on what FLOWS is for (larger than
  the words, smaller than "FLOWS"). Scene: pixel art, a 5-second seamless loop
  of a red 1950s convertible on a cliff road over a California beach at sunset,
  seen side-on: driver and passenger, music notes over the car, the driver's
  hand tapping the door to the beat, black road with white lines, a metal
  guard rail, grass and flowers, a beach with palm trees, waves, the sun half
  down, small clouds.
- **O3** Screen 2: one-line switches (sub-choices go under the line): agree to
  the terms (with a link to a summary of copyright and ownership), commercial
  trucker or road trips (Yes turns trucker mode on), voice turn-by-turn,
  Spotify or Apple Music (Yes shows two buttons that connect, check, and turn
  green), then the other Settings switches (3D terrain, police and fire calls,
  the three-way screen light, notifications and so on). Everything starts on
  Yes except the terms and the music question, which must be answered. The
  forward button appears when every question has an answer. Scene: the couple
  under an umbrella on a towel watching the sunset, a radio with a moving
  speaker and music notes, a crab clicking its claws on the right.
- **O4** Screen 3, vehicle questions, one at a time, fading in and out; back
  goes to the previous question and keeps later answers: make and model
  (fills the rest), gas / diesel / electric (a fuel can or charger appears on
  the garage table), map icon and colour (the car in the garage changes shape
  and colour; the real map icon shows top centre), vehicle limits, then tire
  sensor Bluetooth, vehicle zoom, Smartcar (linked to their site) and the
  trip-needs sliders at the official defaults. Scene: a 1950s garage, the same
  car, the man under it, the radio on the bench, two windows with the sunset
  and one work light.
- **O5** Screen 4, one at a time: emergency contact, text size (the question's
  own text grows with the slider), favourite places (Home, Office, Secret
  hideout and others, with + and -), then keys to add, with linked source
  names. Scene: a beach cottage at night, moonlight, a warm low bedside lamp,
  the man asleep with a dog at the foot of the bed on the left, on the right
  the woman typing at an old green-screen computer that lights her in green,
  a cat at the window. When it ends the music stops and the first real FLOWS
  screen opens.
- **O6** Settings shows the live map icon to the right of the vehicle icon
  choices.

## Owner answers (2026-11-13)

1. Method: one waterfall, every item built and wired before any testing. No
   per-item unit tests: one central mutation-driven test strategy with random
   generated inputs, far fewer tests. Two Sonnet 5.5 coders on separate tasks,
   one validating the other; at most two Haiku 5.5 helpers per Sonnet; each
   model is responsible for the one below it (restrict or reset a helper that
   drifts or wastes tokens); recommended effort levels. The coordinator only
   assigns, validates before acceptance, tie-breaks and answers questions.
   No `.assurance` framework (owner 2026-10-12); the land gate is the release
   check.
2. The "hasn't recorded a stop for fuel" pop-up lasts 10 seconds.
3. Wikipedia summaries are fine if Wikipedia makes no claim on FLOWS's profit
   or intellectual property; credit goes in a Sources list under Settings
   (the research step confirms what its licence asks for).
4. Share link: the flows:// link.
5. The walkthrough plays a pop station picked from the device's region, with
   a tiny speaker icon top right to mute it.
6. Terms summary: one Sonnet drafts it from the code banners, the other
   cross-examines it, the coordinator finishes it.
7. Break rule: the federal trucker (FMCSA) rules are the minimum; the DoD
   travel management guidance fills any gaps.
8. Rest stops give the legal answer: Buc-ee's for restrooms only, Love's for
   restrooms and sleeping.
9. Voice: test and enable both "Siri, ... in FLOWS" and an in-app "Hey Flows"
   listener where possible; the in-app listener at least, if Siri cannot.
10. Voices: the six Apple voices; the research step checks whether the app
    can bring them in at install (otherwise: show the ones on the device and
    say how to get the others).
11. Fewer than three legal drive routes: show the ones found and say why.
    Meal windows 7 to 9, 11:30 to 1:30, 5:30 to 7:30 local time. The car is a
    red 1950s convertible drawn without badges or a brand name.

## Owner answers, round 2 (2026-11-13), and what research settled

12. The iPhone, real Siri and CarPlay checks happen after this whole waterfall
    is done, not inside it.
13. **S1 (new item).** Every outside link (Spotify, Apple Music, Smartcar and
    any other key) gets a guided set-up when its button is pressed: the steps
    in plain words, where to get each value (with the link), one text box per
    value FLOWS needs, then FLOWS tests the link and the box turns green only
    when the test passes (red with the reason when it fails). Secrets go to
    the Keychain (`SecureStore`), never to UserDefaults or logs.
14. **V6 (new item).** Apps cannot install or bundle Apple voices
    (research-voice-siri.md 5). When the driver picks one of the six voices
    that is not on the device, FLOWS walks them through getting it (iPhone:
    Settings > Accessibility > Spoken Content > Voices; Mac: System Settings >
    Accessibility > Spoken Content > System voice) and picks it up once it is
    there.
15. **R1 settled.** "Hey Flows" (and "Hey Flow") listens only while FLOWS is on
    screen, on the device. Siri: do the best possible while FLOWS is open,
    including "play something in FLOWS" with Siri asking what to play. Both
    "Flows" and "Flow" are accepted everywhere a name is spoken.
16. **V3 settled.** The point is how text-to-speech says it: one rewrite step
    at the single speech choke point (`VoiceAnnouncer.start`), and the crash
    prompt (`CrashDetectionService.swift:385`) goes through it too.
17. **Wikipedia settled.** CC BY-SA 4.0 makes no claim on FLOWS's profit or
    IP. Credit: a tiny-font line at the end of each summary, plus the Sources
    entry in Settings; plain-text "Wikipedia", no logo. The contact part of
    the User-Agent is decided by the owner at deployment; until then it is one
    named constant, listed under "Open at deployment" below.
18. **Car break rule settled.** Trucks: FMCSA 395.3 (11 h driving, 14 h window,
    30 min after 8 h driving, 10 h off) plus a 2-hour comfort break. Cars:
    a break every 2 hours or 100 miles, whichever comes first, and a "too
    long" warning near 10 hours on the road.
19. **W12 settled ("do your best").** Rest gets a real filter (no train
    stations, no paid lots), the federal Truck Stop Parking points (public
    domain) and OSM rest-area, toilet, shower, scale, hotel and cuisine tags.
    Buc-ee's is never shown as parking; Love's shows "usually allowed, ask the
    store".
20. **Kokoro** is not in this waterfall (see the chat answer of 2026-11-13);
    the Apple voices are the voice.

### Open at deployment (owner)
- Wikipedia User-Agent contact.
- iPhone, Siri and CarPlay checks (CarPlay on a device also needs Apple's
  CarPlay maps entitlement).

## Execution plan

Each phase runs once, for the whole list, and ends with the coordinator's
check. Nothing moves back a phase; what fails at the end becomes the next
cycle's list.

| Phase | Who | Output | Done when |
|---|---|---|---|
| 1 Requirements | Sonnet A (Siri, wake word, voices, spoken text); Sonnet B (break rules, Wikipedia licence, place sources, what the app has now); Haiku do the lookups | `research-voice-siri.md`, `research-rules-sources.md`; this list frozen with one "done" check per item | every item has a check; anything research makes impossible is reported to the owner |
| 2 Design | A: `design-engines.md` (Rust engines + Swift facades); B: `design-screens.md` (planner states, window layout table per screen size, walkthrough). Each reviews the other's | two designs and one frozen list of the facade calls between them | no item is unplaced; the two designs agree on every call |
| 3 Construction | A and B build in their own worktrees (copied from this one with the warm `rust/target`); only build checks, no tests | two branches | each builds; the other Sonnet has read it and found nothing open |
| 4 Integration | coordinator merges; A wires the engines in, B the screens | one tree | all four targets build; Green Bay WI to Superior WI walked on Mac, iPhone and iPad |
| 5 Quality | A builds the central test; B runs the screen sweeps; each checks the other | test, mutation and sweep results | see below |
| 6 Release | coordinator | land gate | gate green, Mac app reinstalled |

**Who owns which files.** A: `rust/`, `apple/FLOWS/Sources/Core/`,
`FLOWSIntents.swift`, and the model state in `FLOWSApp.swift`. B: everything
under `apple/FLOWS/Sources/UI/`, the walkthrough (new folder), and the view
code. A change one needs in the other's file goes through the coordinator.

**Engines (A).** Each is Rust behind a Swift facade, as in the migration:
route variety (three legal drive routes or a reason), the GPS-off planning
fix, stop insertion with re-planning under every limit, fuel reserve points
(yellow at a third left, red at a tenth, through the leg after the
destination), meal windows along the ETA, traffic ahead (go through vs go
around, never off-limits), the break clock (FMCSA minimum, DoD for gaps), the
share link (flows:// encode and decode), the turn-by-turn PDF, the spoken-text
rewriter ("mph" to "miles per hour"), the rest-place rules, and Siri and the
"Hey Flows" listener as far as research allows.

**Screens (B).** Plan Trip and Trip Options, the stop lists and info window,
the printer menu, the GO button, every window size and place in one layout
table, the no-overlap and always-reachable rules, the rest window and bed
countdown with its glow, the traffic and fuel pop-ups, the radio swap and
scroll, one-button-at-a-time while driving, the voice list and "Hear it", and
the four walkthrough screens with their pixel scenes drawn in code (5-second
seamless loops).

**The central test (phase 5).** No per-item unit tests. One Rust test drives
every engine with seeded random inputs (routes, vehicles and limits, tank
levels, stops, traffic, clocks, links) and checks the rules that must always
hold: fuel stops cover the whole trip and the leg after it; no route or
re-route breaks a limit; three routes or a stated reason; meal ovals fall in
their windows; a share link rebuilds the same plan; no spoken line keeps a
unit abbreviation. Then every new Rust rule is changed on purpose, one at a
time, and the test must catch each change (survivors are explained or fixed).
On the screen side, one sweep opens every window and button in random order on
each screen size and checks that no two windows overlap (except Settings over
the gear), that Vehicle Limits or its icon is always on screen, and that each
menu opens in under half a second (measured).

**Needs the owner (cannot be checked here).** Real Siri, CarPlay and the
iPhone itself; signing in to Spotify, Apple Music and Smartcar during the
walkthrough.

## Frozen requirements (2026-11-13)

The "done" checks are frozen in `freeze-A.md` (engines) and `freeze-B.md`
(screens). Where they differ, these coordinator rulings win:

1. **D3** jam speed and delay are estimates from the route's expected time
   and the learned delay; the pop-up and voice say "about".
2. **D4** cars: "too long" warning at 9 h 30 min, hard line 10 h. The `warn`
   state starts at 75% inclusive.
3. **V4** only the FLOWS voice list is trimmed (all six listed, absent ones
   greyed); the device's Personal Voice setting is untouched.
4. **V6** a new voice is picked up on the voices-changed notice or the return
   to FLOWS, whichever is later.
5. **D2** the 6 hours count only time at the Home place.
6. **T1** the 30 s bound is the safety net; design must also find and fix the
   cause of the hang.
7. **S1** Apple Music has no value box (system permission plus one catalog
   call); Smartcar is green only after a completed token exchange.
8. **Pop-ups** (5 s and 10 s) are windows in the W5 sweep, in one pop-up slot
   (`WindowRegistry.popupSlot`, B-owned); at most one shows; a new one
   replaces the old.
9. **P4 PDF** is B's (`UI/TripPDF.swift`) built from A's route steps; the V3
   speech rewrite never changes printed text.
10. New A items, found in review:
    - **E1** Places along the route per kind (Tourist, Fuel, Food, Showers,
      Weigh stations, Hotels, Rest, Truck parking): `PlacesAlongRoute.list`,
      cached per route id, never re-run by a map move; `RestFilter.apply`
      holds the W12 rules; the federal Truck Stop Parking points ship as a
      data table in the tables manifest (date, age limit, checksum).
    - **E2** `WikipediaSummary.get(place)`: 2 to 4 sentences or nothing; only
      the article title leaves the device; the User-Agent contact is one
      named constant (open at deployment).
    - **E3** `WalkthroughRadio.station(region)`: a lawful pop stream for the
      device's region, none from RU/CN/IR/NK; no stream means silent and the
      speaker icon hidden.
    - **E4** `Onboarding.seen/markSeen`, the saved walkthrough answers and
      `TripNeedsDefaults.all` (equal to the Settings defaults); any stored
      answer goes through `SecureBehaviorStore` and `erase()` where it is
      behaviour.
11. Shared calls are the list at the end of `freeze-A.md` plus
    `WalkthroughRadio.station` and `WindowRegistry.popupSlot`. Design may add
    a call only by listing it in both design files.

## Owner addition during design (2026-11-13)

Owner: "let's hold on Kokoro for this waterfall cycle and do the prior plan
with Apple voices. But use the public CMUdict to improve our Apple voice
pronunciation." Research: `docs/plans/research-kokoro-licence.md`.

12. **Kokoro** stays out of this cycle (item 20 stands). Apple voices only.
13. **V7, CMUdict pronunciation (A owns the engine, B the credit line).**
    - Source: a pinned copy of the CMU Pronouncing Dictionary (BSD-style
      licence, licence text shipped with it), in the tables manifest with
      date and checksum, last known good. Read as a read-only table; no
      download at run time.
    - Use: after the V3 rewrite, each name word in a spoken line (place,
      road and town names; capitalised words not on a common-word list)
      that CMUdict knows gets its IPA through
      `AVSpeechSynthesisIPANotationAttribute` on the utterance's attributed
      string. A small hand table of names wins over CMUdict. Common words
      are left to the Apple voice.
    - Never changes the words: the plain text of the spoken string equals
      the V3 output exactly, and printed or shown text is never touched.
    - Fails safe: a word not found, a table that will not open, or a voice
      that ignores the attribute means plain text, as today.
    - Credit: one line in Settings, Sources (B).
    - Owner listens on the iPhone with the other device checks.
