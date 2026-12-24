# Freeze A: "done" checks, engines half (Sonnet A, 2026-11-13)

Items: T1 T2 T3 P2 P5 P9 P10 P11 D1 D2 D3 D4 V3 V4 V5 V6 R1 S1.
Sources: the plan (list, answers 1-20), research-voice-siri.md,
research-rules-sources.md. Owner file names were found by two Haiku lookups;
I spot-trusted them, so the design phase must re-read each before relying on
a line number. "Central test" = the one seeded-random Rust test plus its
mutation pass (plan, phase 5). Paths are under apple/FLOWS/Sources unless
they start with rust/.

## Routing bugs

- **T1** done when: with location off or unknown, a Green Bay WI to Superior
  WI plan ends in at least one route or a plain-words error within 30 s, and
  `PlannerPanel.isWorking` and `RouteService.isPlanning` are both false at
  that point on every exit path (success, throw, cancel, timeout). Checked
  by: walk (Mac, iPhone, iPad sims, location off) plus central test of the
  planner's state machine (random fail/slow/never-answer providers; the
  state is never "planning" after the 30 s bound). Engine:
  UI/PlannerPanel.swift `plan()` (B's file; fix is a time bound and a
  guaranteed clear in Core/RouteService.swift `planRoutes` + Core, so A owns
  the bound). Risk: root cause not yet found; the 30 s bound is the safety
  net, the cause is still to be located and fixed in design.
- **T2** done when: with 3 or more routes on the map, the selected route's
  stroke is drawn above every grey route at every crossing and overlap, on
  Mac, iPhone and iPad sims, and stays above after the selection changes.
  Checked by: screen sweep (select each route in turn, sample pixels where
  routes overlap). Engine: UI/ContentView.swift `mapLayers` (order of
  `grayAlternates` before `riskStrokedRoute`); A names the rule, B draws.
  Risk: the code comment says MapKit gives no z-order guarantee between
  sibling polylines, so the sweep may fail even in the right order; fallback
  is drawing the selected route as the last sibling and re-keying the layer
  on selection.
- **T3** done when: with limits on and a trip where the plain request returns
  fewer than 3 legal drive routes, FLOWS runs extra searches (via-point
  detours, at most 6 extra requests per plan) until 3 legal drive routes
  exist or the search is exhausted; each route passes `RouteFilter.passes`
  for every limit; if fewer than 3 are found the screen says why in one
  plain sentence (answer 11). Rail and ferry stay at one each. Checked by:
  central test (random routes and limits: every returned route passes
  every limit; count is 3 or a stated reason; never more than 5 shown) and
  walk (Green Bay to Superior with a low height). Engine: Core/RouteService.swift
  `planRoutes` plus rust/flows-core/src/vehicle_policy.rs (`passes_*`),
  new Rust module `route_variety` behind a Swift facade. Risk: Apple
  returns few alternatives; getting a third legal road may need synthetic
  via-points, which is slow and can fail.

## Planner menu

- **P2** done when: `RouteFilter` no longer lists Avoid traffic or Tourist
  stops in the planner chips (the other chips unchanged); every plan and
  every re-plan applies the traffic allowance (0.3) and every vehicle limit
  with no switch to turn them off; Tourist stops is reachable only from Trip
  Options. Checked by: central test (no plan result exists that violates a
  limit or the allowance, with random filter sets) and screen sweep (chip
  list). Engine: Core/RouteService.swift `RouteFilter`, FLOWSApp.swift
  `toggleFilter`; B removes the chips in UI/RouteChoicesView.swift.
- **P5** done when: encode then decode of any plan (start, end, up to 20
  stops, vehicle limits, route choice) gives an equal plan for 1,000 seeded
  random plans; a link is a `flows://plan?...` URL under 2,000 characters
  (more stops are dropped with a notice); a bad or hostile link (wrong
  version, too long, NaN coordinates, over 20 stops) is refused with a plain
  message and changes nothing; tapping a link opens FLOWS and shows the plan
  for review before any route runs. Checked by: central test (round trip +
  mutation of each field) and walk (open a link with `xcrun simctl openurl`
  on the Mac and iPhone sims). Engine: new rust/flows-core/src/share_link.rs
  + Swift facade Core/ShareLink.swift; `.onOpenURL` in FLOWSApp.swift
  (today it handles only `flows://smartcar`). Risk: share link carries
  vehicle limits: no name, no plate, no contacts; list the exact fields in
  design.
