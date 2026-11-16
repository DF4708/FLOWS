# Research: break rule, Wikipedia, rest places, what the app does now

Date 2026-11-13. Read-only research for plan items P7 to P12, D4, W12 and
owner answers 3, 7, 8. Four Haiku lookups fed this; each quote used here was
re-checked by me where marked "checked". Not legal advice.

Confidence key: HIGH = read in the primary source; MED = primary source
read through a second route or partly; LOW = secondary source only;
UNKNOWN = could not be read. Unknowns stay unknown (no guessing).

---------------------------------------------------------------------------
## 2. Wikipedia summaries (answer first)

### Does Wikipedia claim any of FLOWS's profit or intellectual property? No.
(HIGH for the licence text; MED for how far ShareAlike reaches.)

- CC BY-SA 4.0 gives FLOWS the right to copy and show the text, including
  in a paid or commercial app. It has no royalty, no profit share, no fee.
  Wikimedia Terms of Use section 7 says the licences "do allow commercial
  uses". https://foundation.wikimedia.org/wiki/Policy:Terms_of_Use
- The licence's section 7(b) says other deals about the material are
  "separate from and independent of" the licence.
  https://creativecommons.org/licenses/by-sa/4.0/legalcode
- ShareAlike (section 3(b)) applies only to "Adapted Material": material
  derived from the Wikipedia text. In FLOWS that is the summary text itself
  (and any shortened or edited version of it). It does not reach the app's
  code, its Rust engine, its other content (routes, risk, maps, our own
  words), its price or its profit. A card that sits beside the summary is
  an aggregation, not an adaptation (MED: this follows the licence wording;
  CC's FAQ on collections says the same; I did not re-fetch the FAQ).
- What it does require on the summary text only: whoever receives that text
  (the app user) keeps the same CC BY-SA rights to it, and FLOWS may not add
  terms or technical locks that stop that. So do not put the FLOWS
  copyright banner on, or claim ownership of, the summary text, and do not
  store it in a form that blocks the user copying it. Keep Wikipedia
  summaries out of the "all rights reserved" file banner and LEGAL.md claims
  (say "except Wikipedia text, CC BY-SA 4.0").
- Images are separate: the summary JSON carries thumbnail and original-image
  links; each file has its own licence (many are not CC BY-SA). Do not use
  them. Text only.

### What attribution needs (HIGH for text, MED for "next to the text")
- CC BY-SA 4.0 section 3(a)(1): keep the creator credit, a notice that the
  text is under the licence, the licence URI or text, a link to the source
  "to the extent reasonably practicable", and an "indicate if modified"
  note. Section 3(a)(2): any "reasonable manner based on the medium, means,
  and context"; a link to a page that holds the details is allowed.
- Wikimedia Terms of Use section 7: credit by hyperlink or URL to the page
  you reuse, or by listing all authors; plus a licence notice with a link
  to the licence. The Wikipedia reuse page gives sample wording: "This
  article uses material from the Wikipedia article ... which is released
  under the Creative Commons Attribution-ShareAlike License 4.0."
  https://en.wikipedia.org/wiki/Wikipedia:Reusing_Wikipedia_content
- Is a Sources list in Settings enough? Not by itself. The licence says
  the credit must fit the medium and context, and the credit is tied to each
  article ("a link to the Licensed Material"). A global list cannot link to
  every article. Recommendation: under each summary, one small line,
  "From Wikipedia: <article title> (link). CC BY-SA 4.0 (link)", and mark
  it "shortened" because we show 2 to 4 sentences. Keep the Settings Sources
  entry as well (the licence name, the link to the licence, the note that
  the text comes from Wikipedia contributors). Together this is safe.
  `content_urls.desktop.page` in the summary JSON is the article link.
  The "contributors" list is reached by the article's history page; the
  hyperlink to the page satisfies the Terms of Use option.
- If the summary is shown on the card with no Wikipedia text (none exists),
  show no credit line.

### Trademark (HIGH)
- Naming the source in plain text ("From Wikipedia") is allowed (trademark
  policy 3.6, descriptive use). Do not use the Wikipedia or Wikimedia logo
  or puzzle globe, do not put "Wikipedia" in the app name, and do not imply
  Wikimedia backs FLOWS. Outside Wikimedia sites the name must be written in
  full and correctly capitalised.
  https://foundation.wikimedia.org/wiki/Policy:Wikimedia_Foundation_Trademark_Policy
  Safe line (policy 2.2 style, only needed if a logo is used, which we avoid):
  "We are not endorsed by or affiliated with the Wikimedia Foundation."
  Cheap to add to the Sources list anyway.

### The REST summary endpoint (HIGH for the fields; checked live)
- `GET https://en.wikipedia.org/api/rest_v1/page/summary/{Title}`; no key,
  no account. Checked with Mammoth_Cave_National_Park on 2026-11-13. Fields:
  type, title, displaytitle, namespace, wikibase_item, titles, pageid,
  thumbnail, originalimage, lang, dir, revision, tid, timestamp, description,
  description_source, content_urls (desktop/mobile page links), extract,
  extract_html, coordinates. There is NO licence field: FLOWS must write the
  licence line itself. `extract` is the lead paragraph(s); cut it to 2 to 4
  sentences at a sentence end.
- Title lookup: the shard/MapKit name is not always the article title. Best
  safe match: Wikidata or the geosearch API
  (`/w/api.php?action=query&list=geosearch&gscoord=lat|lon&gsradius=...`)
  gives titles near a point; accept a hit only when the name matches. A wrong
  article is worse than none. (Design choice; not from a source.)
- This `rest_v1` path was live today. I did not find a deprecation notice,
  but the Wikimedia API docs are moving; the coder should handle 404/429 as
  "no summary" and not retry hard. MED.

### User-Agent and limits (HIGH for the policy, UNKNOWN for numbers)
- Policy: send an informative User-Agent, format
  `<client name>/<version> (<contact information>) <library>/<version>`;
  generic agents such as "curl" or "Python-urllib" "may be blocked", and
  Wikimedia may answer 403. https://foundation.wikimedia.org/wiki/Policy:User-Agent_policy
- This differs from the owner rule I follow for my own research fetches
  (generic agent). The app itself must NOT use "curl". It needs a product
  name and a public contact URL (a support page, not a personal email). The
  contact value is a project fact the owner must choose: UNKNOWN today.
- Rate limits: the page says limits for unauthenticated automated calls are
  being deployed in 2026; keep to 3 or fewer concurrent requests and obey
  `Retry-After` on 429. I could not read numeric limits. For a user tapping
  one stop card at a time this is far under any limit. Cache each summary
  for weeks by `pageid`+`revision` (also good for offline).
  https://www.mediawiki.org/wiki/Wikimedia_APIs/Rate_limits
- Privacy note: each fetch tells Wikimedia which place the person opened.
  Send only the article title; no device id.

---------------------------------------------------------------------------
## 1. Break rule

### FMCSA, property-carrying drivers (HIGH, checked in eCFR text, version 2026-11-01)
49 CFR 395.3, https://www.ecfr.gov/current/title-49/subtitle-B/chapter-III/subchapter-B/part-395/subpart-A/section-395.3
(the public page showed a CAPTCHA to the helper; the text came from eCFR's
own API:
https://www.ecfr.gov/api/versioner/v1/full/2026-11-01/title-49.xml?part=395&section=395.3)
- (a)(1) 10 consecutive hours off duty before driving.
- (a)(2) no driving after 14 consecutive hours from coming on duty after that
  10 hours off.
- (a)(3)(i) 11 hours of driving in that period.
- (a)(3)(ii) driving is not permitted if more than 8 hours of driving have
  passed without a consecutive 30-minute interruption (off duty, sleeper,
  on duty not driving, or a mix). Short-haul drivers under 395.1(e)(1) are
  exempt from the 30-minute break.
- 395.1 (MED, summary read): up to 2 extra hours in adverse driving
  conditions; sleeper-berth splits (7+3, or two periods of at least 2 h);
  short-haul exceptions. FLOWS should not model these (stay with the plain
  numbers; the driver's logbook device is the legal record).
- fmcsa.dot.gov summary page: UNKNOWN (403 to every fetch). eCFR is the
  primary source and is enough.

### DoD guidance (UNKNOWN as primary text; LOW from secondary quotes)
- The JTR (travel.dod.mil) was searched: no rule on a car driver's daily
  hours or breaks found. It has the 400-mile-per-travel-day / 800-mile rule
  for POV travel pay (https://www.travel.dod.mil/Portals/119/Documents/JTR/CE/CE_travel-by-POV-400-800-mile-rule.pdf),
  which is about days of allowance, not a safety limit. MED that the JTR has
  no driver-fatigue number.
- The driver-fatigue rule is in the traffic-safety issuances, not the JTR:
  DoDI 6055.04 (DoD Traffic Safety Program), AR 385-10, AFI 91-207,
  OPNAVINST 5100.12. I could not read any of them: every PDF host
  (esd.whs.mil, marines.mil) returned an HTML block page to curl.
- Secondary quotes seen (NOT verified against the instruction): "An operator
  will not drive more than 10 hours in a duty period"; "rest breaks (at least
  15 minutes) every two hours of driving or every 100 miles, whichever occurs
  first" (a Marine station order quoting the DoDI, search snippet only);
  AR 385-10 "at least eight (8) consecutive hours of rest during any 24-hour
  period" (as cited by a state National Guard memo
  https://dmna.ny.gov/safety/memos/Army_Motor_Vehicle_Operations.pdf).
- Action for the coordinator: the owner or a browser session fetches
  DoDI 6055.04 enclosure "Guidelines for Crew Rest and Operator Duty Time"
  and confirms those three numbers before they are frozen as requirements.
  Until then they are shown as proposals, not rules.

### Proposed combined default (the owner's order: FMCSA is the minimum)
(a) Trucker mode (commercial vehicle; `truckerUI`):
- Break: planned stop every 2 h of driving (the existing comfort cadence),
  and never later than the FMCSA limit: a 30-minute break must be taken
  before 8 h of driving pass. Warn 30 min before (already built).
- Daily: stop at 11 h driving, or at the 14-hour window end, whichever
  first; 10 h off before the next shift. FLOWS now tracks the 11 h and 8 h
  clocks but has no 14-hour window clock: gap.
- A 15 to 30 minute stop every 2 h is the DoD-style add-on (UNKNOWN until
  confirmed); the 30-minute stop after 8 h stays the legal one.
(b) Car mode:
- Break: 15 minutes every 2 h of driving or every 100 miles, whichever is
  first (DoD proposal, UNKNOWN until confirmed; same figure as the
  NHTSA/AAA habit the app already cites).
- Daily: warn near 8 h and call it "too long" at 10 h of driving in a
  day (DoD 10 h duty period proposal, UNKNOWN); suggest 8 h rest before
  the next drive. FMCSA's 11 h is the ceiling for any vehicle mode.
- Everything is a default the driver may shorten, never lengthen past the
  FMCSA numbers in trucker mode (settings slider max for truckers: 8 h is
  not reachable by the slider; see below).

### What the app does now (checked in the code)
- HOS clock: rust/flows-core/src/trip_vehicle.rs lines 620 to 650
  (`HOS_BREAK_DUE_SECONDS` 28,800 = 8 h; `HOS_WARN_BEFORE_BREAK_SECONDS`
  1,800; `HOS_DAILY_DRIVING_LIMIT_SECONDS` 39,600 = 11 h;
  `HOS_BREAK_RESET_SECONDS` 1,800), bridged in
  rust/flows-bridge/src/trip_vehicle.rs and wrapped by `HOSRules` in
  apple/FLOWS/Sources/Core/CrashLogic.swift lines 216 to 243 (comment cites
  395.3). No 14-hour window clock anywhere (`grep` for window found only the
  11 h "driving in window" counter, reset after 10 h: FLOWSApp.swift
  3394 to 3440).
- Chip: `hosChip` in apple/FLOWS/Sources/UI/NavigationHUD.swift line 3326
  ("30-min break due in N min", "8 h driven", "11 h limit reached"), shown
  only when `model.truckerUI` (line 432). Cars get no HOS chip.
- Trip needs (everyone, not only truckers): FLOWSApp.swift 2323 to 2370:
  `tripRestMinutes` default 120 (slider 60 to 240 in ContentView.swift
  ~4805), `tripFoodMinutes` default 210 (the "3.5 h to stay ahead of the
  8 h break" idea), fuel at 75% of range. The rest cadence becomes miles via
  `tripNeedsAvgMph` (`rebuildTripNeeds`, line 2395), so "100 miles" is not a
  separate limit. Schedule built in Rust (`TripNeeds.schedule`,
  Core/TripNeeds.swift, rust trip_vehicle.rs). Settings text in ContentView
  says "about every 2 hours or 100 miles".
- Gaps against the proposal: no 14 h window; no separate car vs trucker
  default (one 120-minute default for both); slider allows up to 4 h for a
  trucker (legal only because the 8 h chip still fires); no "or 100 mi"
  rule; no 10 h daily car warning; D4's pop-up has no source for "longer
  than recommended" yet. Rust grep for `hos`: only these constants and the
  bridge.

---------------------------------------------------------------------------
## 3. Rest places: sources

Owner rules applied: public domain first; no RU/CN/IR/NK services; no
crowd-sourced sightings; no scraping against terms; no new keys or accounts.
OSM and Foursquare stay (already licensed use).

### Public domain (US federal)
1. FHWA / BTS NTAD "Truck Stop Parking" (HIGH, queried live today).
   - Catalogue https://catalog.data.gov/dataset/truck-stop-parking ;
     DOI https://doi.org/10.21949/1404309
   - Query service (no key, no account):
     https://services.arcgis.com/xOi1kZaI0eWDREZv/ArcGIS/rest/services/NTAD_Truck_Stop_Parking/FeatureServer/0/query
   - 1,915 points. Fields: state_number, nhs_rest_stop (name), highway_route,
     mile_post, municipality, county, state, latitude, longitude,
     number_of_spots. It is the Jason's Law survey of rest areas and truck
     stops on the National Highway System. Compiled 9 April 2019, so it is
     old: opening, closures and new sites are missing. Use as a bundled
     base layer, not as live truth.
   - Licence text in the service: "work of the United States government ...
     not protected by any U.S. copyrights ... unrestricted public use."
     Public domain, HIGH. (data.gov's own record also shows a CC0 label and
     an "other restrictions" flag; the service text wins.) The service asks
     for an acknowledgement of FHWA, State DOTs, Trucker's Friend and BTS: put
     it in Sources.
   - Counts: 1,915 spots is far fewer than all rest areas (there are many
     thousand). So it feeds Truck parking and official rest areas on the
     NHS, not every state rest area.
2. State DOT open data (MED: found, licences not checked per dataset):
   New York https://data.ny.gov/d/qebf-4fd8 (rest areas) and
   https://data.ny.gov/d/mj5h-8ei4 (Thruway plazas); Pennsylvania Turnpike
   plazas https://data.pa.gov/d/hxyb-rhri ; Illinois
   https://illinois-edp.data.socrata.com/d/d458-ebzy ; Maryland welcome
   centres https://opendata.maryland.gov . No national rest-area aggregate
   was found. Per-state files are a later, optional layer: each has its own
   terms and format; check before use. Coverage is patchy, so OSM (below)
   must stay the nationwide base.
3. Also public domain, not searched here: NPS, USFS and BLM campground and
   day-use layers; USACE sites (RV overnight places). The tourist layer may
   already touch NPS data (`nps_entry_fees.json`).

### OpenStreetMap (ODbL; the app already uses Overpass)
Tags (HIGH, wiki pages read; exact sub-keys to filter on):
- Official rest area: `highway=rest_area` (no fuel), sub-tags `toilets=*`,
  `shower=*`, `caravan=*`; https://wiki.openstreetmap.org/wiki/Tag:highway%3Drest_area
- Service plaza / travel centre: `highway=services` with `toilets=*`,
  `shower=*`, `operator=*`; https://wiki.openstreetmap.org/wiki/Tag:highway%3Dservices
- Public restroom: `amenity=toilets`; filter `access=*` (drop `private`,
  `customers` unless the owner says otherwise), `fee=*` (flag `yes`),
  `opening_hours=*`, `wheelchair=*`; https://wiki.openstreetmap.org/wiki/Tag:amenity%3Dtoilets
- Parking: `amenity=parking`; filter `access=*`, `fee=*`, `parking=*`
  (layby, surface, multi-storey); trucks: `hgv=*` (yes, designated) on the
  parking or `amenity=fuel`; https://wiki.openstreetmap.org/wiki/Tag:amenity%3Dparking
  and https://wiki.openstreetmap.org/wiki/Key:hgv . The helper did not
  confirm `capacity:hgv` as documented: treat it as optional.
- Showers: `amenity=shower` (`fee=*`, `access=*`); or `shower=yes` on
  `highway=services` / `amenity=fuel`.
- Weigh stations: `amenity=weighbridge` (truck scales; the wiki also lists
  `service=weigh_station`); https://wiki.openstreetmap.org/wiki/Tag:amenity%3Dweighbridge .
  Coverage in the US is uneven (MED/LOW). Official inspection stations
  are not a federal layer; state DOT lists are the cross-check.
- Hotels: `tourism=hotel`, `tourism=motel`. Restaurants: `amenity=restaurant`,
  `amenity=fast_food`, `amenity=cafe` with `cuisine=*` (the key the cuisine
  buttons need); https://wiki.openstreetmap.org/wiki/Tag:amenity%3Drestaurant
- Public Overpass fair use (HIGH): under about 10,000 queries and 1 GB a day
  on a public instance, no parallel scripts, identify the app. The app
  already has the mirror ladder (`LiveHazardFeedFetcher.overpassElements`;
  owner note: always use it). Credit "(c) OpenStreetMap contributors" with
  the ODbL link, https://www.openstreetmap.org/copyright (the exact string
  was not found in the page the helper read: confirm in a browser).

### Chains' own published overnight policy (answer for owner answer 8)
- Buc-ee's: UNKNOWN as a primary page. buc-ees.com/faq returned 404. Several
  news and travel sites quote the company FAQ as "No" to staying or
  resting in the lot, for safety and security, and say it cannot hold
  vehicles for a long time (LOW):
  https://travel.yahoo.com/advice/travel-tips/articles/sleep-rv-buc-ees-parking-021300543.html ,
  https://wbkr.com/sleep-vehicle-bucees/ . Nothing on semi trucks found.
  The owner's answer (Buc-ee's for restrooms only) matches these. Do not
  list Buc-ee's as parking, sleeping or truck parking until the company
  page is read.
- Love's: the official RV Stops FAQ https://www.loves.com/promos/lovesrvstops_faq
  (HIGH that it was read) does not state an overnight rule; it promises
  showers, laundry and RV parking. Overnight stays are said by third-party
  guides to be allowed at most sites, varying by site (LOW). The owner's
  answer (Love's for restrooms and sleeping) rests on that LOW evidence:
  show it as "usually allowed, ask the store", not a promise.
- Pilot / Flying J: a spokesperson told MySA that extended and overnight
  parking is for RV and commercial drivers (LOW, press quote):
  https://www.mysanantonio.com/news/local/article/can-you-sleep-at-pilot-gas-station-22334069.php .
  TA / Petro: the official page only lists credits for "a reserved parking
  space" and showers (MED): https://www.ta-petro.com/professional-drivers/earnifypro/rules-and-faqs/ .
- None of these chains publishes a parking-availability feed that I found,
  and scraping their pages would go against their terms, so do not.
  FLOWS's own bundled shower tables (`loves_city_showers.json`,
  `pilot_city_showers.json`, `ta_petro_city_showers.json`,
  `truckstop_showers.json` in apple/FLOWS/Resources) already cover showers.
- Recommended rule: a place can be "Sleep OK" only if (1) NTAD or OSM says
  truck or rest parking (`hgv`, `highway=rest_area`, NTAD row), or
  (2) the brand table says overnight allowed (Love's, Pilot, TA, Petro);
  Buc-ee's never. Also say "state rules vary" on state rest areas (many
  states cap stays at 2 to 24 hours; not researched, UNKNOWN).

### Foursquare shard (already in the app)
Group 7 "rest/truckstop" = FSQ labels `truck stop` or `rest area`
(scripts/fsq_places_to_tsv.sh line 113). Use for brand and name; the
category set is coarse.

---------------------------------------------------------------------------
## 4. What the app does now, per Trip Options button

Important: the Trip Options view is not built yet (P7 is new). The
buttons map to `POIService.Kind` in apple/FLOWS/Sources/Core/POIService.swift
(the bottom-bar kinds today). All use one `search(...)` function (line 585).

Method for every kind (POIService.search): (1) the driver's remembered
everyday places (`EverydayPlaces`, not tourist/weigh); (2) up to
`flows_places_search_center_cap` centres spread along the remaining route;
at each centre, one Apple `MKLocalSearch` per query word (natural-language
query, optional category filter, region box from the Rust kind policy);
(3) the offline Foursquare places shard `PlacesStore` for the kind's group
bytes (rust places.rs `kind_policy`, lines 572 to 590; Rest, Truck parking
and Showers all read group 7); (4) dedup by name and place; (5) filters
by kind; (6) Rust ranking (`rank_along`: ahead metres, detour metres, first
eight). Overpass is NOT used for any of these places. It is only used for
hazards, speed limits and route attributes (LiveHazardFeeds.swift 1144,
1194, 1317, 1357, 1405; RouteAttributes.swift 329).

| Button | Queries / filter now | Notes |
|---|---|---|
| Tourist stops | MK queries "museum", "state park", "zoo", "historic site" (touristQueries, line 327); no category filter; 5 centres end to end; `isAttraction` name/category filter (line 403) | shard group 5; `spreadAlong` over the route, 8 rows |
| Fuel | MK `.gasStation` (or `.evCharger`) + fuel queries; prices from live or state estimate | shard group 0 |
| Food | cuisine picker, then `.restaurant/.cafe/.bakery/.foodMarket`; ratings via Yelp/Google when a key exists | group 1; no cuisine tag from OSM yet |
| Showers | MK, no filter; queries "truck stop", "travel center", Love's, Pilot, Flying J, TA, Petro (line 368); brand table `ShowerAvailability` | group 7 |
| Weigh stations | MK, no filter; "weigh station", "truck scales CAT scale"; location-only dedup | no shard group; not a habit kind |
| Hotels | MK `.hotel`, "hotel", "motel" | group 3; price from `hotelInfoProvider` |
| Rest stops | MK, no filter; "rest area", "welcome center", "service plaza" (line 338) | group 7; has `empty_fallback` |
| Truck parking | MK, no filter; "truck parking", "rest area truck parking", "truck stop", "rest area"; then `truck_parking_admissible` keeps names with truck / travel center / rest area / service plaza / weigh station or a truck-stop brand, and drops rental, dealer, repair and sales names (rust places.rs) | group 7 |

### Why Rest shows Amtrak stations and paid parking (found by reading)
1. Rest has no name or category filter at all (`poiFilter` returns nil for
   `.rest`, POIService.swift line 108; no `isRest...` filter like Tourist's
   `isAttraction` or Truck parking's `truckCanPark`, lines 707 to 722). Apple's
   natural-language search is fuzzy: "welcome center" and "service plaza"
   match train stations, visitor and ticket centres, and parking lots. Every
   MK hit is kept.
2. Rest also reads shard group 7, and `empty_fallback` is true for Rest
   (places.rs line 589): when ranking drops every hit, the nearest raw hits
   are shown anyway (`emptyResultMessage` path), so non-rest places appear
   instead of "none ahead".
3. The only parking fee logic (`BrandKnowledge.parkingFee`, line 856) runs for
   kind `.parking`, so a Rest list never filters paid lots out.
4. Amtrak: the bundled `amtrak_stations.json` is used only by route choices,
   not by POI search. The Amtrak rows come from Apple's search, and the
   shard's transit group 6 is a separate group that Rest does not read; so
   MK is the source (MED: not reproduced on a device; the code path is
   certain, the exact queries that return Amtrak are inferred).
Fix direction (design call): replace the MK-name approach for Rest with an
allow-list by source: NTAD rows, OSM `highway=rest_area`/`highway=services`
with `toilets`, OSM `amenity=toilets` (public, free, `access` not private),
OSM `amenity=parking` with `hgv`/`access` allowing overnight, and the brand
table; drop transit and any `fee=yes` parking; disable `empty_fallback` for
Rest.

### Tourist stop name, cost and website now
- Name: `stop.item.name`, the Apple `MKMapItem` name, or the shard
  record's name when the hit came from the Foursquare shard (POIService
  lines 682 to 689). Card: apple/FLOWS/Sources/UI/TouristStopCard.swift
  line 39 (`stop.item.name ?? "Stop"`).
- Cost: `TouristInfo.feeNote(name:table:)` (Core/TouristInfo.swift line 70;
  rules in rust tourist_info.rs). It matches the cleaned name against the
  bundled NPS fee table `nps_entry_fees.json`; another national site gets
  "most are free", anything else gets "prices vary". It is a name match,
  not a lookup of the place's real price.
- Website: the card's `Link("Their website →", destination: stop.item.url)`
  (TouristStopCard.swift ~line 85). `item.url` is Apple's URL for the place,
  or the shard's `website` field. Stars, hours and the business link come
  from `RatingsProvider` (Google or Yelp, only if a key is set).
- Wikipedia: not used anywhere yet (grep found only graph-test comments).
- P8 gap: summary, the website button and the cost line placement are all
  new; no fetch layer exists. A Wikipedia fetch must go through the app's
  existing throttled network helper (`ThrottledNet.fetch`, used by Overpass).

---------------------------------------------------------------------------
## Open items for the owner or coordinator
1. DoD driver-fatigue numbers (10 h duty, 15 min per 2 h or 100 mi, 8 h
   rest) are unverified; a browser fetch of DoDI 6055.04 is needed.
2. A public contact URL for the Wikimedia User-Agent (not a personal email).
3. Buc-ee's and Love's overnight statements rest on non-official sources;
   confirm on their pages before showing "sleep OK".
4. NTAD parking is dated 2019; decide whether to refresh from state lists.

## Addendum 2026-11-13: DoD driver-fatigue numbers (browser try)

One Haiku helper tried once in the built-in browser. The DoDI 6055.04 PDF (esd.whs.mil/Portals/54/Documents/DD/issuances/dodi/605504p.pdf) came back as a file download, so no text was readable; the DoD issuances index did not list 6055.04. AR 385-10 (armypubs.army.mil, PUB_ID=1011941) shows only an index row (ACTIVE, 07/24/2023), no regulation text.

Result: unverified, owner accepted 2 h / 100 mi. No DoD or Army driver-fatigue figure is quoted anywhere in this plan.
