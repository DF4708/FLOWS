# Design: engines (Sonnet A), 2026-11-13

Scope: T1 T2 T3 P2 P5 P9 P10 P11 D1 D2 D3 D4 V3 V4 V5 V6 R1 S1 E1 E2 E3 E4.
Rulings in "Frozen requirements" win over freeze-A. Files and functions are
cited by name. I read the T1 path, `VoiceAnnouncer.start`,
`CrashDetectionService.speak`, `.onOpenURL`, `PlannedRoute` and
`RouteFilter` myself; the rest come from Haiku reads of the named functions,
so construction re-reads each function before editing it.

## 0. Conventions every module follows

- Rust: a pure module `rust/flows-core/src/<m>.rs` (`forbid(unsafe_code)`), a
  forwarder `rust/flows-bridge/src/<m>.rs` wrapping each call in `contain(fallback, ..)`,
  and a Swift facade `Core/<Name>.swift` with no arithmetic. New Swift files
  also go in `apple/project.yml`.
- Encodings: dense `&[f64]` slots (NaN = absent); strings U+001F-joined plus
  `&[i64]` lengths (`split_texts`, `RustTextColumn`); a position or code
  returned for keys. The facade returns the empty answer before any call with
  an empty list (never an empty buffer). Rust never returns an empty
  `String` (read text with `RustStringRef.text`); text is returned as a
  count or code and Swift owns the words. `&str` arguments are Swift `String`s.
- No `String(format:)`; zero unsafe outside `Core/Islands`; the mic tap reuses
  `Islands/SpeechAudioFeed.swift`. Network goes through `ThrottledNet.fetch`
  (Overpass through `LiveHazardFeedFetcher.overpassElements`). No new package.
- Every new behaviour store: `SecureBehaviorStore` + its own `erase()` + one
  line in `AppModel.eraseEverythingLearned()` (and a `shred`).
- Fails closed: no planning path, re-route, voice command or link starts
  driving. GO or a spoken yes (`acceptTripOffer`, existing) is the only start.
  Unknown limit data keeps today's rule (never excludes a road) but the card
  says "not checked".
- Fixed rule constants live in the Rust module as `pub const`, named in
  section 24 (mutation targets).

## 1. T1 Planning hang (cause found)

**Cause.** The journal `flows_diag.log` (Mac container, 2026-11-13T02:41:12Z)
holds the only typed-start plan: `[plan] start: source=typed` and no
`geocoded start and destination` ever follows (the next plan is 3 min later).
With GPS off the start is typed, so `PlannerPanel.plan()` takes the `else`
branch: `async let fromF = resolve(source..)` and `await resolve(destination..)`
run at the same time, both into `RouteService.geocode`, which uses ONE shared
`private let geocoder = CLGeocoder()` (RouteService.swift:530,550). A
CLGeocoder serves one request at a time; the second cancels the first. The
GPS-on branch geocodes only the destination (one request), which is why only
GPS-off hangs. The cancelled call falls into the `MKLocalSearch` fallback
with `near == nil` (no region, GPS off). Nothing in the chain has a deadline
(geocode, `MKLocalSearch.start`, `MKDirections.calculate`, and the `async let`
profile requests that must finish before `planRoutes` returns), so one call
that never answers keeps `isWorking` and `isPlanning` true forever (both
clear only by `defer` on return). Confidence: the branch is proven by the
journal (1 sample); which `await` stalls is not. Construction proves it first
by adding step markers, then fixes all of it.

**Fix.**
1. `RouteService.geocode`: a new `CLGeocoder()` per call (no shared instance),
   so both lookups may run together.
2. `Deadline.race(seconds, work)` (Swift, `Core/Deadline.swift`): `work` runs in
   an unstructured `Task`; a one-shot gate resumes the caller with the first
   of result or timer; the loser is cancelled but not awaited (a task group
   would wait for a call that ignores cancellation). Bounds: each geocode 10 s,
   `MKLocalSearch` 8 s, `MKDirections` standard 20 s, other profiles 8 s
   (best effort, result dropped on timeout), whole plan 30 s.
3. `planRoutes`: the three `async let` become bounded tasks via `Deadline`.
4. State machine (Rust `plan_run.rs`, so the central test can drive it):
   `Idle -> Resolving -> Routing -> Presenting -> Done | Failed(reason) | TimedOut`.
   `fn flows_plan_run_next(state: i64, event: i64, elapsed_ms: f64) -> i64`;
   events: resolved, routed, failed, tick. Rule: any state with
   `elapsed_ms >= 30_000` goes to `TimedOut`; terminal states never leave.
   `PlanRun` (Swift) drives it and always clears `isWorking`/`isPlanning`.
5. Failure text (plain words): "Planning took too long. Check your internet
   and try again." The 30 s bound is the safety net; steps 1 to 3 are the fix.