- **P9** done when: the engine returns yellow points at the distance where
  one third of the tank or charge remains and red points at one tenth,
  along the route, for the whole trip and the leg from the destination to
  its nearest station; each picked station moves the next yellow/red; with
  stops that do not cover the trip the short-fuel warning fires and lasts 5
  s with the plan's exact words. The estimate uses: current level, maker
  range, maker highway and city economy, learned efficiency, highway/city
  share, traffic fuel loss, and the random test proves: each point is
  never past the true empty point, points move monotonically forward after
  each pick, and removing any input changes the answer. Checked by: central
  test + mutation (each input), screen sweep (line, icon colour, border:
  white at night, black by day). Engine: new rust/flows-core/src/fuel_points.rs
  + Core/FuelWarning.swift facade; existing `flows_long_trips_fuel_level`,
  Core/RoadEfficiencyLearning.swift. Risk: "fuel lost in traffic" has no
  existing model; design must define it from route delay and idle burn.
- **P10** done when: for any ETA sequence the meal ovals fall inside local
  windows 7:00-9:00, 11:30-13:30, 17:30-19:30 (local time at the place of
  the ETA, across time zones); an oval is absent when the driver is not
  within a window during the trip; the three lists are Breakfast, Lunch,
  Dinner, each with the places inside its oval; with Meal timing off, a
  named search returns matches along the route (green stars) and an empty
  search returns cuisine buttons. Checked by: central test (random start
  times, routes, time zones: every oval inside its window) and screen sweep
  (B). Engine: new rust/flows-core/src/meal_windows.rs + Core/MealWindows.swift;
  places from Core/POIService.swift (Food). Risk: time zone at each ETA
  point needs a lookup; no zone table exists in the engine list.
- **P11** done when: typing or speaking any place (on or off the route, up
  to 300 km away) returns a re-plan through it whose every leg passes all
  vehicle limits, shown on the map within 20 s, or a plain reason if no
  legal route exists; existing stops and order are kept; the added stop is
  never silently dropped. Checked by: central test (random stops and
  limits: every leg legal, stop included) and walk (Green Bay to Superior
  via Wausau, a low-bridge limit). Engine: FLOWSApp.swift `addStop` and
  `addToTrip` (today it plans a hop then a continuation; the legal-limit
  check on both parts is new), Core/POIService.swift `namedStops`. Risk:
  planning state (Planning vs navigating) uses two paths; both must obey
  limits.

## Driving

- **D1** done when: the fuel line crossing with no recorded fuel stop shows
  the pop-up with the plan's exact text for 10 s (answer 2) and four wide
  buttons 10%, 33%, 50%, 75% coloured red, yellow, yellow-green, green;
  a press sets the live fuel level (`VehicleProfile.setFuelLevel`) to
  that value exactly as the "Did you fill up" Yes does and closes the
  pop-up; no second pop-up for the same line; lines persist while driving.
  Checked by: central test (random crossings: pop-up count is at most 1 per
  line, level set equals the pressed value) and walk (sim GPX drive).
  Engine: FLOWSApp.swift `updateFuelWarning`, `answerRefuelPrompt`; screens
  by B (UI/AlertBanners.swift).
- **D2** done when: for an electric vehicle with no readable charge (Smartcar
  not linked or the read fails), after more than 6 hours (counted from the
  last time the car was driven or the phone was at the Home place) the
  next trip start asks "was the car charged"; the answer sets the level;
  it never asks for gas cars, when Smartcar reads a charge, or at 6 h or
  less. Checked by: central test (random timelines: asks if and only if
  the rule). Engine: new Core/ChargeAsk.swift + Rust rule in
  rust/flows-core; store inside `SecureBehaviorStore` and `erase()`.
  Risk: no home-dwell timer exists today (Haiku lookup); only home place
  times may be kept, wired into the nine-store erase promise.
- **D3** done when: given a route with a jam ahead, the pop-up (5 s) and
  voice use the plan's exact sentence with minutes to the jam, jam speed in
  mph and delay in minutes, each whole numbers; FLOWS re-routes only when
  the faster road saves at least the threshold in Core/FasterRoutePolicy.swift
  after weighing side-road traffic, the jam speed and the learned clearing
  time, and never onto a road that fails any limit. Checked by: central
  test (random jams, alternatives, limits: chosen route is legal and not
  slower than staying; no re-route when equal) and walk. Engine:
  Core/FasterRoutePolicy.swift, Core/TrafficLearning.swift,
  FLOWSApp.swift `evaluateFasterRoute`, new rust fn `traffic_choice`.
  Risk: no jam-speed or clearing-time estimate exists; MapKit gives route
  times, not segment speeds (see Impossible or changed).
- **D4** done when: the break clock follows answer 18. Trucks: 395.3 (11 h
  driving, 14 h window, 30 min break after 8 h driving, 10 h off) plus a
  2-hour comfort break. Cars: break due at 2 h or 100 miles, whichever
  first, "too long" warning at 9 h 30 min on the road with the hard line at
  10 h. The warning pop-up shows 5 s with the plan's words; the clock
  reports a `warn` state at 75% of the time before a rest is due and `due`
  after, for B to breathe yellow then red. Checked by: central test (random
  driving logs: no schedule lets a truck pass 8 h without 30 min, 11 h, or
  14 h; cars flagged at 2 h or 100 mi) and mutation of each constant. Engine:
  rust/flows-core/src/trip_vehicle.rs (HOS constants; the 14 h window
  clock is new), Core/CrashLogic.swift `HOSRules`, Core/TripNeeds.swift.
  Risk: DoD figures for cars are unconfirmed in research; the owner chose
  them in answer 18, so they are frozen as defaults.

## Voice

- **V3** done when: `SpokenText.expand` is called in `VoiceAnnouncer.start`
  and for the crash prompt (`CrashDetectionService.swift:385`), and no line
  that reaches `AVSpeechUtterance` keeps a bare unit: mph, mi, km, ft, min,
  hr, kt, St, Rd, Ave, Blvd, Hwy, I-94 ("Interstate 94"), US-12, SR-,
  degree sign; "St" before a name is "Saint". 10,000 seeded random lines
  (numbers, units, roads) leave none of them; "miles per hour" reads for
  "mph". Checked by: central test + mutation (each rule). Engine: new
  rust/flows-core/src/spoken_text.rs + Core/SpokenText.swift facade (Swift
  String rules, per the `swift_text` convention). Risk: MapKit supplies the
  turn text, so road names are not controlled; St/Saint stays a rule.
- **V4** done when: the voice list holds only Tessa (en-ZA), Moira (en-IE),
  Karen (en-AU), Samantha (en-US) as female choices in that order and
  Daniel (en-GB), Rishi (en-IN) as male choices in that order; each uses
  its best installed quality (premium, enhanced, default); with none of the
  six installed the default voice speaks and the list says so; "Hear it" is
  B's button. Checked by: central test (random installed-voice lists: the
  chosen voice is the first present in the order, best quality) and walk.
  Engine: Core/SpeechVoiceRules.swift, Core/VoiceAnnouncer.swift
  `installedVoices`. Risk: "removes every other voice" must keep the
  Personal Voice switch separate; see changed list.
- **V5** done when: `retuneTarget` moves the station only while the playing
  station is a weather relay or while FLOWS is monitoring a weather
  station; it never starts audio and never moves a music, talk or paused
  station, nor a hand-picked one. Checked by: central test (random
  states: moves only in the allowed set). Engine: Core/TruckerRadio.swift
  `followsTheDrive`, Core/RadioTuning.swift `mayFollow`. Risk: "FLOWS
  itself monitors one" has no flag found; design must name it.