Files: `RouteService.swift` (`geocode`, `planRoutes`, `RouteError`), new
`Core/PlanRun.swift`, `Core/Deadline.swift`; `FLOWSApp.swift` `AppModel.plan(from:to:)`,
`planToFavorite`; `UI/PlannerPanel.swift` `plan()` and the favourite chip
(B's file: it calls `PlanRun.run`, see Shared calls).

## 2. T2 Selected route on top

Rust `route_variety::flows_route_variety_draw_order(count: i64, selected: i64) -> Vec<f64>`
returns the indices, selected last, others in stable order. Facade
`RouteVariety.drawOrder(count:selected:) -> [Int]`. B draws in that order
and re-keys the map layer when the selection changes (MapKit gives no
z-order between siblings). Files: `Core/RouteVariety.swift`; B:
`UI/ContentView.swift` `mapLayers` (the `.choosing` block).

## 3. T3 Three legal drive routes

Rust `route_variety.rs`:
- `flows_route_variety_legal(facts: &[f64], n: i64, limits: &[f64]) -> Vec<f64>`;
  facts per route (8 slots): min clearance m, max grade %, min weight limit
  lbs, has highways, has tolls, congestion ratio, eta s, distance m; limits
  (5 slots): rig height m, rig weight lbs, max grade %, avoid highways,
  traffic allowance. Returns 1/0 per route; calls the existing
  `vehicle_policy::{passes_clearances, passes_grade, passes_weight_limits}`.
- `flows_route_variety_next(legal: i64, extra_used: i64, flavours_left: i64) -> i64`:
  0 = enough, 1 = try next request flavour, 2 = try a via detour, 100 =
  stop, searched out, 101 = stop, budget spent. `WANT = 3`, `MAX_EXTRA = 6`,
  `SHOW_CAP = 5`.
- `flows_route_variety_via(from_lat, from_lon, to_lat, to_lon, attempt: i64, seed: u64) -> Vec<f64>`:
  one via point (lat, lon): the mid-way point pushed sideways by 8%, 15%, 25%
  of the trip length, alternating sides, never over 80 km.
Swift `RouteVariety.plan(...)`: wraps `RouteService.planRoutes`; the pool is
standard alternates + avoid-highways + toll-free + avoid-both, then via
detours (two `MKDirections` requests joined into one `PlannedRoute`, new
`PlannedRoute.tail: SharedMapRoute?` and one `joined` accessor so distance,
ETA, steps, clearances, grade and weights read the whole). Legality is judged
after each candidate's existing enrichment, so every shown drive route passes
`RouteFilter.passes` for the vehicle limits. Fewer than 3 legal: show those
found and say why in one sentence from the code (`searchedOut`, `budgetSpent`,
`onlyN`). Rail and ferry stay at one each (`RaptorEngine`/`ferries.rs`, no change).
Risk: the joined route touches every reader of `PlannedRoute.route`; if that
is too big the fallback is the four request flavours only (2 to 3 routes,
stated reason), which the owner accepted in answer 11. Files: `RouteService.swift`
(`planRoutes`, `PlannedRoute`, `RouteFilter`), `FilterLimits.swift`
(`judgingLimits` feed), `FLOWSApp.swift` (`filterLimits`, `plan`, `present(routes:)`).
Fails closed: a route that breaks a limit never reaches the list as a choice;
the "Closest match" card keeps today's wording and says which limit it breaks.

## 4. P2 Always-on traffic, Tourist stops moved

`RouteFilter` loses `.avoidTraffic` and `.tourist`. The traffic rule is ported
bit-for-bit from `avoidsTraffic`/`trafficAllowance` (0.3) into
`route_variety::flows_route_variety_keeps_traffic(ratios: &[f64], highways: &[f64], n: i64, idx: i64) -> i64`
and runs in every plan and re-plan (`legal` includes it; frozen fixture from
the old Swift). Stored filter sets decode with unknown names ignored
(migration). Tourist pins move to E1 `.tourist`. Files: `RouteService.swift`,
`FLOWSApp.swift` (`routeFilters` default, `toggleFilter`, the tourist pin
branch). B removes the two chips (`RouteChoicesView.filterChips`).

## 5. P5 Share link

Rust `share_link.rs`: `flows_share_link_encode(nums: &[f64], names: &str, lens: &[i64], count: i64) -> String`;
`flows_share_link_decode(link: &str) -> Vec<f64>` (slot 0 status: 0 ok,
1 version, 2 too long, 3 bad number, 4 too many stops, 5 malformed; then the
dense plan); `flows_share_link_names(link: &str) -> String` (one `-` when none).
Form `flows://plan?v=1&s=lat,lon&e=lat,lon&w=lat,lon;..&n=<names>&l=<limits>&r=<route>`,
5 decimals, names percent-encoded, at most 20 stops, under 2,000 characters
(extra stops are dropped and the notice says so). Limits carried: rig height,
weight, grade, avoid-highways; never a name, plate or contact. Decode refuses
unknown version, duplicate keys, NaN or out-of-range coordinates, over 20 stops.
Swift `Core/TripShareLink.swift`: `SharedPlan`, `TripShareLink.encode`, `TripShareLink.decode -> ShareDecode`.
`.onOpenURL` routes by host: `smartcar` as today, `plan` to
`AppModel.openSharedPlan(_:)`, which fills the planner for review. Link
limits are shown as proposed and applied only when the driver accepts them;
the route never runs without GO. Files: `FLOWSApp.swift` (`.onOpenURL`, new
`openSharedPlan`), new `TripShareLink.swift`; `project.yml` already has scheme `flows`.

## 6. P9 Fuel lines

Rust `fuel_points.rs`:
- `flows_fuel_range_miles(inp: &[f64]) -> f64`; slots: tank (gal or kWh),
  level 0..1 (NaN = unknown, treated as 1 only when a fill is recorded),
  maker range, maker highway mpg, city mpg, learned efficiency factor,
  highway share 0..1, traffic loss 0..1, reserve miles. Range =
  level x tank x blended economy x learned x (1 - traffic loss); blended is
  the harmonic mean `1 / (h/hwy + (1-h)/city)`; with no economy the maker
  range is used. Traffic loss = delay/trip x `TRAFFIC_IDLE_RATIO` (reuses the
  idle-burn constant of `VehicleProfile.fuelFractionAfter`).
- `flows_fuel_points(trip_miles: f64, dest_to_station_miles: f64, full_range: f64, cur_range: f64, stops: &[f64], n: i64) -> Vec<f64>`:
  `[status, shortfall_miles, count, (mile, colour, leg) x count]`. Yellow at
  remaining = 1/3, red at 1/10 of a full tank (`YELLOW = 1/3`, `RED = 1/10`).
  A station only counts if it lies before that leg's red point; after each
  stop the next leg restarts at a full tank. Covered means the last leg
  reaches the destination AND the nearest station beyond it. Status 1 gives
  the shortfall and triggers the 5-second warning with the plan's text.
Swift `Core/FuelPoints.swift`; `FuelWarning` (in-drive "last chances" voice)
keeps its own bands (a frozen oracle), so the new thresholds are not
mixed in. Inputs from `VehicleProfile`, `RoadEfficiencyLearning`, maker
tables. Files: `FuelWarning.swift` (new `shortFuelText`, `shortFuelSeconds = 5`),
`FLOWSApp.swift` (new `fuelPoints`, recomputed on every pick/remove of a
station and on route change), `VehicleProfile.swift` (read only).
Risk: "fuel lost in traffic" has no model today; `TRAFFIC_IDLE_RATIO` is mine.

## 7. P10 Meal ovals

Rust `meal_windows.rs`: `flows_meal_windows(eta_s: &[f64], utc_off_s: &[f64], n: i64) -> Vec<f64>`
returns per meal `[meal, from_index, to_index]` where the sample's LOCAL time
(ETA + offset) lies in 7:00-9:00, 11:30-13:30, 17:30-19:30 (`MEALS` table).
Local offset: Rust `time_zones.rs` (Natural Earth time-zone polygons, public
domain, shipped table; offset by US/Canada DST rule); outside the table
coverage Swift passes the device offset and the card says so. Swift
`Core/MealWindows.swift`: `MealWindows.ovals(route:start:) -> [MealOval]`;
the three lists come from `PlacesAlongRoute.list(.food, ..)` filtered to the
oval. Meal timing off: named search and cuisine buttons unchanged
(`POIService.chooseFood`). Files: `POIService.swift`, `FLOWSApp.swift`
(`mealOvals` published). Risk: zone coverage outside North America.

## 8. P11 Add stop anywhere

`AppModel.addStop(_ item: MKMapItem)` today plans two hops with no legality
check. Change: both new hops go through `RouteVariety.planLegs(...)`; every
leg must pass `legal`; none legal -> `AddStopResult.noLegalRoute(reason)`,
and the route stays as it was (fails closed, no silent drop; the Bool return
becomes `AddStopResult`). Typed or spoken text resolves through
`POIService.namedStops` and `DestinationSearch`, up to 300 km (`MAX_OFF_ROUTE_KM`),
bounded by `Deadline` 20 s. Existing stops and their order are kept. Files:
`FLOWSApp.swift` (`addStop`, `addToTrip`), `FLOWSIntents.swift` (`AddPlaceStopIntent`
reads the result), `FLOWSSchemaIntents.swift` (`updateNavigationWaypoints`).

## 9. D1 Fuel line crossed with no stop

Rust `fuel_points::flows_fuel_crossed(prev_mile: f64, cur_mile: f64, marks: &[f64], handled: &[f64], n: i64) -> i64`
(index of the first unhandled line crossed, or -1). Swift
`AppModel.updateFuelLines(fix:)` runs on each fix: crossed and no refuel
recorded since the previous line (`lastFuelStopMile`) sets
`fuelPrompt: FuelPrompt?` (`lineIndex`, `colour`, `visibleSeconds = 10`). The
four buttons call `answerFuelPrompt(percent: Int)` (10, 33, 50, 75), which
calls the existing `answerRefuelPrompt(didFill: true, levelNow: pct/100)` and
recomputes the lines. A line is handled once (no second pop-up). Unanswered:
the level estimate is unchanged (conservative). Files: `FLOWSApp.swift`
(`updateFuelWarning`, `answerRefuelPrompt`, `arrivedAtGasStop`).

## 10. D2 Electric: was it charged?

Rust `charge_ask.rs`: `flows_charge_should_ask(is_ev: i64, readable: i64, home_dwell_s: f64, asked: i64) -> i64`
(asks only if EV, charge unreadable, dwell strictly over `HOME_DWELL_ASK_S = 21_600`,
not yet asked this departure); `flows_charge_dwell(arrived_home_at: f64, now: f64, at_home_now: i64) -> f64`
(0 unless the car is at Home both at arrival and now). Home dwell needs no
background tracking: the trip-end fix near Home (within `HOME_RADIUS_M = 150`,
Home = `Favorites` home or `EverydayPlaces.homeAnchor`) stores
`arrivedHomeAt`; the next use measures from it. Swift `Core/ChargeAsk.swift`
with `ChargeAskStore` (SecureBehaviorStore, `erase()`, wired). Smartcar
readable = `SmartcarLink.refreshData` returned a charge in the last 15 min.
Prompt "Was the car charged while it sat at home?": Yes sets the level to at
least `CHARGED_LEVEL = 0.80` (my default, owner to confirm; a higher guess is
unsafe), No changes nothing. Files: `FLOWSApp.swift` (trip end, app active,
`startTrip`), `SmartcarLink.swift` (read only), `VehicleProfile.setFuelLevel`.

## 11. D3 Traffic ahead

Rust `traffic_ahead.rs`:
- `flows_traffic_jam(expected_s: f64, typical_s: f64, route_m: f64, learned_delay_s: f64) -> Vec<f64>`
  `[jam_mph, delay_min, clear_min]` (NaN = unknown). Estimates (ruling 1):
  free speed = route_m/typical_s, `jam_mph = free / (expected/typical)`,
  delay = expected - typical, with the learned delay when the router gives
  none; clearing from `TrafficLearning.predictedDelayMinutes` scanned in
  15-minute steps to 120 until it falls under 25% (`CLEAR_FRACTION`). The pop-up
  and voice say "about".
- `flows_traffic_choose(through_s: f64, around_s: f64, around_legal: i64, clear_s: f64, to_jam_s: f64, min_save_s: f64) -> i64`:
  0 stay, 1 offer the way around. The jam counts as zero when it clears before
  we reach it (`clear_s < to_jam_s`); around wins only if legal and
  `around_s + AROUND_SLACK_S(60) + min_save_s < effective_through_s`.
  `min_save_s` is the existing `FasterRoutePolicy.savesEnough` threshold.
Swift: `FasterRoutePolicy` delegates its decision here;
`AppModel.weighFasterRoute` checks every candidate with `RouteVariety.legal`;
the way around is offered, and starts only on a spoken yes or GO (existing
`offerFasterRoute`/`acceptTripOffer`). Files: `FLOWSApp.swift`
(`evaluateFasterRoute`, `weighFasterRoute`, `blockFasterRoute`, `offerFasterRoute`),
`FasterRoutePolicy.swift`, `TrafficLearning.swift` (read), `SiriSummaries.swift`
(`fasterRouteOffer`, `trafficNoFasterRoute` wording), new
`AppModel.trafficAheadPrompt` (5 s via the pop-up slot).

## 12. D4 Rest clock

State machine (pure, Rust `rest_clock.rs`):
`fn flows_rest_clock(inp: &[f64]) -> Vec<f64>`; inputs: vehicle (0 car, 1
truck), driving s since last break, miles since last break, driving s since
10 h off, s since the 14 h window opened, on-road s today, slider interval s.
Output: `[phase (0 ok, 1 warn, 2 due), binding rule, seconds_to_due, miles_to_due, too_long (0,1 warn,2 hard)]`.
- Interval = `min(slider, 7_200)`: both vehicles take a break at 2 h of driving;
  cars also at 100 mi (`CAR_BREAK_MILES`), whichever first.
- Trucks add the hard rules (FMCSA 395.3): 30 min after 8 h driving (`28_800`),
  11 h driving (`39_600`), 14 h window (`50_400`), reset by 30 min break /
  10 h off. Cars: "too long" warn at `34_200` s on road, hard at `36_000`;
  reset after `CAR_RESET_REST_S = 28_800` (my choice, unverified DoD source;
  owner to confirm).
- `warn` when elapsed/interval >= 0.75 inclusive (`WARN_FRACTION`), `due` at >= 1.
Swift `Core/RestClock.swift`: `RestClock.evaluate(_:) -> RestState`;
`AppModel.updateDrivingClocks(fix:)` feeds it; `DriveClockStore`
(SecureBehaviorStore, `erase()`, wired) keeps the counters across relaunch.
`HOSRules` keeps its constants and delegates. Files: `FLOWSApp.swift`
(`tripRestMinutes`, `hosStatus`, reset rules in `updateDrivingClocks`),
`CrashLogic.swift` (`HOSRules`), `TripNeeds.swift`, `trip_vehicle.rs`
(constants reused), `SiriSummaries.hosLine`. The 5-second "too long" pop-up
uses the pop-up slot.

## 13. V3 Spoken text

Rust `spoken_text.rs`: `flows_spoken_expand(line: &str) -> String` (by input
tokens; hand tokenizer; never returns empty for non-empty input). Rules (all
constants in one table): digit + `mph` -> "miles per hour", `mi` -> "miles"
("mile" for 1), `km`, `ft`, `min`, `hr`, `kt`; `I-94` -> "Interstate 94",
`US-12` -> "U S 12", `SR-` -> "State Route", `Rd`/`Ave`/`Blvd`/`Hwy` words;
`°F` -> "degrees Fahrenheit"; `St` -> "Saint" before a capitalized word that
follows no street name, else "Street". Idempotent; digits untouched. Facade
`SpokenText.speakable(_ line: String) -> String`, called once in
`VoiceAnnouncer.start` (before `AVSpeechUtterance`) and in
`CrashDetectionService.speak`. The sample voice line goes through
`VoiceAnnouncer`. Printed and Siri text are not rewritten. Not covered: lines
Siri itself speaks from `SiriSummaries` (Siri does its own reading).

## 13b. V7 CMUdict pronunciation (owner addition 2026-11-13; Kokoro out)

**Voice check (done on this Mac, 2026-11-13).** `AVSpeechSynthesizer.write` of
"Go to Michigan now", plain vs the IPA attribute on "Michigan" (correct IPA,
and a deliberately wrong one). Result: every installed English voice reacts
to `AVSpeechSynthesisIPANotationAttribute`: Samantha en-US, Karen en-AU,
Moira en-IE, Tessa en-ZA, Daniel en-GB, Rishi en-IN (and Fred). The wrong
IPA changed the audio length on all seven (about 5 to 8% shorter), so the
attribute is read, not ignored; the correct IPA changed it by 0 to 12%
(Daniel and Rishi within 2 frames of plain: their default already says
"Michigan" the same way, consistent with correct IPA). What this does NOT
prove: that the result sounds right on every voice; that is the owner's
listen on the iPhone (iOS voices may differ from macOS ones). All seven were
the default-quality builds; enhanced/premium were not installed here, so
"HONOURS" is unchecked for those. Construction adds a one-line launch log of
`voice.name` + whether the attribute was used, so a voice that ignores it
shows up in the journal.

**Source and storage.** Pinned copy of `cmusphinx/cmudict` `cmudict.dict`
(commit `74790861f652b15e4ac49015a90074ad62a27690`, 2025-10-24; 135,166
lines, 3.6 MB; 126,052 plain entries plus 9,114 `word(2)` alternates plus
`# comment` tags such as `name`, `place`; 39 ARPAbet phones with stress digits
0/1/2 on vowels). Licence: BSD-style (3 clauses visible: keep the notice,
reproduce it in binary distribution, DARPA/ONR/NSF acknowledgment). Shipped
as `apple/FLOWS/Resources/pron/CMUDICT-LICENSE.txt` (verbatim) plus the table.
- The text file is not shipped. A build step turns it into a packed,
  read-only `cmudict.pron`: header (magic, version, count, checksum), sorted
  lowercase words, offset index, phones as one byte each (39 phones x 3
  stress = a small code table, `ARPA` const), first pronunciation only
  (alternates dropped), entries with a `#` tag of `foreign`, `abbrev` are
  kept (no filtering). The packer is a Rust bin in `rust/flows-core`
  (`pron_pack`; zero Python, zero unsafe). Packed size about 1.8 MB.
- Manifest line from `scripts/tables/stamp.sh` into `TABLES.tsv` (path, built
  = 2025-10-24 fetch day, `max_days` large (the dictionary is frozen), cksum,
  bytes, source URL); `table_ages.rs` reads it. Last known good: an old
  table never blocks a landing.
- Loaded read-only by mapping the bundle file (`Data(contentsOf:options:
  .alwaysMapped)`, safe Swift; the same loader the `.ftt` shard code uses, 
  construction confirms the exact call) and handed to Rust as a byte slice.
  It is never copied into a store, never written, and holds no user data, so
  it is not an erase target and needs no `SecureBehaviorStore`. Open failure
  (missing, wrong magic, wrong checksum) = `PronounceTable.unavailable`: plain
  text everywhere, journal line `[v7] table unavailable`, never an error to
  the driver.

**Rust `pronounce.rs`** (pure; `forbid(unsafe)`; bridge forwarder
`pronounce.rs` with `contain`):
- `flows_pronounce_line(line: &str, table: &[u8], hand: &str, hand_lens: &[i64], hand_count: i64) -> Vec<f64>`:
  `[count, (utf16_start, utf16_len, source) x count]`; UTF-16 units so Swift
  builds `NSRange` directly; source 0 = hand table, 1 = CMUdict. Count 0 is
  returned as `[0.0]` (never an empty buffer).
- `flows_pronounce_ipa(line: &str, table: &[u8], hand: &str, hand_lens: &[i64], hand_count: i64) -> String`:
  the matching IPA strings, U+001F-joined in range order; a single `-` when
  none (read with `RustStringRef.text`).
- `flows_pronounce_phone_ipa(code: i64) -> String`: one phone code to its IPA
  (test-facing and used by the two above).
The two calls run the same scan so the ranges and strings always pair; Swift
calls them as a pair and drops the pair if the counts disagree.

**ARPAbet to IPA table** (one row per phone; stress inserts before the vowel:
1 = primary `ˈ`, 2 = secondary `ˌ`, 0 = none), American English values:
AA ɑ, AE æ, AH ʌ (stressed) / ə (stress 0), AO ɔ, AW aʊ, AY aɪ, B b, CH tʃ,
D d, DH ð, EH ɛ, ER ɝ (stressed) / ɚ (stress 0), EY eɪ, F f, G ɡ, HH h, IH ɪ,
IY i, JH dʒ, K k, L l, M m, N n, NG ŋ, OW oʊ, OY ɔɪ, P p, R ɹ, S s, SH ʃ,
T t, TH θ, UH ʊ, UW u, V v, W w, Y j, Z z, ZH ʒ. That is 39 rows; each maps
to exactly one IPA string; stress 0/1/2 map to "", `ˈ`, `ˌ`. Primary and
secondary marks are emitted once per syllable immediately before its vowel
(not before a leading consonant cluster, the common simplification that
Apple's own IPA examples use); the construction checks this on the Mac voices
with two known words before freezing. Unknown phone or stress = the word is
skipped (plain text for that word), never a guess.

**Which words get IPA (the name rule).** A token is a name word only if all:
capitalised (first letter uppercase, rest lowercase or hyphen parts each
capitalised), not at the very start of a sentence unless it is also on the
hand table or tagged `name`/`place` in CMUdict, not a common word, and found
(hand table first, then CMUdict by its lowercase form; trailing `'s` is
stripped and re-appended as plain text). Common-word list: the 3,000 most
frequent English words (public-domain count from the CMUdict-independent
list, constructed once into the same `.pron` file as a second bit flag per
word so no second file); a word on it is never marked. All-caps tokens and
tokens with digits are skipped (V3 already expanded those). Hyphenated names
mark each capitalised part separately. Ranges lie on whole token boundaries
(UTF-16 start and length of the word; no range splits a word or covers
punctuation or space).

**Hand table** `apple/FLOWS/Resources/pron/names.tsv` (word, IPA; loaded by the
same call, wins over CMUdict): the names CMUdict mis-says or lacks for road
trips, to start about 150: Worcester, Milwaukee, Illinois, Arkansas, Des
Moines, Boise, Pierre, Laramie, Louisville, Nevada, Tucson, Albuquerque,
Poughkeepsie, Schuylkill, Appalachian and the like, plus state and big road
names (IPA written at construction and listened to on a Mac voice first;
CMUdict already has Michigan, Spokane and Chicago). IPA strings are validated by the central test (every character is
in the table's phone-IPA alphabet). New entries need a source note in the
file's comment column. It is owner-editable text, in the tables manifest
(hand-edited file: cksum `-`).

**Swift facade** (`Core/SpokenText.swift`, same file as `expand`):
`SpokenText.pronounce(_ line: String) -> [PronounceMark]` where
`PronounceMark { range: NSRange, ipa: String }`; the line passed is the
already-expanded output of `SpokenText.speakable(_:)` (V3). Also
`SpokenText.utterance(_ line: String) -> AVSpeechUtterance` that:
1. `let plain = speakable(line)`;
2. `marks = pronounce(plain)`;
3. no marks (or table unavailable) -> `AVSpeechUtterance(string: plain)`;
4. else an `NSMutableAttributedString(string: plain)` with
   `AVSpeechSynthesisIPANotationAttribute` = `ipa` on each range, then
   `AVSpeechUtterance(attributedString:)`.
Invariant: `attributed.string == plain` always. If the voice rate, voice and
volume code sets properties afterwards, nothing changes. `VoiceAnnouncer.start`
(Core/VoiceAnnouncer.swift) and `CrashDetectionService.speak` call
`SpokenText.utterance(_:)` instead of building `AVSpeechUtterance(string:)`.
A speech path that cannot use the attribute (a voice that ignores it) is
indistinguishable from plain text, as the owner required. Printed text,
Siri summaries, the PDF and screens never go through this.

**Failure behaviour.** Table missing/corrupt, a word missing, a malformed
hand line, a panic inside Rust (`contain`), the 20 ms budget exceeded, or a
voice that ignores the attribute: plain text, speech unchanged. Pronounce is
run once per line and cached by line text (small LRU of 64) so a repeated
alert costs nothing; it never blocks speech start for more than the budget.

**Credit line (B).** `PronunciationCredit.line: String` (static) =
"Name pronunciations use the CMU Pronouncing Dictionary, Copyright (C)
1993-2015 Carnegie Mellon University, used under its BSD-style licence."
and `PronunciationCredit.licenseText: String?` (the verbatim licence read
from the bundled `CMUDICT-LICENSE.txt`; nil if the file is missing, then B
shows the line only). Fixed text, in `Core/SpokenText.swift`; B places the one
line in Settings, Sources and opens the licence text from it.

**Files changed.** New: `rust/flows-core/src/pronounce.rs`, `rust/flows-core/
src/bin/pron_pack.rs`, `rust/flows-bridge/src/pronounce.rs`,
`apple/FLOWS/Resources/pron/{cmudict.pron, names.tsv, CMUDICT-LICENSE.txt}`;
registered in `apple/project.yml` (resources) and `scripts/tables/TABLES.tsv`
(two lines). Edited: `Core/SpokenText.swift` (V3 file, adds the calls),
`Core/VoiceAnnouncer.swift` (`start`), `Core/CrashDetectionService.swift`
(`speak`). No `FLOWSApp.swift` change.

## 14. V4 Voice list, V6 absent voices

Rust `voice_rules.rs`: roster const `[Tessa en-ZA, Moira en-IE, Karen en-AU,
Samantha en-US | Daniel en-GB, Rishi en-IN]`;
`flows_voice_pick(names: &str, lens: &[i64], langs: &str, lang_lens: &[i64], quality: &[f64], n: i64, want: i64) -> i64`
returns the index of the first roster voice (from slot `want`, down its chain)
present by name + language with best quality (premium 3, enhanced 2,
default 1, ties by identifier), else -1 (system default). Defaults: female
Tessa, male Daniel. Swift (Apple API stays Swift): `VoiceChoices.list() -> [VoiceEntry]`
(all six, `installed` flag), `VoiceChoices.refresh()`,
`VoiceChoices.pick(slot:)`, `VoiceChoices.installSteps(platform:) -> [String]`
(iPhone: Settings > Accessibility > Spoken Content > Voices; Mac: System
Settings > Accessibility > Spoken Content > System voice; the Mac words are
MEDIUM confidence). A voice is picked up on the voices-changed notice or
the return to FLOWS, whichever is later: the notice sets `voiceChangePending`;
the foreground event rescans always; the choice is applied within 5 s of the
later event. The stored pick is a slot, not an identifier: an absent pick
speaks with the next in its chain and switches when present. Personal Voice is
untouched. Files: `SpeechVoiceRules.swift`, `VoiceAnnouncer.swift`
(`installedVoices`, `voicesChanged`), `FLOWSApp.swift` (`voiceID` -> `voiceSlot`
with migration, `refreshVoices`, `applyVoice`, `sayVoiceSample`).

## 15. V5 Radio follows the drive

Rust `radio_follow.rs`: `flows_radio_follow_may(playing: i64, paused: i64, pinned: i64, monitoring: i64) -> i64`
(`playing`: 0 none, 1 weather relay, 2 other). True only for (playing = 1 or
monitoring = 1), not paused, not hand-picked; never true with `playing = 0`
(never starts audio). Swift: `RadioTuning.mayFollow` delegates; new
`TruckerRadio.monitoringWeatherID: String?` is set by whatever path tunes a
weather relay for FLOWS itself (construction names it; none found yet, so
until then only the playing-weather rule applies, which fails closed). Files:
`TruckerRadio.swift` (`followsTheDrive`, `retuneTarget`), `RadioTuning.swift`.

## 16. R1 "Hey Flows" and Siri

Rust `wake_phrase.rs`: `flows_wake_match(text: &str) -> i64` (Unicode scalars
to skip: end of the phrase, or -1). Lowercase, strip punctuation and
apostrophes ("flow's" = flows), whole tokens; optional leading filler (`ok`,
`okay`, `so`, `um`); phrase `hey flows` or `hey flow`. `flows_name_is_flows(token: &str) -> i64`
for every spoken name (flows/flow). State machine (Rust, same module):
`Off -> Idle -> Listening -> Matched -> Cooldown -> Idle`, `Suspended(reason)`
from any state; `fn flows_wake_next(state: i64, event: i64) -> i64`; events:
foreground, background, denied, segment end (55 s, under the 60 s limit),
transcript, matched, mic taken. Swift `Core/WakePhraseListener.swift`:
`SFSpeechRecognizer` with `requiresOnDeviceRecognition = true` (unsupported ->
`Suspended(noOnDeviceSpeech)`), audio from `SpeechAudioFeed`, open only while
the app is active, closed on resign. It yields the mic to `VoiceReply`,
`CrashDetectionService` and `ScannerListener` (`MicArbiter`: one owner). On a
match the remainder goes to the existing music ask ("play X" ->
`AppModel.playMusic(search:)`, the call `PlayMusicSearchIntent.perform`
uses; empty -> `VoiceReply` asks "What do you want to hear?"). Nothing else
is started by voice. Siri: `PlayMusicSearchIntent` stays the two-step path;
construction checks `FLOWSShortcuts` has a "play something in FLOWS" phrase
(no new slot; all 10 are used). `INAlternativeAppName` for "Flow" is
UNKNOWN: construction asks `standards-researcher`. `project.yml` usage
strings change from "never in the background" to "only while FLOWS is open";
that is a build-config edit for the coordinator.

## 17. S1 Guided link set-up

Rust `link_setup.rs`: `flows_link_box_state(test: i64, edited_since_test: i64) -> i64`
(0 grey, 1 green, 2 red; green only if last test passed and the value is
unchanged). Swift `Core/LinkSetup.swift`: `LinkService` (`spotify`,
`appleMusic`, `smartcar`, `other(key)`), `LinkSetup.steps(_:)`,
`fields(_:)`, `test(_:values:) async -> LinkResult`. Tests: Spotify
`SpotifyRemote.probe(token:)` (GET `/v1/me/player`, 200 = pass), stored
through `SecureStore.set` only after a pass; Smartcar green only after
`handleCallback` completes the token exchange (ruling 7); Apple Music has no
box (`MusicKitCatalog.probe()` = authorization + one catalog call);
`other(key)` for each key in `ContentView.keyFields`. Secrets: `SecureStore`
only, never `UserDefaults` (the Smartcar client ID moves from `UserDefaults`
to `SecureStore` with a one-time migration) and never logged (`LinkSetup`
logs the service and the result code only). Risk: the Spotify token is a
1-hour bearer token today; the set-up says so (a real OAuth sign-in is out of scope).

## 18. E1 Places along the route

Rust `places_along.rs`: `flows_places_corridor(route: &[f64], n: i64, cand: &[f64], m: i64, max_off_mi: f64) -> Vec<f64>`
(`[idx, miles_from_route, miles_along]`, sorted by along) and
`rest_filter.rs`: `flows_rest_filter(names: &str, nlens: &[i64], tags: &str, tlens: &[i64], n: i64) -> Vec<f64>`
(`[keep, kind, note]`). W12 rules: keep `highway=rest_area|services`,
`amenity=toilets`, federal truck-stop points, `amenity=parking` with
`hgv`/`access` and `fee != yes`; drop stations and any `fee=yes`; Buc-ee's is
restrooms only; Love's note "Usually allowed, ask the store"; federal rows
carry "Check it is still open". Swift `Core/PlacesAlongRoute.swift`:
`PlacesAlongRoute.list(_ kind: PlaceKind, route: PlannedRoute, refresh: Bool) async -> PlaceList`,
cached by `(route.id, kind)`; a map move never calls it (no region
parameter). Sources: `POIService` (MapKit) for Fuel, Food, Hotels, Tourist,
Weigh; Overpass (mirror ladder) for Showers and Rest; the federal Truck Stop
Parking table `truck_stop_parking.tsv` through `scripts/tables/stamp.sh`
(date 2019, large `max_days`, checksum). Empty: status `.empty("None found on this route")`,
never unrelated places. Tourist moves here from the filter (P2).

## 19. E2 Wikipedia summary

Swift `Core/WikipediaSummary.swift` (network, Foundation) plus Rust
`wiki_text.rs`: `flows_wiki_trim(text: &str, max: i64) -> String` (2 to 4
sentences; no break after `St.`, `Dr.`, `U.S.` and similar). `get(place)`:
one GET `https://en.wikipedia.org/api/rest_v1/page/summary/<title>` through
`ThrottledNet.fetch`; only the title is sent (no coordinates, no user data);
accepts `type == standard` and a title match, else nothing (a
disambiguation page is nothing). Result carries the fixed license line
"From Wikipedia, CC BY-SA 4.0". User-Agent contact is one constant
`WikipediaSummary.contact` (open at deployment). Cache: memory + `ThrottledNet.cache`.

## 20. E3 Walkthrough radio

Table `walkthrough_stations.tsv` (region, name, https URL, source URL,
checked date; one pop station per region, filled at construction from each
station's own public page) via `stamp.sh`. Rust `walkthrough_radio.rs`:
`flows_wt_radio_pick(region: &str, regions: &str, lens: &[i64], n: i64) -> i64`
(index or -1; -1 for `RU CN IR KP` always). Swift `WalkthroughRadio.station(region:) -> WalkthroughStation?`
(region = `Locale.current.region`; no location prompt), `start(_:)`, `stop()`,
`isMuted`. No station: nil, silent, B hides the speaker icon. Central test
scans the table for barred regions and hosts (`.ru .cn .ir .kp`, Yandex,
Tencent, NetEase).

## 21. E4 Onboarding

`Onboarding.seen: Bool`, `markSeen()`, `reset()` (Redo), `OnboardingAnswers`
(Codable: terms-accepted date, music choice, others the screens list).
`seen` and terms acceptance are settings, not learned behaviour: not erased
by "erase" (the terms record must survive it). Answers that duplicate a Settings
value write to that Settings value. `TripNeedsDefaults.all: [TripNeedDefault]`
(id, label, value, unit, min, max) built from the same constants the
Settings sliders use (`TripNeeds.Intervals`, `tripRestMinutes = 120`,
`tripFoodMinutes = 210`), so equality is structural. Files: new
`Core/Onboarding.swift`; `FLOWSApp.swift` (the sliders read `TripNeedsDefaults`).

## 22. Failure behaviour summary

Timeouts end in a plain message (T1). No route legal: stated reason, nothing
starts (T3, P11). Bad link: refused, nothing changes (P5). Fuel pop-up
unanswered: estimate unchanged (D1). Unknown home or no Smartcar: ask, never
assume a charge (D2). Voice command: music only (R1). A new voice or radio
rule never starts audio by itself (V5).

## 23. Shared calls (A provides, B calls)

| Call | Signature |
|---|---|
| Plan with bound | `PlanRun.run(from: PlannerEndpoint, to: PlannerEndpoint, via: [PlannerEndpoint]) async -> PlanOutcome` (`.routes([PlannedRoute], notice: String?)`, `.failed(String)`) |
| Planning flag | `PlanRun.shared.isRunning: Bool` (`@Published`) |
| Draw order | `RouteVariety.drawOrder(count: Int, selected: Int) -> [Int]` |
| Draw geometry | `PlannedRoute.drawPolylines: [MKPolyline]` (head + tail) |
| Share link | `TripShareLink.encode(_ plan: SharedPlan) -> URL`; `TripShareLink.decode(_ url: URL) -> ShareDecode` (`.plan(SharedPlan)`, `.refused(String)`) |
| Open link | `AppModel.openSharedPlan(_ plan: SharedPlan)` |
| Route steps (PDF) | `PlannedRoute.printableSteps: [PrintStep]` (`text`, `miles`, original text, no speech rewrite) |
| Fuel lines | `FuelPoints.compute(route: PlannedRoute, vehicle: VehicleProfile, stops: [FuelStop]) -> FuelPlan` (`points: [FuelPoint]`, `status`, `shortfallMiles`); `FuelPoint { mile: Double, colour: FuelColour (.yellow/.red), leg: Int, coordinate: CLLocationCoordinate2D, bearingDegrees: Double }`; `PlannedRoute.point(atMile: Double) -> (coordinate: CLLocationCoordinate2D, bearingDegrees: Double)?` (Rust `route_variety::flows_route_point_at_mile(route: &[f64], n: i64, mile: f64) -> Vec<f64>` = `[lat, lon, bearing]`, NaN when off the route; `FuelPoint`'s coordinate and bearing come from it); `FuelWarning.shortFuelText`, `shortFuelSeconds = 5` |
| Fuel pop-up | `AppModel.fuelPrompt: FuelPrompt?` (`@Published`); `AppModel.answerFuelPrompt(percent: Int)`; `FuelPrompt.visibleSeconds = 10` |
| Prompt kinds | `enum PromptKind: Equatable { case fuel, charge, trafficAhead, tooLong, shortFuel }`; `AppModel.dismissPrompt(_ kind: PromptKind)` clears that one prompt property (fuel: `fuelPrompt`; charge: `chargePrompt`; trafficAhead: `trafficAheadPrompt`; tooLong: `tooLongPrompt`; shortFuel: `shortFuelPrompt`) and is idempotent. A never auto-dismisses; B owns the countdown and calls it. |
| Short-fuel pop-up (P9) | `AppModel.shortFuelPrompt: ShortFuelPrompt?` (`@Published`; `ShortFuelPrompt { text: String (= FuelWarning.shortFuelText with the shortfall), shortfallMiles: Double, visibleSeconds: Double = 5 }`). A sets it when `FuelPlan.status == 1` first becomes true for the current plan (once per plan; set again only after the plan changes and the status flips again); it is cleared by `dismissPrompt(.shortFuel)` or when the status returns to 0. |
| Current fuel plan | `AppModel.fuelPlan: FuelPlan?` (`@Published`; nil with no route; recomputed by A on route change and on every station pick or removal; B never calls `FuelPoints.compute` from a view body; `FuelPointsLayer` and the D1 lines read `fuelPlan?.points`). |
| Charge pop-up | `AppModel.chargePrompt: Bool`; `AppModel.answerChargePrompt(charged: Bool)` |
| Traffic pop-up | `AppModel.trafficAheadPrompt: TrafficAheadPrompt?` (text, `visibleSeconds = 5`) |
| Rest clock | `RestClock.evaluate(_ log: DriveLogSummary) -> RestState` (`phase: ok/warn/due`, `minutesToRest: Int?`, `milesToRest: Double?`, `tooLong: none/warn/hard`); `AppModel.restState: RestState` (`@Published`) |
| Rest pop-up | `AppModel.tooLongPrompt: String?` (5 s) |
| Meals | `MealWindows.ovals(route: PlannedRoute, start: Date) -> [MealOval]`; `MealOval { meal: Meal (.breakfast/.lunch/.dinner), centre: CLLocationCoordinate2D, lengthMeters: Double, widthMeters: Double, bearingDegrees: Double, fromMile: Double, toMile: Double, usesDeviceClock: Bool }` (length = the route stretch inside that local window; `usesDeviceClock` true when part of the route is outside the US-and-Canada time-zone table and used the device offset, so the card says so; width = 2 x `MEAL_OVAL_HALF_WIDTH_M` 2,500); `AppModel.mealTimingOn: Bool` |
| Places | `PlacesAlongRoute.list(_ kind: PlaceKind, route: PlannedRoute, refresh: Bool) async -> PlaceList` (`.ready([AlongPlace])`, `.empty(String)`, `.failed(String)`); `AlongPlace { id: String, name: String, coordinate: CLLocationCoordinate2D, milesFromRoute: Double, milesAlong: Double, detail: String?, warning: String?, icon: PlaceIcon (.restroom/.truck/.store/.fuel/.food/.bed/.scale/.shower/.sight) }`; `PlaceKind`: tourist, fuel, food, showers, weighStations, hotels, rest, truckParking |
| Add stop | `AppModel.addStop(_ pick: PlannerPick) async -> AddStopResult` (`.added`, `.noLegalRoute(String)`, `.notReady`). `PlannerPick { text: String, coordinate: CLLocationCoordinate2D, name: String }` is what the existing `RouteSearchField` hands back: its `onPick` gives a `DestinationSearch.Suggestion`, and `suggestion.pick -> PlannerPick?` is non-nil for a recent, predicted or pasted-coordinate row; for an Apple completion row (nil coordinate) B calls `AppModel.resolveSuggestion(_ s: DestinationSearch.Suggestion) async -> PlannerPick?` (A; looks it up with the bounded geocode) first. The old `addStop(_ item: MKMapItem) -> Bool` stays for Siri and the `FLOWSIntents` path and forwards to the new one. |
| Wikipedia | `WikipediaSummary.get(_ place: String) async -> WikiSummary?` (`text`, `licenseLine`) |
| Voices | `VoiceChoices.shared` is a `@MainActor ObservableObject` with `@Published entries: [VoiceEntry]`, republished when the voices-changed notice fires, on return to FLOWS, and after `refresh()` (B's card closes itself when `entries` shows the voice installed); `VoiceChoices.list() -> [VoiceEntry]` (= `entries`; `VoiceEntry { slot: Int, name: String, region: String, installed: Bool }`); `VoiceChoices.pick(slot: Int)`; `VoiceChoices.refresh()`; `VoiceChoices.installSteps(platform: VoicePlatform) -> [String]`; `AppModel.voiceSlot: Int` |
| Link set-up | `LinkSetup.steps(_ s: LinkService) -> [LinkStep]`; `LinkSetup.fields(_ s: LinkService) -> [LinkField]` (empty for Apple Music); `LinkField { key: String, label: String, whereToGetURL: URL, isSecret: Bool }`; `LinkSetup.test(_ s: LinkService, values: [String: String]) async -> LinkResult` with `LinkResult` = `.pass`, `.fail(String)`, `.waiting(String)` (Smartcar: the driver was sent to sign in and the token exchange has not finished; the box stays grey, never green, until `handleCallback` ends); `@Published LinkSetup.shared.results: [LinkService: LinkResult]` updates from `.waiting` to `.pass`/`.fail` when the exchange ends; `LinkSetup.boxState(_ f: LinkField) -> BoxState` |
| Wake phrase | `WakePhraseListener.shared.state: WakeState` (`@Published`); `.setActive(_ on: Bool)` (B calls it from the scene phase) |
| Walkthrough radio | `WalkthroughRadio.station(region: String?) -> WalkthroughStation?` (`WalkthroughStation { name: String, url: URL, region: String }`; B may show `name`); `.start(_:)`, `.stop()`, `.isMuted: Bool` |
| Route traffic | `RouteTraffic.busier(_ route: PlannedRoute, among others: [PlannedRoute]) -> Bool` (walks never busier; same rule as the old Avoid traffic, allowance `RouteTraffic.allowance` 0.3); pure twin `busier(ratio:highways:among:)`. `RouteFilter.avoidTraffic` and `.tourist` are gone; the choices list always applies the rule |
| Onboarding | `Onboarding.seen: Bool`; `Onboarding.markSeen()`; `Onboarding.reset()` (Redo: clears `seen` only; saved answers are kept so the walkthrough starts from them); `Onboarding.apply(_ answers: OnboardingAnswers)` (stores the answers, writes each one that duplicates a Settings value to that Settings value, stamps the terms-accepted date); `OnboardingAnswers: Codable, Sendable` carrying exactly B's section 12 field list (termsAccepted, truckerMode, voiceTurnByTurn, music, switches, make, model, fuelType, vehicleShapeRaw, vehicleColourRaw, limits, tireSensorBluetooth, vehicleZoom, tripNeeds, emergencyContact, textScale, favourites); B's name `WalkthroughAnswers` is a typealias of it; `Onboarding.termsText: String` (A owns the plain-words terms summary for O3, in `Core/Onboarding.swift`); `TripNeedsDefaults.all: [TripNeedDefault]` |
| Pronunciation credit | `PronunciationCredit.line: String`; `PronunciationCredit.licenseText: String?` (V7, the Sources text) |
| Speech line | `SpokenText.utterance(_ line: String) -> AVSpeechUtterance` and `SpokenText.speakable(_ line: String) -> String` (A-internal; B never builds an utterance itself) |
| Mac window | no call: A edits the one minimum-size line in `FLOWSApp.swift` `WindowGroup` when B states the value |

## 24. Central test: invariants and mutation targets

| Module | Invariants | Constants to mutate |
|---|---|---|
| plan_run | no state but a terminal one after 30 s; terminal states never leave; flags clear on every path | 30_000 ms, per-step bounds |
| route_variety | every returned route passes every limit; count is 3 or a reason; at most 5 shown, at most 6 extra requests; selected route last in draw order; always-on traffic rule drops what the old filter dropped | WANT 3, MAX_EXTRA 6, SHOW_CAP 5, allowance 0.3, via offsets 8/15/25%, 80 km |
| share_link | encode/decode equal for 1,000 seeded plans; hostile links refused; under 2,000 chars; no name/plate/contact field | version, 20 stops, 2,000, decimals 5 |
| fuel_points | each point at or before true empty; points move forward after each pick; the end and the station after it covered or status 1; removing an input changes the range | YELLOW 1/3, RED 1/10, TRAFFIC_IDLE_RATIO, reserve, harmonic blend |
| fuel crossing | one pop-up per line; level set equals the pressed value | marks, handled mask |
| meal_windows | every oval inside its local window | 7:00, 9:00, 11:30, 13:30, 17:30, 19:30, DST rule |
| charge_ask | asks iff EV, unreadable, dwell > 6 h, not asked; dwell 0 when not at home both ends | 21_600, 150 m, 0.80 |
| traffic_ahead | chosen route is legal and faster than staying; no re-route when the jam clears first | 60 s slack, 25% clear, 15 min step, 120 min cap |
| rest_clock | no truck log passes 8 h without 30 min, 11 h, 14 h; car due at 2 h or 100 mi; warn at 75% inclusive; slider only shortens | 28_800, 39_600, 50_400, 1_800, 7_200, 100 mi, 34_200, 36_000, 28_800 reset, 0.75 |
| spoken_text | no unit, road or degree token survives over 10,000 random lines; idempotent; digits kept; length at most 3x | each rule row |
| voice_rules | the pick is the first present in chain order with best quality; stable | roster order, quality ranks |
| pronounce (V7) | 10,000 seeded lines: no common word gets IPA; plain text of the attributed string equals `speakable(line)`; every range on whole-word UTF-16 bounds; hand table beats CMUdict; missing table or word = no marks; 39 phones each map to one IPA, stress 0/1/2 to nothing, primary, secondary; names.tsv IPA chars all in the phone-IPA alphabet | each phone row, the stress marks, the name rule (capital, not sentence-start, not common), hand-first rule, common-word list cut-off 3,000, `NAME_BUDGET_MS` 20 |
| radio_follow | never true with nothing playing; never for music/talk/paused/hand-picked | each condition |
| wake_phrase | accepts both phrases (with filler); rejects 1,000 random phrases; states never skip Suspended on mic taken; 55 s restart | filler list, 55 s |
| link_setup | green iff last test passed and value unchanged; no secret in captured log text | state map |
| places_along / rest_filter | same route and kind give equal lists whatever the map; no station, paid lot or Buc-ee's parking; empty text not a fallback | each tag rule, 2019 note |
| wiki_text | 2 to 4 sentences or nothing | abbreviation list |
| walkthrough_radio | barred regions always -1; table has no barred host | barred list |

## 25. Open choices for the owner (in my numbers)

Rulings (coordinator, 2026-11-13):
- `CHARGED_LEVEL` 0.80: accepted.
- `CAR_RESET_REST_S` 28,800: accepted.
- `TRAFFIC_IDLE_RATIO`: reuse the existing idle-burn constant of `VehicleProfile.fuelFractionAfter`; no new number.
- `PlannedRoute.tail`: one tail only (one via point, two legs), no more; `MAX_EXTRA` detours each use exactly one via point.
- "Flow": add `INAlternativeAppNames` (SiriKit key) to the app Info.plist via `project.yml` with "Flow" and a pronunciation hint; standards-researcher skipped. Whether App Shortcuts honour it is unproven: the owner checks with Siri on the device. The wake-phrase listener accepts "Flow" regardless.
- Mac voice-install wording: at construction, open the real System Settings path on this Mac and copy the exact labels.
- The `project.yml` usage-string change and the Info.plist key are A's, done in this worktree (coordinator merges).
- T1: step markers are added first in construction, before the fix.
- No construction until the coordinator says so.

## 26. Review of B's design (design-screens.md, 2026-11-13)

B's file has two layers: sections 0 to 14 (written first) and "Review of A's
design" (adopts my names). B's section 12 "Calls I use" is the old layer and
still lists names that differ from mine. Where they differ, section 23 above
is the contract; B's section 12 must be read through the adopted table.

**Closed by this file (B's gaps 1 to 7, 9):** `FuelPoint` now carries
`coordinate` and `bearingDegrees` and `PlannedRoute.point(atMile:)` exists;
`MealOval`, `AlongPlace`, `LinkField`, `VoiceEntry`, `WalkthroughStation`
fields listed; `LinkResult.waiting(String)` plus `@Published
LinkSetup.shared.results`; `Onboarding.apply`, `Onboarding.termsText`
(replaces B's `TermsSummary.text`), `OnboardingAnswers` carrying B's full
field list (`WalkthroughAnswers` is a typealias); `VoiceChoices.shared` is an
`ObservableObject` with `@Published entries` (replaces B's `didChange`
notification and polling); `PronunciationCredit.line` and `.licenseText`.
Gap 8: `tripPlanReady` stays B's (computed from a chosen route,
`PlanRun.shared.isRunning == false`, no `addStop` pending); gap 10: `name`
is on `WalkthroughStation`; gap 11: confirmed, `reset()` clears `seen` only.
Mac minimum window: already `.frame(minWidth: 900, minHeight: 620)` at
FLOWSApp.swift:7587 (B's value), so no edit.

**Names in B's section 12 that I do NOT provide (B uses mine):**

| B's section 12 | Mine |
|---|---|
| `AppModel.planPhase: PlanPhase` | `PlanRun.shared.isRunning` and `PlanOutcome` (B already drops it) |
| `RouteFilter.plannerChips`, `SelectedRouteOrder.order` | `RouteFilter.allCases` (two cases removed); `RouteVariety.drawOrder(count:selected:)` (indices, not IDs) |
| `PlaceKind.restStops`; `PlacesAlongRoute.list(kind:routeID:refresh:) -> [PlaceRow]`; `PlaceRow` with non-optional `detail` | `PlaceKind.rest`; `list(_ kind:, route: PlannedRoute, refresh:) -> PlaceList`; `AlongPlace` with `detail: String?` |
| `WikipediaSummaryResult.creditLine` | `WikiSummary.licenseLine` (B adopted) |
| `AppModel.fuelPoints`, `fuelShortWarning`, `answerPopupFuel`, `popup: PopupRequest?`, `dismissPopup()` | four sources (`fuelPrompt`, `chargePrompt`, `trafficAheadPrompt`, `tooLongPrompt`) plus `FuelPlan.status`/`shortFuelText`; B's `PopupHost` maps them into its own `PopupRequest`. A does NOT publish `popup` or `dismissPopup()`; each prompt clears itself when answered, timed out (A holds the timer for state only; B shows the countdown) or replaced |
| `RestState.minutesToRest: Int`, `milesToRest: Double` (non-optional) | optionals (B adopted) |
| `PrintableStep { index, text, distanceText }`, `summaryText` | `PrintStep { text, miles }` (B formats miles) |
| `PlanLink.encode/decode`, `PlanLinkRefusal` | `TripShareLink.encode/decode`, `ShareDecode.refused(String)` (B accepts the name clash note) |
| `LinkSetup.fields(for:)` with `steps: String` on the field, `LinkTestResult .passed/.failed`, `LinkService.other` without key, `CaseIterable` | `fields(_:)`, `steps(_:)` separate, `LinkResult .pass/.fail/.waiting`, `LinkService.other(key)`, not CaseIterable |
| `VoiceChoices.list() -> [VoiceChoice]` (`id`, `isFemale`, `quality`), `select(_ id: String)` | `VoiceEntry` (`slot`, `name`, `region`, `installed`), `pick(slot:)`; the picker keys on slot. B's female/male labels come from the slot roster (slot 0 to 2 female, 3 male default... listed in `VoiceChoices.defaultFemaleSlot`/`defaultMaleSlot`, to add) |
| `WalkthroughRadio.isAvailable(region:)`, `.start(region:)`, `.setMuted` | `station(region:) -> WalkthroughStation?`, `.start(_ station)`, `.stop()`, `.isMuted` (settable) |

Added for B from this review: `VoiceChoices.defaultFemaleSlot: Int` and
`defaultMaleSlot: Int` (Tessa, Daniel).

**Unplaced on A's side:** none after this pass. B placed R1's `setActive`
(scene phase) and the D2 charge pop-up (its own review). A holds two edits
B asked for in its `project.yml` note: none beyond V7's resource paths and
the new Rust files, which sit in my worktree and merge by the coordinator.

**Rule check of B's file against the frozen rulings:** B's `PopupHost` owns
the countdown (5 s, 10 s, 0.3 s tolerance); A's prompts therefore must not
auto-dismiss on their own timer in a way that races B's. Decision: A's
properties stay set until `answer*` or replacement; B clears them with the
same call (`answerFuelPrompt`, `answerChargePrompt`) or a new
`AppModel.dismissPrompt(_ kind: PromptKind)` (added to section 23 as a
proposal for the coordinator; both files must list it). Without it a
timed-out prompt would stay "pending" in A's state.

**New shared calls proposed (list in both files before use):**
`PlannedRoute.point(atMile:)`, `Onboarding.apply`, `Onboarding.termsText`,
`PronunciationCredit.line/.licenseText`, `LinkResult.waiting`,
`VoiceChoices.shared.entries`, `VoiceChoices.defaultFemaleSlot/defaultMaleSlot`,
`AppModel.dismissPrompt(_:)`.

### 13b construction notes (as built, 2026-11-13)

- The packed table is 2.6 MB (not 1.8): one u32 offset per word plus the entries. A checksum call (`flows_pronounce_check`) runs once at load.
- The stress mark goes at the start of its syllable (before the onset cluster that can begin a word), the way Apple writes IPA, not just before the vowel; at the start of a word the whole leading cluster is the onset.
- No 3,000-word frequency list is available offline, so the common-word rule is a short stoplist in `pronounce.rs` (`COMMON`), not a flag in the `.pron` file. Flag bit 0 holds the `name`/`place` tag.
- The hand table has 212 words, each my transcription of the usual local pronunciation and not yet listened to on a voice (owner to listen).
- Speech through a voice that lacks the attribute is unchanged; the journal line `[v7] voice <name>: pronunciation attribute sent|not needed` is written once per voice and outcome from `VoiceAnnouncer.start`.