- **V6** done when: choosing one of the six voices that is absent shows the
  steps for that platform (iPhone: Settings > Accessibility > Spoken
  Content > Voices; Mac: System Settings > Accessibility > Spoken Content >
  System voice), and when `availableVoicesDidChangeNotification` fires
  after the user installs it, FLOWS picks it up within 5 s without a
  restart. Checked by: central test (the pick rule with changing
  installed lists) and walk (Mac sim). Engine: Core/SpeechVoiceRules.swift,
  Core/VoiceAnnouncer.swift; screen by B. Risk: simulators may have no
  premium voices to download; owner after waterfall on a real device.

## Siri and wake phrase, links

- **R1** done when: (a) the in-app listener opens only while FLOWS is on
  screen, on the device (`requiresOnDeviceRecognition`), restarts under 60
  s, and closes on background; (b) the matcher accepts "hey flows" and "hey
  flow" (with or without a leading filler word) and rejects 1,000 random
  non-matching phrases, "Flows" and "Flow" accepted everywhere a name is
  spoken; (c) the text after the phrase goes to the existing music ask;
  (d) "Hey Siri, play something in FLOWS" still asks what to play and plays
  it. Checked by: central test (matcher, random phrases) and walk (Mac sim:
  mic permission, listener on/off); real Siri owner after waterfall (answer
  12). Engine: new Core/WakePhraseListener.swift + matcher in
  rust/flows-core; FLOWSIntents.swift `PlayMusicSearchIntent`. Risk: App
  Review 2.5.4 and the usage strings that say "never in the background";
  strings must change.
- **S1** done when: pressing the Spotify, Apple Music or Smartcar button
  (and any other key button) opens a guided set-up: plain-word steps, the
  link to each value, one box per value; FLOWS tests the link on Test and
  the box turns green only on a pass and red with the reason on a fail;
  every secret is in `SecureStore` and appears in no log or UserDefaults
  (grep of logs after a run). Checked by: central test (random good/bad
  values: green iff the test passed; no secret in the log text) and walk.
  Engine: new Core/KeySetup.swift over Core/SecureStore.swift,
  Core/SpotifyRemote.swift, Core/SmartcarLink.swift; screens by B. Risk:
  see changed list for Smartcar and Apple Music.

## Impossible or changed

1. **D3 jam speed and clearing time.** No source for either exists in the
   app, and MapKit's route object gives total expected vs typical time, not
   speed per segment. Source: lookups of TrafficLearning.swift and
   FasterRoutePolicy.swift. Change: compute jam speed from the delay along
   the stretch (distance divided by expected time) and clearing time from
   TrafficLearning's learned delay; say "about". Needs the owner's OK that
   the numbers are estimates, not measured speeds.
2. **S1 Smartcar green.** A client ID and secret cannot be proven by themselves;
   Smartcar needs the full sign-in through flows://smartcar. Change: the box
   goes green after a completed token exchange, not on entry. Apple Music
   has no key: its check is the system authorisation and one catalog call.
3. **R1 Siri free text.** "Hey Siri, play Taylor Swift in FLOWS" in one
   sentence cannot work (research-voice-siri.md section 1); the frozen
   check is the two-step ask. The iOS 27 schema route is tested after the
   waterfall on a device (answer 12).
4. **T1** cause unknown; the check is on the outcome, not the cause.
5. **V4 wording.** "Every other voice is removed" is read as removed from
   the FLOWS list; the Personal Voice switch stays. If the owner means
   that too, say so.
6. **D4 "near 10 hours".** I fixed it at 9 h 30 min; needs the owner's OK.
7. **P9 5-second warning, D1 10-second pop-up** keep the owner's numbers.

## Review of B (read docs/plans/freeze-B.md; B's file not edited)

Gaps (items with no check in either file, or a check that needs the other half):
1. **T1, T2, P2 screens.** B has no block for the Planning spinner, the
   selected-route z-order or removing the Avoid traffic chip (B's P3 only
   mentions the old Tourist stops toggle). Both of my blocks name UI files,
   so B must add them or the coordinator must assign them.
2. **P9, P10, D1, D3, D4 screens.** Fuel lines and icons, meal ovals and the
   three lists, the four-button fuel pop-up, the traffic pop-up and the
   breathing rest window have no B check. W11 covers only the rest icon.
3. **Pop-ups versus W5/W6.** My 5 s and 10 s pop-ups are windows. B's sweep
   must say if they are exempt from the no-overlap rule or sit in the
   registry; today it says only Settings may cover another window.
4. **O3/O4 data.** B reads "official defaults A lists", the install flag and
   saved answers from an A store. I have no A item for them; they need one
   (A owns the store, defaults equal Settings defaults).

Contradictions with my checks:
- **V6 timing.** B: picked up only after the driver returns to FLOWS. Mine:
  within 5 s of the voices-changed notice. Use B's wording: 5 s after the
  notice or the return to the foreground, whichever is later.
- **V4 absent voices.** B greys the absent voice in the list; mine said the
  list "says so". Take B's: all six listed, absent ones greyed.
- **S1 boxes.** B: one box per value A lists. Apple Music has no value (my
  impossible 2). The facade must return an empty list there; the Connect
  button then shows only the Test result.
- **W11 versus D4.** B shows distance ("Rest in X mi") and minutes only at 99
  or fewer. My clock is time based and also warns at 75%. Both fit if A's
  clock returns minutes and miles to rest; boundary 99/100 minutes stays B's.
- **Line count.** This file runs past the 150-line brief; the coordinator
  may cut Risk lines first.

Facade calls both halves share (A builds, B calls):
- `ShareLink.encode(plan) -> URL`, `ShareLink.decode(url) -> Plan | Refusal(reason)` (P4, P5).
- `LinkSetup.fields(service) -> [Field{name, whereToGetURL}]`, `LinkSetup.test(service, values) -> Pass | Fail(reason)` (S1, O3).
- `VoiceChoices.list() -> [Voice{id, name, installed}]`, `VoiceChoices.refresh()`, and the voices-changed notice (V4, V6).
- `RestClock.state(log, vehicle) -> {phase: ok|warn|due, minutesToRest, milesToRest}` (D4, W11).
- `FuelPoints.compute(route, vehicle, stops) -> [Point{distance, colour}] + shortFuelWarning` and the pop-up answer call `FuelLevel.set(percent)` (P9, D1).
- `MealWindows.ovals(route, start) -> [Oval{meal, from, to}]` (P10).
- `PlacesAlongRoute.list(kind, routeID)` cached per route, plus `RestFilter.apply` and `WikipediaSummary.get(place)` (P7, P8, P12, W12).
- `Onboarding.seen/markSeen` and `TripNeedsDefaults.all` (O1, O3, O4).
- `SelectedRouteOrder` (T2): A returns the draw order; B draws it last.

## Owner addition: V7 (2026-11-13, during design)

- **V7** done when: every ARPAbet phoneme (39) and stress mark (0, 1, 2)
  maps to one IPA string; a pinned CMUdict copy with its licence sits in
  the tables manifest (date, checksum) and loads as a read-only table;
  `SpokenText.pronounce(line) -> [(range, ipa)]` marks only name words
  (capitalised, not on the common-word list, found in the hand table or
  CMUdict, hand table first); `VoiceAnnouncer` and the crash prompt build
  the utterance from an attributed string with
  `AVSpeechSynthesisIPANotationAttribute` on those ranges; the string's
  plain text equals `SpokenText.expand(line)` exactly. 10,000 seeded random
  lines: no common word gets IPA, plain text unchanged, every range lies on
  word bounds. A missing table or word gives plain text. Checked by: central
  test + mutation (each phoneme row, the stress rule, the name rule, the
  hand-table-first rule). Engine: rust/flows-core/src/pronounce.rs + the
  `SpokenText` facade. Risk: which Apple voices honour the IPA attribute is
  not documented per voice; design checks Samantha, Karen, Moira, Tessa and
  the male choices on the Mac, and the owner listens on the iPhone.
