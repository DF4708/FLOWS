# Owner round 2026-11-14: plan

Status: PLAN ONLY. No code has been changed for this round yet.

## Where the feedback is kept

- Your words, whole, with the five keys and IDs left out:
  `~/.claude/projects/-Users-soulary-Documents-Coding-Files-FLOWS/drafts/owner-round-2026-11-14.md`
- Your eight example pictures, the two extra pictures and the Smartcar QR code:
  `~/.claude/projects/-Users-soulary-Documents-Coding-Files-FLOWS/drafts/owner-round-2026-11-14-pictures/`
- This plan is the task list. Every line of the feedback has a number below.

## How the work is done

- By hand, no sub-agents. One FLOWS copy open at a time.
- Compare against the backup first (tag `backup/pre-waterfall-2026-11-12`, 3efb08a). Where the backup did it right, its behaviour comes back.
- Only what you named is changed.
- After each phase: Mac and iOS typechecks, the central seeded test with new cases, the screen sweep, the demo trip, and my own walk of each touched screen. Then I ask you to look.
- The land gate runs before anything is committed to main.
- Step 0, before any new work: a checkpoint commit of the current 43 changed files on the work branch (not main), so this round can be undone on its own. Needs your yes.

## Order

1. Phase A: things that worked on the backup and broke
2. Phase B: routes screen and Trip Options
3. Phase C: live driving screen
4. Phase D: Radio
5. Phase E: places, hours, parking, phone
6. Phase F: walkthrough questions and settings
7. Phase G: walkthrough pictures
8. Phase H: tutorial, and download and delete of the intro content

Reason: A gives back a working app. B to E are the screens you use every trip. F and G are seen once. H is new and the largest.

---

## Phase A: broke since the backup

- A1. Main screen layout as on the backup: risk legend showing, risk marks with icons on the map, route menu centred at the bottom.
- A2. No live weather or risk on the map. Find the cause first (feed, drawing or a switch).
- A3. GPS toggle turns grey when you click outside the app.
- A4. Edit (blue location button) back to the main screen leaves the Vehicle limits icon up before a "Where to?" is given.
- A5. GO waits for the map zoom to settle and needs a second click. GO must open the next menu at once.
- A6. Button taps are slow again. Measure with the tap-delay method against the backup, then fix.
- A7. Closing Trip Options leaves you stuck. It must shrink to an icon at the top right like the others.
- A8. Top centre driving window is gone: turn-by-turn, street names, lane guidance, compass. Bring it back.
- A9. Default view rule from the backup: before driving keep the whole route in view, shrinking menus not in use; after 10 seconds without map touches go back to the default view; while driving the default is the zoomed view of the vehicle.
- A10. Vehicle icon still shows its turn view during a left or right turn.
- A11. Driving route line starts a block away from the GPS position. The road and lane to drive are bold green.
- A12. Tapping a map mark (for example Domino's) is slow to open its box.
- A13. Read the backup against the work branch for any other bug the Sonnet round brought back, and list them for you.

### Phase A results (2026-11-14, checked by hand in the debug copy)

- A1 done. Planner bottom centre, info card above it, map key bottom left.
- A2 no code cause found. There were no hazards in the area when checked. Needs a look on a day with real alerts.
- A3 done. The GPS and Round trip switches keep their colour when the app is not in front.
- A4 does not happen in the current build. The copy in Applications is an older build from 12 November.
- A5 done. GO opens Trip Options at once when Plan Trip is on. Without Plan Trip the button shows "Checking weather" until the road is scored.
- A6 measured: opening Trip Options takes about a quarter second in the debug build. No large delay found. Not yet compared with the backup build.
- A7 done. Trip Options shrinks to an icon right under the gear, and the icon brings it back. Cause of the stuck state: a late zero height removed the window's place.
- A8 does not happen in the current build. The top window with the turn, street and compass is there.
- A9 done in part. After 10 seconds without a map touch the view goes back: the whole route before driving, the vehicle while driving. Menus do not shrink by themselves; the route is fitted into the free map area between them instead.
- A10 no change needed. Same code as the backup.
- A11 done. Bold green line while driving, with a dotted lead-in from the vehicle to the start of the road.
- A12 same code as the backup. Could not be timed by tool because the map moves under the pointer. Needs the owner's check.
- A13 read by removed functions and views (backup against branch). Every removed piece has a replacement. One behaviour differs on purpose: the fuel question is now four percent buttons instead of the dial card.
- Demo trip: 28 of 29. "The drive goes to the stop first" timed out: the directions answer for the stop leg took more than 20 seconds. The stop was still reached and the trip arrived.

## Phase B: routes screen and Trip Options

Legend and limits windows
- B1. One X size everywhere: as tall as the first line, as wide as it is tall. It must not make the Risk % line or the box taller. Same on Vehicle limits.
- B2. "Clear" on the legend is truly see-through. 0 % risk draws nothing.
- B3. Legend tick marks get a "0" on the left.
- B4. No scrolling needed for Risk legend, Vehicle limits, or the route edit window.
- B5. Each Vehicle limits slider title and the road clearance section get a "v" on the right to fold it. All open by default.

Route cards
- B6. Hide "Overall Clear" when every route is Clear. A benefit shows only when it tells routes apart.
- B7. Answer owed: why every route says "Couldn't check for closed roads on part of this route". Fix if it is a fault.
- B8. Answer owed: what Efficient counts now (hills, wind, idling in traffic) and how it differs from Cheapest. Then make the two clearly different.
- B9. Tolls: green "+$X toll est." on the route card, and a blue toll mark on the route where a toll is expected.
- B10. Red border-crossing mark on the route where an inspection is needed (country borders, government alert feeds).
- B11. Routes and Plan Trip toggles: same width, same text size, weight and font. The two rows together are as tall as one travel button.
- B12. Ferry: no Google search links where FLOWS already knows there is no ferry. Answer owed on how complete ferry and ship routing is.
- B13. Rental car: its own pink "Buy" button, with words for where and when on the route you would use it.

Trip Options
- B14. GO as wide as the menu.
- B15. Print button does not work. Fix.
- B16. A line between the heading ("Fuel stations along this route") and the rows, for every button.
- B17. "Add stop" gets a blue microphone left of the text box.
- B18. Every button gets its own icon, like the rest of FLOWS.
- B19. Trip Options loads too slowly. Measure and fix.

### Phase B results (2026-11-15, checked by hand in the debug copy unless it says otherwise)

- B4. Seen: Vehicle limits (all parts open), the Risk legend and the trip line with Edit all show at the default window size with no scrolling. Two causes fixed. The limits card was about 20 px too tall (rows tightened). The map key could be sent to its icon with the whole column free, and then never came back: a first short measure put it under the 120 px floor (`WindowLayout.floorHeight`).
- B11. Seen: every toggle half is 49 pt wide, the two rows line up.
- B12. Seen: "No ferry for this trip" with only the cruise link.
- B13. Seen: pink Buy button with where and when words.
- B14. Seen: one press on GO works anywhere on the button (only the letters took the press before; a press beside them moved the map). GO in Trip Options is as wide as the menu.
- B15. Cause fixed: the Mac copy had no permission to print, so the print call was dropped. The permission is in the build (also the one Save PDF needs). Not seen: I cannot open the printer menu from the background.
- B16. Seen: line under the heading.
- B17. Seen: blue mic left of the box. Not pressed (it asks for the mic permission the first time). The Mac now has a real listener.
- B18. Seen: an icon on every Trip Options button.
- B19. Trip Options opened in well under a second. The slowness was most likely the GO press bug in B14. Owner to retry.
- Not seen: B9 toll marks and B10 border marks (no toll or border road among the recent places).
- Open: "Your routes" in Vehicle limits stays on "grade… bridges… weight…" while the public road-data servers do not answer.

## Phase C: live driving screen

- C1. Remove the streaming surface button from the bottom centre window.
- C2. Every window opened from the bottom centre bar sits right above it, no wider than it, with the same gap as the bar has to the window's bottom edge (a share of the window size).
- C3. Those windows get a 50 % see-through background only (now black).
- C4. Towing window: above the bar, no wider, as close to the bar's height as it can be without scrolling.
- C5. Towing sliders: a red line shows the new most as the other slider moves (towing weight against vehicle weight).
- C6. Vehicle weight slider starts at the maker's empty weight, not a flat 2000 lb. For box trucks with no data, use the box size and resale weights (U-Haul by size).
- C7. Box truck and trailer size feed the height limits used in routing by default. Asked in the walkthrough and in Settings.
- C8. Fuel and speed window: its X sits above the "F", does not make the box taller, does not cover the green arc. The window sits at the same height as its icon, so the X lands where the round icon was.
- C9. The "car with magnifying glass" icon shows your own vehicle picture (bus, truck and so on).

### Phase C results (2026-11-15, checked by hand in the debug copy at 1460 x 812 unless it says otherwise)

- C1. Done. The streaming button is gone from the bar.
- C2. Done and seen for Towing, the stop lists and Radio: right above the bar, at the bar's width, 17 px gap above the bar and 17 px below it. The Radio list is taller than the room and runs up under the directions window; that is fixed in Phase D with the rest of Radio.
- C3. Done. Background only is half see-through. Map labels show through behind the words; say if you want it less see-through.
- C4. Done and seen. Towing window 178 px tall, bar 150 px. It grows when it has warnings to show.
- C5. Done and seen in a drag. With 19,100 lb on the hitch the vehicle line drops to the left end and both limit boxes turn red.
- C6. Done and seen. A 15 ft box truck starts at 8,115 lb, marked "estimate". Lightest-trim figures come from NHTSA vPIC; box truck figures from U-Haul's truck pages.
- C7. Done. Seen in Settings under "Vehicle limits" (Box size menu for box trucks, Trailer height slider) and in the walkthrough page "How tall, and how steep?", which now has one row per control so all fit without scrolling (147 px of 227 allowed with three rows; the box row adds one). Picking a box size sets the height and turns the low-bridge check on. While towing, the taller of truck and trailer is used. Not seen: the box menu inside the walkthrough (menus cannot be opened by my test tool); same picker as Settings. No published outside heights were found for rental trailers, so trailer height is a slider.
- C8. Done and seen. The window's top is at its icon's height, the X is where the icon was, above the "F" and clear of the green arc.
- C9. Done and seen with a truck picture.
- Checks: Mac and iOS typechecks pass, demo trip 29 of 29. Phone and iPad sizes not looked at yet.

## Phase D: Radio

- D1. Title "Emergency radio" becomes "Radio".
- D2. Thicker line between radio types.
- D3. When a type's own list reaches its end, the big list keeps scrolling to the next type.
- D4. Search boxes: brighter white outline, blue microphone on the left.
- D5. Spotify bug: tapping Spotify stopped the Apple playing mark and changed the subtitle while Apple was still playing. A mark and subtitle change only after the new source really starts.
- D6. "On device radio" alert stations move under Emergency weather radio, which is renamed "Emergency radio".
- D7. A play button for each road and weather emergency stream, or the local station to tune by hand, by GPS position.
- D8. Scanner: check whether Police, Fire, Medical do anything. Fix.
- D9. In a red area the Emergency radio weather station for that alert turns on by itself.
- D10. Type order (AM/FM, Streaming, Scanner, Emergency radio) follows use: most used on top.
- D11. Streaming genres match the AM/FM list where possible. Each plays the service's own kept-fresh top playlist, then the second, third, then loops.
- D12. Genre order: A to Z at first, then most picked on the left.
- D13. "+ Add" button, always first, same size as a genre button. It opens the streaming app; the playlist you start there comes back as a custom button with a CD icon and the first 10 letters of its name, with its own use count.
- D14. Remove the "Station list: radio-browser.info..." line.

### Phase D results (2026-11-15, checked by hand in the debug copy at 1460 x 812 unless it says otherwise)

- D1. Done and seen. The card says "Radio". The trucker title stays "Trucker radio".
- D2. Done and seen. A 3 px line sits between the radio types.
- D3. Done and seen. The card is one list with one scroll bar on the right. The station rows no longer scroll inside their own box, so the wheel rolls from one type into the next. The card now fits between the directions window and the drive bar (the Phase C leftover), and the last row ends clear of the edge. With stations found, AM/FM can be up to 30 rows long before the next type.
- D4. Done and seen. All three search boxes have a bright outline and the blue microphone on the left.
- D5. Done and seen for the failing case. Pressing Spotify asks Spotify to play first. This Mac has no Spotify running, so the card said "Spotify did not start. Nothing was changed." and the Apple row, its mark and the "Streaming" subtitle stayed. Not seen: the good case where Spotify does start, which needs Spotify signed in.
- D6. Done and seen. One section named "Emergency radio": the weather station picker, then nearby weather relays, then the road alert stations.
- D7. Done and seen. Each online stream has a play button (the picked relay, plus the three nearest others with miles). Over-the-air ones show "Car radio" and the dial numbers to tune by hand. Not done: the local NOAA weather frequency by GPS. FLOWS ships only the 67 online relays, not NOAA's transmitter table. NOAA publishes that table free; say if you want it added.
- D8. Checked. The three buttons did work before, but only on the map marks and spoken calls, so a press showed nothing in the card. Now a press also narrows the city list (Police off dropped the San Francisco police row; seen).
- D9. Done in code, not seen (no red area on the test trip). When the check point within 5 miles is red and has an alert not yet played, the nearest online weather relay turns on and FLOWS says so once per alert. The nearest relay can be far away (91 miles from Milwaukee), so it may speak for another area.
- D10. Done in code. The order is fixed when the card opens (so rows do not jump under a finger) and follows use counts, with the type used last on top. Not seen reordered, because presses in the debug copy write to your own counts; I kept presses to one.
- D11. Done in code. Streaming shows the same 11 kinds as AM/FM. On Spotify (signed in) and on Apple Music on iPhone (needs the MusicKit service turned on for the app, an Apple portal step) a kind plays the service's top playlists in turn and loops. Not seen playing: neither is set up on this Mac. On the Mac, Apple Music still plays your library by kind.
- D12. Done and seen for the start order (A to Z). Most picked moves left the next time the card opens.
- D13. Done and seen: "Add" is first with the genre button shape. Not seen end to end: it needs a playlist playing in the service. On the Mac with Spotify it needs the Spotify sign-in, because the Mac app tells FLOWS the song, not the playlist. There is no remove control for a custom button yet (not asked for).
- D14. Done and seen. The line is gone.
- The use counts are a new stored habit. They are kept in the protected store and "Erase everything learned" clears them.
- Checks: Mac and iOS typechecks pass, demo trip 29 of 29. Phone and iPad sizes not looked at yet.

## Phase E: places, hours, parking, phone

- E1. Hours for every kind that lacks them (Fuel and others).
- E2. Red "Closed" with the reopening time in plain colour in brackets, or "(Permanently)". Green "Open" with the closing time, or "(Always open)".
- E3. Paid parking: a link to the provider for national brands in the USA, Canada, Mexico; a price where one can be had; the mark in the brand's letters and colours; open hours where they apply (for example park lots).
- E4. Blue phone number on place boxes and Add stop rows. Tapping it calls.
- E5. Call window on the left, level with and about the size of the fuel and speed window: answer, mute, FaceTime, end. See question 5.

### Phase E results (2026-11-15, checked by hand in the debug copy at 1460 x 812 unless it says otherwise)

- E1. Done in code and seen on Food, the tourist card and the Parking list. Every kind now asks for hours, and the lookups run side by side. Hours still come only from Google Places or Yelp, so they need one of those keys. OpenStreetMap's opening_hours tag could be a free source; say if you want it.
- E2. Done. Seen: green "Open" with the closing time. Not seen: red "Closed" with the reopening time and "(Permanently)", because nothing on the test route was closed. The rule for both is one pure function in a listed Core file.
- E3. Partly done. Company-named lots get a tile in the company's letters and colours and a link. The link goes to the company's front page, not to the lot. No price per lot: that needs a booking partner (see the partner notes). The colours are from memory and need your eye. "Public Parking" is not a company, so it gets no tile ("PP" belongs to Premium Parking). Not seen in the running app: no company lot is near the test route.
- E4. Done and seen. The phone number is blue on the tourist card and on the Parking list rows. Tapping it calls. Still to look at: the box for a place tapped on the map, in the simulator.
- E5. Partly done, on purpose. Apple does not let an app answer, mute, switch to FaceTime or end a phone call. The card shows the call's state only. It sits on the left, level with the fuel and speed window, on the drive screen only. On the Mac it leaves after 20 seconds.
- Leftover from C3: the half see-through drive windows let map names show behind their text.
- Checks: Mac and iOS typechecks pass, format clean, demo trip 29 of 29.

## Phase F: walkthrough questions and settings

All scenes
- F1. Radio muted: the radio object and the floating notes are hidden. Unmuted: they come back.
- F2. Music fades out when the last screen ends.
- F3. Walkthrough picks are saved for good in Settings and can be changed there. Check each one.
- F4. Next pressed with something missing: a short pop-up says what still needs an answer.
- F5. No scrolling inside a question window. Questions fade in and out in sets that fit.
- F6. Small icons beside or as the options.

Welcome
- F7. First screen becomes a moving infographic that sells FLOWS: Foster Logistics, Operations, Weather, and Safety; all local, no data collection; one map from government weather, water, fire, air, radiation, quake and road feeds; knows forecast rain from a flooded road; climate and season aware; terrain flood model; open and works offline; Trucker mode; vehicle and towing; mixed travel types; learning; risk map; live alerts for North America. The car scene becomes screen two. Later questions are spread evenly.

Beach screen ("Your settings")
- F8. Menu smaller.
- F9. Toggles become smooth sliding switches like iPhone's, keeping FLOWS colours and the words on the switch.
- F10. Warmer wording for "Agree to the terms" and "Speak the turns".
- F11. Terms link text widened to cover US trademark, patent and copyright law. I draft; a lawyer should read it.
- F12. Light, dark, follow the sun: the scene's sky switches between daytime, moonlit, and the current scene.
- F13. Radio speaker pulse follows the beat, if the audio allows it.
- F14. Apple Music: "Test" passes but "Apply" does not turn green. Fix.
- F15. Spotify token box refused the Client ID and Secret. Find why. See question 2.
- F16. Answer owed: the two Apple affiliate programs and whether FLOWS uses them.

Emergency contact (new questions)
- F17. Ask name, phone number, address of the emergency contact, with a button to pick it from the iPhone's contacts.
- F18. Answer owed: does the crash alert text the contacts by itself if the driver does not answer in about 2 minutes? See question 4.

Garage questions
- F19. Box trucks: no separate box-truck choice. Makers' cutaways show a box truck model (E-450 Econoline Box Truck; Isuzu; the kinds U-Haul and DHL sell). A size slider appears, in feet first, with metric.
- F20. Make and model set the vehicle kind and the picture by default, until changed under "Pick your picture".
- F21. Height slider and Steepest road slider become two questions, the second fading in.
- F22. Steepest road goes up to the steepest road in the USA.
- F23. Green, yellow, red tick lines on the Height and Steepest road sliders from the maker's figures. Where none, common sense (box trucks about 11 ft).
- F24. Green, yellow, red tick lines on the Rest and Food sliders from government and official advice on long drives.
- F25. Smartcar: use your connect link and the QR code (cropped). No words telling the user to become a developer.

Bedroom questions
- F26. Favourite places: name and address can be edited; the top three matching addresses show while typing; "Find" becomes "Save", green when saved; an address with no match can still be saved.
- F27. At the top: ask to bring in saved places from the phone, where it is possible. See question 6.
- F28. A "|" between the "-" and "+" beside Your favourite places.
- F29. Google Places, Yelp and TomTom key boxes refused your keys. Find why and fix the boxes. See question 2.

### Phase F results so far: the phone walk (2026-11-15, iPhone 17 simulator, upright 402 x 874 and on its side 874 x 402)

Every page was walked on its side and the first pages upright. Finish was not pressed. What the walk found and fixed:

- Card foot. Where Back and Next lie over the card's foot (upright phone), their room is kept below the scrolling part, so no question slides under them.
- Foot fade. When a card has to scroll, its last 16 pt fade out, so it is plain there is more.
- Button widths. The corner room is measured from the buttons as drawn, so a phone on its side keeps the card clear of them.
- Finish is wider than Next. On the last page that put the card 4 pt under the button, which left an empty foot and hid the place rows. The card now gives up width (520 down to 480) before the buttons lie over it. Seen: the hint shows and the rows scroll.
- Garage card on its side. 28% of 402 pt cut the make menu in half. The garage card now has a floor of 146 pt there. The picture zooms a little to keep the car above the card, and the radio is cropped off at the top left.
- Welcome tiles wrap at one size on small screens.
- Debug copy only: this round's sweep sizing clipped the whole screen to the safe area, so the pictures stopped short of the status bar and home bar. It now clips only while a sweep size is set. A real install was never affected.
- Left as they are: on its side the model list, colours, food kinds and crash contact fields scroll with the fade (they cannot fit 402 pt). The model step's subtitle is cut at the card's top edge once scrolled.
- Mac: the walkthrough's first two pages look the same as before these fixes.
- F3 checked by reading the code (2026-11-15): every pick the walkthrough saves has a control afterwards. The switch rows are the same shared list in Settings. Vehicle, fuel, picture, colour, height, trailer, box length, steepest road, tyre sensor, zoom, rest and food minutes, crash contact, text size, 3D map, police and fire, screen light, trucker mode, spoken turns and music are all in Settings. Two live outside Settings: "Meal timing" is in the trip options, and favourite places are added from the planner (Settings can remove them). The terms answer is saved and has no off switch, on purpose.
- F14 found and fixed in code (2026-11-15). "Apply" in the owner's note is the Apple Music button. On the Mac the check always said no, because it only asked MusicKit, which FLOWS uses on iPhone. A Mac plays through the Music app, so the Mac check now asks whether FLOWS may send the Music app commands (`MusicController.appleMusicReachable`). It reads the play state only, so no music starts. It opens Music if it is closed. Not pressed yet on the Mac: the first press makes the Mac ask to let FLOWS control Music, which is the owner's to answer.
- F15 found and fixed in code (2026-11-15). The box wanted a one-hour token and tested it against the player, so a Client ID or Secret could never pass. The box now takes the Client ID alone. Test opens Spotify's own sign-in page; Spotify sends the driver back to `flows://spotify`; FLOWS swaps the one-time code for a token with a one-time code check (PKCE) and no Client Secret. The long-lived pass is kept in the Keychain and buys a fresh token each hour and at launch; a 401 buys one and sends the command again once. Clearing the token by hand ends the sign-in. Spotify's rules checked 2026-11-15: custom return addresses are still allowed (developer.spotify.com blog, 2025-02-12). Owner steps: add `flows://spotify` as a redirect address in the Spotify app, paste the Client ID, press Test, sign in. Not seen end to end: it needs the owner's sign-in. The older "Spotify token" key box in Settings is unchanged and still works for a pasted token.
- F11 drafted (2026-11-15). The terms sheet now has three new parts: who owns FLOWS (US copyright law, Title 17; US trademark law, the Lanham Act, Title 15; US patent law, Title 35, "wherever a patent is applied for or granted"), what a user may and may not do, and that the terms follow US law. It names David B. Foster as the owner, from the file headers. It claims no patent that does not exist and names no state. A lawyer must read it before release: plain words in an app do not make terms binding by themselves, and the state whose law governs is the owner's and the lawyer's pick.
- Phase F open items now: none in code. F1, F12 and F13 go with the Phase G pictures. F1, F12 and F13 go with the Phase G pictures.

## Phase G: walkthrough pictures

Depends on question 1. The tasks either way:

Car on the coast
- G1. People: natural bodies, finer detail, real eyes, right size for the car.
- G2. Wheels turn. Windshield gets its rear corner post. Steering wheel lower and joined to the car.
- G3. Foam only where a slope meets the sea.
- G4. Slopes above the road, or with no road, are green. Below the road stays rock.
- G5. White gulls, more than one.
- G6. People on the beach move.
- G7. Wind moves clothes and all hair, and the woman's hair is fuller.

Beach couple
- G8. Remove or explain the tan block between them; the man's hand is whole and in front of the towel.

Garage
- G9. Car, people, objects and room at one true scale. The 18-wheeler shows the cab only.
- G10. One sun in the windows. A few far clouds pass. The sky follows the light, dark, follow-the-sun pick.
- G11. The man under the car is the same man. The woman sweeps and looks out of the window.
- G12. The wrench works on the parts under the car, for every vehicle pick.
- G13. Steam from the mug. Mug sized to the radio. Radio feet on the table. Radio not over the vehicle.
- G14. Charging panel on the wall. Fuel can yellow.
- G15. A bar hangs from the roof in front of the vehicle, rises and falls with the Height slider, green, yellow or red.
- G16. Jacks lift the front with the Steepest road slider, green, yellow or red.
- G17. Boxes sit on the shelf. Old-style shop logos on them with no live trademark.
- G18. The clock shows the real time.

Bedroom
- G19. Nightstand beside the bed.
- G20. Same man and woman. Her head joined, limbs natural. His face drawn.
- G21. Cat tail moves smoothly at both ends of its swing.
- G22. Typing stays inside the screen.
- G23. A family photo on the wall.
- G24. Notes float above the PC when the radio is not muted.

Files
- G25. Walkthrough pictures stored in packed forms (WebP, WebM).

### Pictures received 2026-11-15

17 pictures came in the chat. Every prompt (1, 2a to 2d, 3a to 3c, 4a to 4d, 5a to 5d) has its picture, plus one FLOWS banner that was not on the list. Chat copies are kept, untracked, in `drafts/owner-pictures-2026-11-15/` (pic-01 banner, 02 cat, 03 woman at the computer, 04 man asleep, 05 bedroom, 06 shop labels, 07 woman sweeping, 08 man on the creeper, 09 garage, 10 radio, 11 couple, 12 beach, 13 beach people, 14 wheel, 15 car, 16 reference sheet, 17 coast with bridge).

Seen on a first look:
- The chat copies are packed with loss, so the pink is not one exact colour. The original files give a cleaner cut.
- Shop labels (4d) are about 60 by 35 pixels each in the picture. Fine on a box on the shelf, too coarse for anything larger.
- Woman at the computer (5c) has green screen light across the face and chest. The earlier rule was natural skin with only a thin green rim.
- Car (2b): the windshield glass is a purple close to the cut-out pink and needs its own mask.
- Banner: no place named for it yet.

### Phase G design (how the pictures are put together)

- The four painted pictures are the backgrounds (coast, beach, garage, bedroom). `scripts/build_walkthrough_art.sh` cuts the people, car, wheel, radio, cat and labels out of their pink ground and packs everything as WebP in `apple/FLOWS/Resources/WalkthroughArt/`. If the files are missing the walkthrough falls back to the pictures Rust draws.
- `PaintedSceneView.swift` lays each scene out on a 2000 by 667 stage and draws the moving parts over the painting: turning wheels, hair in the wind, gulls, light on the water, the walkers and the ball, the sweeper, the man on the creeper, mug steam, the cat's tail, typing, the sleeper's breathing, notes.
- The garage vehicle is still drawn by Rust (`pixel_art::vehicle_layer`), alone on a see-through ground, so every pick and colour works. Its own cast shadow is left out; the garage lays one shadow on the floor.
- Screen light: Sun keeps the painted sunset. Light turns the sky blue, covers the painted setting sun and puts one sun high. Dark drains the orange and lays a blue night over the scene with a moon where the sun was. The coast's sky follows the real ridge line, and a small cut-out (`wt_coast_sky.webp`, made by the same script) marks the sky between the trees at the left edge. Indoors only the window sky changes.
- Muting the radio hides the radio and the notes in every scene. Unmuting brings them back.
- The height bar and the jacks read the same figures as the sliders (`GarageGauges`), so colours always agree. The jacks tilt the vehicle by the real angle picked, held back only when a tall vehicle would leave the room.

### Phase G results (2026-11-15, checked by hand: Mac debug copy at 1456 x 834, iPhone 17 simulator upright and on its side)

Seen working
- Coast: car crosses the whole road with turning wheels and blowing hair, several white gulls, walkers and a ball on the little beach, light on the water. Sun, Light and Dark all checked on both. Light has one sun and blue sky down to the ridge and between the trees. Dark reads as moonlight.
- Beach: couple with whole hands and no tan block, gulls, radio and notes when unmuted. Sun, Light and Dark checked on both. In Light the couple keep their own colours.
- Garage: default car, box truck, 18 wheeler (cab only), bus, motorcycle. The man is under each one with the wrench out of sight under the vehicle. Neat floor shadow. Height bar hangs above the roof and changed colour. Jacks lift the front by the angle picked and changed colour. Clock, steam, charging panel, window sky with one sun and passing clouds.
- Bedroom (Mac): nightstand, sleeper breathing, cat with a smooth tail, family photo, typing inside the screen, notes above the PC only when unmuted.

Known limits, for you to judge
- The pictures came 3 to 1, not 16 to 9, so tall screens show a band of stretched colour above or below.
- On an upright phone the beach has no room for the radio, the garage is small, and the bus is longer than the screen.
- On a phone on its side the garage is cut at the top, so the height bar is out of view for tall vehicles.
- On the Mac window the fuel can and the shelf end are off the right edge at times. The view moves slowly.
- Painted clouds and clothes cannot move. Hair, wheels, water, gulls and small parts do.
- Garage vehicles are drawn by code and look coarser than the paintings.
- In Light the sea keeps a gold streak and the wet sand keeps some orange from the painted sunset.
- The woman at the computer still has green light on her face and chest (it is in the painting).
- The banner picture and the reference sheet are not used.
- On an upright phone the bedroom shows the window, the end of the bed and the woman on her chair. The sleeper, nightstand, cat and PC fall off the sides.
- Not seen yet: iPad size, the height bar in red.

Added later on 2026-11-15
- Dark on the phone (beach, garage windows, bedroom window) is moonlit with no orange.
- Test launches start silent: `-flows.walkthrough.muted YES` (Debug copies only, owner 2026-11-15). The mute button still turns the radio on.
- The mutes I could not trace in the simulator log were the owner muting by hand. Eight Next taps in a row left the mute state alone.

## Phase H: tutorial, download and delete

- H1. Last question "Take a tutorial?". Yes starts a click-through of each main screen: a white box round the icon or area, a bold white arrow, the words at the arrow's other end, and what it looks like when pressed.
- H2. It also shows the pop-ups: crash, lost child alert, entering a red risk area and others.
- H3. It can be started again from Settings.
- H4. Intro and tutorial content is deleted after use and fetched again when started from Settings. See question 3.
- H5. Never delete on this Mac development copy. Only on device installs and GitHub installs.

### Phase H design (how the tutorial is put together)

- Each step is one row of `apple/FLOWS/Resources/TutorialArt/tutorial.tsv`: set (phone or wide), picture, the box as parts of the picture, a title and the words. 45 phone steps and 40 wide steps.
- The pictures are screenshots of the debug copy on the iPhone 17 and iPad simulators, saved as WebP beside the table. They show test recents (Milwaukee, Colorado Springs, Kansas City) and a Madison test route, never the owner's places.
- `rust/flows-core/src/tutorial.rs` reads the table (a bad row is left out, never guessed) and decides where the words and the arrow go: the side of the box with the most room.
- `TutorialView` draws the picture, dims all but the boxed part, draws the white box, the bold white arrow and the words. Back, "n of count", Close and Next sit in one bar below. The last step shows Done and hides Close.
- The planner is disabled and drops the keyboard while the tutorial shows.
- `FLOWS_DEMO=crash` (Debug only) shows the crash check so its picture could be taken.

### Phase H results (2026-11-15, checked by hand: iPhone 17 simulator, iPad (A16) simulator, Mac debug copy at 1456 x 834)

Seen working
- H1. The walkthrough's last page is "Take a tutorial?" with a No/Yes switch that starts on No. Yes and Finish opened the tutorial at "1 of 45" on the phone.
- H1. Phone: all 45 steps walked. Box, arrow and words sit right on each. Back, Next, Close and Done work. Step 10 (Risk colors) had its box cutting the "Risk %" title; the box was widened and checked again.
- H1. iPad and Mac: the wide set, 40 steps. Steps 1, 6, 17, 30, 39 and 40 checked on the Mac, all walked on the iPad.
- H2. Crash check (three steps), lost child alert (three steps) and red risk area (one step) are in both sets.
- H3. Settings has "Take the Tutorial" at its foot, under "Redo Walkthrough". Both work on the phone. "Take the Tutorial" works on the iPad and the Mac.
- Fixed on the way: the phone map key opened off screen; the alert banner had no height cap on small screens; a keyboard left up squeezed the tutorial.
- H1. No and Finish goes to the map with no tutorial (phone).
- The walkthrough opened from Settings stays silent with the test mute switch on.

Checks run on the final code (2026-11-15)
- Format check: clean.
- Typecheck, macOS and iOS: both pass (196 app files and the bridge).
- Rust tests (`cargo +1.93.0 test`): 602 passed, 0 failed, 4 ignored.
- Demo trip: first run 28 of 29, second run 29 of 29. The one miss was "the drive goes to the stop first": the road to the planned stop did not plan in that run, and it planned in the next. No code changed between the runs.
- Screen sweep, SEED0=457: 16 of 16 pass (planning, routes, Trip Options and driving, each at 1460x812, 402x874, 1024x768 and 874x402). Slowest window open while driving: 219 ms. The sweep turns the screen as one of its steps, so some runs end turned.
- Not run yet: the land gate. Nothing is committed.

Seen in that first demo run (not changed, not asked for)
- When the road to a planned stop cannot be found at GO, the trip starts without the stop and says nothing (`FLOWSApp.swift`, the GO path that calls `addStop`).

Open, for you to decide
- H4 is not built. The pictures ship inside the app, and an installed app cannot delete files from inside itself, so "delete after use" would free no space. Real deletion needs the content to arrive outside the app (a download, or a copy made at first start), and your answer 3 says no fetch from GitHub for now. I did not fake it. The code is partly ready for missing content: with no table or pictures the Settings row hides and the tutorial does not open. The walkthrough's last question would still show and its Yes would do nothing; that needs hiding when deletion is built.
- H5 holds because nothing is deleted anywhere.

Known limits
- The Mac shows the iPad pictures.
- On the phone the picture is shown smaller than the screen and carries its own status bar.
- The wide set has no "Overall risk" step and no closed-icons picture.
- The fifth travel button (pin icon) is boxed with the others but not named.
- The steps show a pressed look for buttons (fuel list on the phone, radio on the wide set), not for every icon.
- Testing note: a launch with `-flows.onboarding.seen NO` pins that value, so Finish cannot close the walkthrough. Test Finish through Settings, "Redo Walkthrough", with no `seen` argument.

Seen on the iPad while taking pictures (not changed, not asked for)
- The routes card has about 60 pt of empty room at its foot.
- The first route card has no overall chip.
- Some words say "on this iPhone" and "Stays on your phone".
- The Settings fuel wheel has a tall empty gap above "Not set". (Gone 2026-11-16: the wheel was replaced by the side-by-side choice; seen on the iPad.)
- Closing Settings by its X raises the keyboard. (Still so 2026-11-16: the planner's field takes the cursor whenever the planner shows. A question for the owner.)

---

## Owner's answers, 2026-11-14 (these govern)

1. Pictures: the owner has a separate service draw static pictures from my prompts (`docs/plans/2026-11-14-picture-prompts.md`) and sends them back. I animate them.
2. Keys: plug the demo keys in where the code needs them for now, so the demo runs as it would with an enterprise key and the walkthrough does not ask. They go in a file git ignores, read by the development copy into the Keychain. They are never committed and never shown in chat.
3. Download and delete: build the deletion as described. The repo is private, so getting the content back means connecting the device to this Mac again. No fetch from GitHub for now.
4. Crash: owner asked whether FLOWS can call and leave an automated voicemail. Answer given: not from the phone alone (see the chat). Decision still open.
5. Calls: a tappable number plus a small "calling" card is enough.
6. Saved places: offer Contacts addresses.
7. Checkpoint commit: done, f6c1c54.

## Answers I owe you (from reading the code, in phase order)

B7 closed-roads line. B8 Efficient against Cheapest. B12 ferry routing. D8 scanner buttons. F16 Apple affiliate programs. F18 crash auto-text.

## Questions for you

1. **Pictures.** The scenes are drawn by Rust code today. Your examples are painted art, and code-drawn scenes will not reach that level with small fixes. Choices: (a) I redraw each scene in code at much finer detail and save the frames as WebP and WebM, which gets closer but not equal to the examples; (b) you or an artist supply the painted scenes and I animate and wire them. Which?
2. **Keys.** I will not put the Google, Yelp, TomTom or Spotify keys into code or type them into the boxes. They stay out of the saved list too. I will fix the boxes so they take them, and you paste them. A key in the Keychain then hides its question in the walkthrough. Is that what you meant by "placeholder"?
3. **Download and delete.** Fetching the content again needs a public place to fetch from. A GitHub release file on the FLOWS repo is the simple choice, with a checksum. Is the repo public, and is that acceptable?
4. **Crash auto-text.** An iPhone app cannot send a text by itself; the person must press Send. A text without a tap needs a paid sending service and a server, which breaks "all local". Choices: keep the tap, or call the contact, or add a service. I will first report what FLOWS does today.
5. **Calls inside FLOWS.** An iPhone app can start a phone call, but cannot mute, end or switch it to FaceTime from its own window. Apple keeps that to its own call screen. I can make the number tappable and show a small "calling" card. Is that enough?
6. **Saved places.** Apple Maps and Google Maps do not let other apps read saved places. Contacts addresses (home, work, others) can be read with permission. Shall I offer that?
7. **Checkpoint commit.** May I commit the current work to the work branch (not main) before starting?

## Round 2026-11-15 (the owner's second post; it governs)

The owner's words are at the end of the saved feedback file. The items, numbered N1 to N18, and what was seen. "Seen" means I looked at it myself in the running copy.

| Item | What was asked | State |
|---|---|---|
| N1 | Risk legend bottom right; trip bar above it | Seen on the Mac |
| N2 | Does "No high winds" count gusts and steady wind for a loaded truck? | Rule in `rust/flows-core/src/wind_stability.rs`: a gust of 46 mph or a steady 28 mph fails it. Answer with sources goes to the owner. |
| N3 | Less space between a menu's border and its content | Done; seen on phone and iPad |
| N4 | Routes X the same size as the icons | Seen on the Mac |
| N5 | "Routes" and "Plan Trip" words the same size | Seen on the Mac |
| N6 | "Vehicle limits" title at least as big as its text | Seen on the Mac |
| N7 | All menu titles bold | Seen on the Mac (Vehicle limits, Trucker radio, Risk %) |
| N8 | Nearest first; load the next obvious thing early; learned confidence for mixed picks | Trip Options fills nearest first (seen). `preload.rs` and `ChoiceLog.likelyRank` pick what to load early. The drive-screen lists now paint the nearest finds first, then the rest, then hours and prices (`POIService.publish`). |
| N9 | "bp" reads "BP" | Seen |
| N10 | Row hover or click lights the map icon | Seen on the Mac |
| N11 | Map icon click lights the row and scrolls to it | Seen on the Mac |
| N12 | Add recolours and pins the icon; the button reads "Remove" | Seen on the Mac (Trip Options). The drive-screen list closes on "Add stop", as in the backup. |
| N13 | No pop-up above the directions window | Seen on the Mac |
| N14 | Directions window centred | Seen on the Mac |
| N15 | Rest pop-up as described | "Rest in 122 mi" seen; the X tucks it into the bed icon top right (seen). Miles rule: `rest_clock::miles_shown`. |
| N16 | Gauge X above the "F" | Seen on the Mac and the phone simulator; iPad walk owed |
| N17 | Degrees and cardinal letters by the compass | Seen on the Mac |
| N18 | Map icons clickable (delay, info box, "+Add stop", blue phone link) | Seen on the Mac and the phone simulator |

Also built this round:

- **D7, local NOAA dial number by GPS.** `scripts/fetch_nwr_transmitters.sh` builds `apple/FLOWS/Resources/nwr_transmitters.tsv` from NOAA's public list (1035 transmitters). The Radio window's emergency part shows "Weather band 162.400 MHz, Milwaukee, WI (KEC60), 24 mi away". Seen on the Mac.
- **H4 and H5, remove intro pictures after use.** Device builds do not carry the pictures. `scripts/install_intro_content.sh` puts them in the app's data folder; FLOWS removes them after the walkthrough and the tutorial. The Mac copy never removes anything. Code: `Core/IntroContent.swift`. Simulator test owed.
- **Vehicle limits, "Your routes".** A finished check with no grade answer now reads "no grade data" in place of "grade…".

Seen and fixed on the phone simulator (2026-11-15, later):

- **A2, trip framing.** The upright phone now frames the whole trip in the room between the island and the routes menu (`ContentView.frameTrip`). Seen, Sanford to Orlando airport.
- **B9, toll cost and toll marks.** "+$5 toll est." on the cards and a blue "$" at each toll stretch start. Seen. The toll data takes about 75 seconds to arrive after planning; until then the card says "Tolls".
- **B10, border marks.** Detroit to Windsor shows a red stop-hand at the tunnel. Seen. Where a toll mark and a border mark share a spot they now sit side by side (`ContentView.tollMarkers`).
- **"Toll-free" label.** A road asked to avoid tolls that still has tolls no longer says "Toll-free" (`RouteChoicesView`).
- **Drive list width.** With the gauge tucked, the list runs out to the icon strip. With the gauge open and the row too narrow, "Add stop" goes under the words, so a name or a phone number is not cut (`WindowLayout.layoutDriving`, `NavigationHUD.poiRow`). Seen.
- **Route list height.** The list of route cards is no taller than its cards, so one card leaves no empty room under it (`RouteChoicesView.routeListHeight`).

Seen and fixed on the iPad simulator (2026-11-15, later still):

- **A9, menus make room for the road.** Built: while a road is being chosen and the free map part is under 38.2% of the width or height, side windows not in use tuck after 2 seconds and the route menu after 10 seconds without a touch; they come back from their icons and when the route screen closes (`WindowRegistry.routeRoomIsTight`, `PlanningChrome.watchRoadRoom`, `AppModel.autoTuck`). On the upright iPad and phone the room is not tight, so nothing tucks. The tucking itself is not yet seen acting in a tight window.
- **A9, road hidden under the route menu.** Picking a recent place framed the road across the whole screen, so Chicago and Milwaukee lay under the menu. The road is now framed again whenever the windows move on the route screen (`ContentView.tripFrameKey`). Seen: the whole Detroit to Milwaukee road between the menu and the icons.
- **N15, two Rest marks.** The drive screen showed the old chip "Rest in 140 mi" (by the slider) beside the Rest window "Rest in 100 mi" (by the rest rules). The Rest window is now the one rest mark; the chip shows the next food or fuel stop (`AppModel.nextTripNeedForChip`). Seen.
- **Gauge icon with no vehicle.** With no vehicle on file the gauge icon vanished on a tap and nothing opened. The icon now shows only where the gauge can come back (`AppModel.drivingInstrumentsApply`). Seen.
- **Walkthrough tiles.** Titles wrap to two lines on every screen so none is cut short.

Seen and fixed on the Mac (2026-11-15, last walk, window 1456 x 834):

- **A9, seen acting.** On the Mac route screen the free map part is tight, so the map key, the trip line and the sliders tuck to their icons after 2 seconds and the road stays in view.
- **N1, trip line icon did nothing.** After a tuck the trip line kept a zero height, so its icon could not bring it back (the same trap as the Rest window). Fixed (`WindowRegistry.setContentHeight`). Seen: the trip line opens above the map key, bottom right.
- **A9, windows opened by hand stay.** A map key opened from its icon was tucked again by the room rule. A window the driver opens by hand now stays until the route screen closes (`AppModel.handOpenedPanels`). Seen: both windows still up after 14 seconds, and the map moved the road clear of them.
- **N10, N11, N12 seen.** A row click lights its map mark. A map mark click lights its row and scrolls to it. "Add" turns the mark purple, pins it, runs the road through the stop and reads "Remove".
- **Planned stop dropped without a word.** With very tight vehicle limits the road to the planned stop fit no filter. After GO the "Adding stop" chip showed for about a minute (the bridge and weight data load first, by design), then the stop was gone and the trip ran straight to the end. The drive screen now says "Kwik Trip was not added. No road to that stop fits your trip settings." for 12 seconds (a press closes it), and the pins of stops that are not driven are removed (`AppModel.stopFailNote`, `NavigationHUD`). The same note shows when "Add stop" on the drive lists fails. Built; the failing case not seen again yet.
- **H4 seen on the phone simulator (run as a device build, `-flows.intro.noBundle YES`).** The walkthrough drew every page from the delivered pictures. Four seconds after Finish the data folder went from 36 walkthrough files, 17 tutorial files and the table to the 17 tutorial files and the table. The tutorial then ran from its delivered pictures, all 45 steps. Close keeps its pictures. Done on step 45 removed them and the empty folder. `scripts/install_intro_content.sh sim <id>` put all 54 files back.
- **iPad with a test vehicle on file (2026-11-15, last look).** N3: the menus' inner margin is the tight one. N4 and N5: the Routes X is the size of the travel icons, and "Routes" and "Plan Trip" are the same size. N13 and N14: the share box opens under the directions window, which is centred. N16: the gauge's X is above the "F". N18: a tap on a town on the map opened its box with the blue phone number. B1: the planner X and the map key X are one size.
- **Low-fuel line stayed after End.** The yellow line and pump that show where the tank runs low stayed on the map after the trip ended. Ending a trip now clears them (`AppModel.endNavigation`).
- **N15, N16, N17 seen.** Rest window "Rest in 137 mi" at the left; its X tucks it to the bed icon; the icon brings it back. The gauge's X is at its top right by the "F". The compass shows a dash for the heading while standing still.
- **Radio tap showed only an icon on a sideways phone (found by the sweep, seed 1023).** With a pop-up up and the Rest window open, the room left above the drive bar was 114 points, under the menu window's floor of 120, so the Radio window waited as an icon until the pop-up left (2.5 s). Now the window opened last gets the room and the Rest window waits as its bed icon (`WindowLayout.layoutDriving`), the same rule the other cards follow. The same seed now opens in 168 ms. The sweep's slow-open line now also prints the longest main-thread stall and where the windows stood at the tap.

## Third post, 2026-11-15: one golden share for every size

The owner's rule: every window, icon, text size and gap is a golden-ratio share of the screen, set once, so no screen needs its own settings. Small screens drop icon labels and give a menu the whole screen under the directions. Wide screens lay options side by side; tall screens stack them.

What changed:

- **One unit.** Body text is the short side over φ⁸ (2.1 %). `GoldenScale.unit` is that share over the 17 points body text is written at, never under 1 (the reading floor of a small screen). Every size written in points is multiplied by it: text (`ScaledFont`, `goldenFont`), frames (`goldenFrame`), padding (`goldenPadding`), the close X, the gauge, the speed bar, the drive bar buttons, window floors and widths in `WindowLayout`.
- **No point caps.** Round buttons are the short side over φ⁶ (5.6 %) everywhere, card toggles the same, card margin φ⁹ (1.3 %), window gap φ⁸. The old clamps (36 to 56, 26 to 40, 10 to 16, 300 to 520) are gone; only the small-screen floors stay.
- **Small screen rule.** `GoldenScale.small` (short side under about 494 points) now decides the phone layout, and the drive bar's stop buttons go without labels there.
- **Wide or tall.** `GoldenScale.wide`; the Settings fuel type sits side by side on a wide window and stacks on a tall one.
- **Shares, not fractions.** Route list cap is height over φ; suggestion lists are height over φ².

Seen on the Mac (1456 x 834 and 1512 x 849): planner, route list, Settings, drive screen. Nothing clipped; the larger window draws the same picture, larger.

Added after the first pass:

- **One live unit.** `GoldenLive.shared.unit` is set by `ContentView` whenever the window size changes, and every `goldenFrame`, `goldenPadding`, `goldenFont` and `ScaledFont` reads it. All results are rounded to whole points, so edges stay sharp.
- **Row gaps on the unit.** `GoldenLive.gap(_:)`; 269 `spacing:` values (3 to 20 points) in 24 files now use it. The walkthrough and tutorial pages scale with the unit too.
- **Two faults the sweep found** in the first pass were fixed before the checks below.
- **Test target.** `Deadline.swift` is now listed for the tests; `SmartcarLink` tells the set-up screen through a `signedIn` hook set by `AppModel`, so the tests compile it without the app.
- **Two tests follow rules changed on purpose.** `LegGeometryTests` pins the off-road meters to the road itself (0 m on the road, 17 m beside it); the Spotify 401 line is the new sign-in wording.
- **Table stamp.** `nwr_transmitters.tsv` has its line in `scripts/tables/TABLES.tsv`.

Checks at this state (2026-11-16): macOS and iOS typecheck pass; swift-format clean; FLOWSTests 1013 run, 1 skipped, 0 failed; Rust tests pass; sweep 16 of 16 (seed 2100, four sizes); demo 29 of 29. The land gate has not been run and nothing is committed.

Seen with the final build: Mac (planner, route list, drive screen, Settings); iPhone 17 simulator (planner, route list, drive screen, Radio menu, Settings, two walkthrough pages); iPad simulator (planner, route list, drive screen).

Still not on the unit (said plainly): gaps of 0 to 2 points, a few offsets inside the gauge dial, the corner radius, the least tap size, the printed trip sheet. The text slider keeps Apple's text size steps; each step multiplies the share. (Changed 2026-11-16: the slider now stops at one step, xxxLarge, on every screen, and the two width limits are gone. See "Round 2026-11-16".)

Low-fuel line after End: the code clears it; no trip that draws the line was run, so this is not seen live.

Added in the second pass (2026-11-16):

- **Small screen, one menu at a time.** On the phone a drive-bar menu (Radio, Music, Stops) now takes the full width under the directions window. The Rest window, the gauge and the strip icons it would lie under wait and come back when it closes (`WindowLayout.layoutDriving`). Seen on the iPhone 17 simulator.
- **Settings never covers the directions on the phone.** While driving, the phone's Settings sheet stops under the directions window and has a solid background (`sheetUnderDirections` in `ContentView`). The backup covered the directions here; the third post forbids it. Seen: the turn stays in view above Settings.
- **Wide or tall choices.** One view, `WideOrTallChoice` in `Theme.swift`, draws a short list of choices side by side on a wide window and as stacked rows on a tall one. Used for the Settings fuel type, "Screen light", and the fuel choice in the vehicle pop-up. Seen stacked on the phone (fuel type, Screen light).
- **Corner radius on the unit.** Corner radii of 4 to 19 points in the UI files use `GoldenLive.gap`; the card radius does too. A drawn walkthrough scene keeps its own picture units.

Checks after the second pass (2026-11-16): macOS and iOS typecheck pass (198 files); swift-format clean; FLOWSTests 1013 run, 1 skipped, 0 failed; Rust tests pass; sweep 16 of 16 (seed 2300, four sizes); demo 29 of 29. Seen: phone simulator (drive screen, full-width Radio, Settings under the directions, stacked fuel type and Screen light); Mac at 1456 x 834 (Settings with fuel type and Screen light side by side). The vehicle pop-up fuel choice was seen stacked on the phone too. The land gate has not been run and nothing is committed.

## Round 2026-11-16 (the owner's fifth and sixth messages)

The owner's words: OpenStreetMap hours approved as a free source; voicemail, Apple affiliate token, Spotify Client ID and terms are set aside; every pop-up is centred at the top, under the live directions; check that no text is cut off or spills; do the non-layout items first and the layout items last.

Non-layout items, done first:

- **Opening hours from OpenStreetMap.** Free hours fill in where no paid source answers. They go through the mirror ladder (`LiveHazardFeedFetcher.overpassElements`), never the main host alone.
- **Three-second cap, late refresh.** A list never waits more than 3 seconds for hours; late answers fill the rows in when they arrive.
- **The place's own time zone.** "Open" and "Closed" use the clock at the place, also for a place tapped on the map.
- **Weather pill wording.** When the full line does not fit, the pill falls back to a shorter line instead of cutting a word.
- **"Stop was not added" line.** It wraps to a second line instead of being cut.

Layout items, done last:

- **Pop-up rule.** Every pop-up is centred at the top, under the directions window. The Rest strip is centred on every screen size. Nothing sits above the directions.
- **Sideways phone.** Fixes for the drive screen on a sideways phone, and a settle loop so windows stop moving after a size change.
- **Header row gap** in the route list and **the gauge waits** under Settings on the phone.
- **Settings wall.** On the phone while driving, Settings stops under the directions window; on iOS 26 the sheet is lifted 8 points so its top edge does not touch the window above.
- **Drive and Walk switch.** The switch had a fixed height and cut its words at large text. It now has a least height (`MiniSegmented` in `PlannerStage.swift`).
- **Slope note in Settings.** The button "Use my vehicle's number" sits under its note, as the fuel row's does. Side by side, large text left the note a column three words wide.

Text size: one cap for every screen

- What was seen on the Mac at 1200 x 800, by slider step: step 10 cut the planner's field and rows off; step 7 lost words; step 6 lost "100%" from the weather pill; step 5 (xxxLarge) was clean. On the 402 point phone the first accessibility step drew the planner wider than the screen.
- Decision: the slider stops at step 5 on every screen (`TextScale.maxStepIndex`). Text can be 0.88 to 1.35 times its ideal share. This follows the third post: the slider is "a small +/- increment" from the ideal share, and one rule holds for all screens.
- What this drops: the five accessibility text sizes on iPad and Mac, which the old rule allowed on wide screens. The owner can reverse this; the windows would then need to grow with the text.
- Test changed for this new rule: `testTextScaleCapsFollowTheScreenWidth` now expects xxxLarge at 650, 1200 and 2560 points. The phone-width lines stand.
- Not changed: the wide buttons "Plan route" and GO use `goldenFont` and do not follow the slider.
- Testing note: a number passed as a launch flag must be typed, `-flows.textSizeIndex '<integer>5</integer>'`, or it is ignored.

Seen with the final build (2026-11-16):

- Mac at 1200 x 800, asked for step 10, draws step 5: planner, route list, drive screen with pop-ups, all of Settings. Also the drive screen and Settings at 1100 x 700, where the stop buttons drop their labels.
- iPad simulator at step 5: planner with the map key, route list, drive screen with pop-ups, Settings (fuel choice side by side, slope note full width).
- Phone simulator at step 0, at the phone's own size and at step 5: planner, route list, drive screen.

Closed without change, and why:

- Half-clear Radio cards, the route list tucking itself after ten seconds, and the height share of the road in view on the phone are the owner's own rules.
- The radio "Add" chip is sized to its word like every chip. The "Truck parking" chip is 1 point off, inside the 0 to 2 point list above. A map mark click puts the picked row in view, as asked; the chips are one scroll up.
- On the iPad at step 5 "No weak bridges" fills its chip to the edge. The words are whole.

Open questions for the owner:

- F13, the radio speaker moving to the beat, needs an audio tap with unsafe C callbacks, and taps do not work on streamed radio. It needs an approved unsafe island or a different effect.
- iPad: the keyboard rises whenever the planner shows.
- The text cap above.
- Owed answers: N2 (wind rule: a gust of 46 mph or a steady 28 mph), D8, B12.
- Not seen live: D9 to D13, B15 print, the "stop was not added" case, the low-fuel line after End, the red height bar, E2 "Closed" with a reopening time.

Checks at this state (2026-11-16, after the last edit): swift-format clean; macOS and iOS typecheck pass (198 files); FLOWSTests 1014 run, 1 skipped, 0 failed; Rust tests 683 passed, 0 failed; sweep 16 of 16 (seed 2500, four sizes); demo 29 of 29. The land gate has not been run and nothing is committed.

## After "I never said to stop" (2026-11-16, seventh message)

Owed answers, from reading the code and checking outside sources:

- N2, "No high winds". Yes, it weighs both. A route fails when the steady wind anywhere along it reaches 28 mph, or when any forecast gust reaches 46 mph (`rust/flows-core/src/wind_stability.rs`, used by `RouteService.windIsHard`). The gust cut is where the Weather Service's Wind Advisory begins (gusts 46 to 57 mph, steady 31 to 39 mph), which it words as making driving difficult for high profile vehicles. The steady cut is 3 mph under the advisory. Wyoming DOT, the state with the most blow-overs, warns of blow-over risk at gusts over 50 mph and closes roads to light, high-profile vehicles at 60 mph, and says there is no weight at which a truck is safe. So the rule trips before the blow-over range. Limits, said plainly: (1) no public body publishes a wind speed for "the truck does not wiggle", so the cut is the advisory's, not a measured one; (2) the rule is the same for every vehicle and does not know the load, and Wyoming's blow-overs are mostly empty or light trailers, which feel the wind below 46 mph; (3) the wind's angle to the road is not used to pass a road, which errs on the safe side; (4) when no forecast gave any wind, the route is not refused. A lower gust cut for an empty or tall vehicle from the garage would be an owner decision, since no primary source gives the number.
- B12, ferries and ships. Timed ferry trips come from the operators' own timetables, about sixty operators. Past that, the federal ferry census (2024, public domain) is built in: 162 operators, 905 routes, 559 terminals, with who runs it, the terminals, the crossing time, the season and whether cars go aboard, but no times, so the card names the ferry and sends the rider to the operator. Outside the United States and its near neighbours a ferry shows only where a timetable feed covers it. Cruises: the nearest terminal plus a search link, no schedules. No fares anywhere.
- D8, scanner buttons. They worked on map marks and spoken calls before; now a press also narrows the city list (seen).
- iPad keyboard. Not a regression: the backup's planner also put the cursor in the destination field on show (`PlannerPanel.swift` `.onAppear`). It stays the owner's choice.

Two faults found while walking the phone, both fixed and seen (iPhone 17 simulator, Milwaukee trip):

- The food pick was lost when Trip Options went to its icon and came back. The search words now live in `PlannerStageModel.foodSearch` and `FoodSearchBlock` takes them back on show. Seen: "Chinese" with Meal timing on, card closed to its icon, opened again, the box still says Chinese and the Breakfast list and green stars return.
- The meal-timed food rows had no open or closed line and no phone. `MealListsView.row` now shows `PlaceFactsLookup` like every other list. Seen: red "Closed (opens 10:00)" and "Closed (opens Tue 10:00)" with blue phone numbers. This also closes E2 (a closed place with its reopening time).
- On the upright phone the road was not short of room in this state, so the ten-second tuck did not fire there; the return was tested through the X and the icon, which is the same path.

Land gate run (2026-11-16, uncommitted tree): Rust fmt clean, clippy clean, 58 test suites pass, release oracles pass, bindings settled; swift-format clean; typecheck OK; Swift memory safety clean on macOS and iOS; FLOWSTests 1014 run, 1 skipped, 0 failed; Release builds for iOS, Mac, Watch and device with 0 warnings. The gate stopped at "tree not clean, commit first", so nothing was pushed. The first run failed at Rust fmt: the Rust files of this round had never been formatted or put through clippy. Fixed: `cargo fmt` (only this round's files changed), three clippy fixes in the library (`box_cover.rs`, `pixel_art/cottage.rs`, `pixel_art/props.rs`) and style-only fixes in `tests/central.rs` and `tests/pixel_art.rs` (no check changed). Sweep 16 of 16 (seed 2600) and demo 29 of 29 ran before the Rust formatting; the Rust tests and oracles ran after it.

B15 seen on the phone simulator: the printer button in Trip Options opens Share link, Save PDF, Email plan and Print directions; Print directions opens the system print sheet with a one-page "FLOWS trip plan" (23 steps with miles). Still not seen live, because the state cannot be made on demand without false data: D9 (weather relay inside a red area), D10 to D13, the "stop was not added" note, the low-fuel line after End, the red height bar.

### Answers owed, written 2026-11-16

- B7 (closed-roads line on every route). It was a real fault and is fixed in this tree. The federal work-zone feed list changed its field shapes (state written out, true/false flags), so FLOWS kept no state feed and every route said "Couldn't check". `fetchWZDxRegistry` now reads both shapes, and the request limit per route went from 3 to 16. Seen live on the iPhone 17 simulator: Detroit to Milwaukee, Risk details open, the line is absent. The line still shows, rightly, when a state's feed does not answer.
- B8 (Efficient against Cheapest). Cheapest is the lowest fuel cost in dollars; a toll route gives the chip up to a toll-free route that costs no more than the toll allowance extra in fuel. Efficient is the least fuel burned, from the route's own estimate: speed, stops in traffic, hills and wind (`TripCosts.routeFuelUnits`); length stands in only when a drive has no estimate. Walks get neither chip.
- F16 (Apple affiliate programs). FLOWS uses none today: there is no affiliate or campaign token anywhere in the code. Apple's current program is the Performance Partners program (Apple Music, TV, Books and other services; links carry an affiliate token). The App Store part for apps ended in 2018. The token needs the owner's sign-in, which the owner said to ignore for now.
- F18 (crash auto-text). No. After a hit and a stop FLOWS asks out loud, again and again, until the driver answers or dismisses it. It never texts or calls by itself: iOS lets no app do that. "Yes" opens the card with Call 911, a text to the contact with the report filled in, and a call to the contact; each needs one tap. A text sent with no tap would need a paid sending service and a server (the same thing as the voicemail item, ignored for now).
- "Fastest" chip check: on Detroit to Milwaukee the first two cards read "+1 min" because a fourth card lower in the list holds "Fastest". Not a fault.

## Round 2026-11-16 (second pass): "still a lot of bugs, uneven window spacing, pop-ups with different font sizes"

Method: the debug demo trip now shows each driving pop-up in turn and saves a
picture of the window (`FLOWS_DEMO_HOLD=2`, `DemoTripDriver.gallery`). I looked
at every picture before and after.

Found in the pictures (Mac, driving):

1. Pop-up words came in six sizes (11, 12, 13, 14, 15, 16, 17 and footnote).
2. Gaps under the directions were uneven (27, 40, 15, 25, 28 px).
3. The call window stood on the left wall, not at the top centre.
4. Chips had three different paddings.

Fixed:

- Every banner, notice, chip, question, the rest strip, the call window and
  the crash check-in: words 15 (titles and buttons heavier, never bigger),
  icons 20, chip padding 12 by 8.
- One gap (`golden.pad`, the same `m.g` the layout uses) between the
  directions and each item below. The two inner stacks in `bannerContent`
  became groups, so an empty one no longer adds a gap.
- The call window is a strip in the top-centre stack, under the rest strip
  (`WindowLayout.layoutDriving`). This replaces the 2026-11-14 left-wall rule;
  the owner's 2026-11-16 rule ("all pop-ups centred at the top, below the
  directions") is newer. No test pinned the left wall.
- Left as the owner described: the small X on the gauge ("above the F, not
  raising the box").
- F13 and other island questions: the standard answers them (no unsafe island
  where a safe way exists). Not asked again.

Widths now: cards and questions use the band width; one-line strips (rest,
call) use 280 units; chips hug their words. All are centred.

Checked after the change: Mac Debug build, demo 29 of 29, swift-format clean,
FLOWSTests 1014 pass, sweep (seed 7716) result below when it ends.

Still to audit the same way: planning, Routes, Trip Options, Settings,
Vehicle limits, Risk legend at phone, iPad and Mac sizes.

### Second pass, continued (2026-11-16, walked on the real screen)

Found and fixed, each seen working in the Mac test copy:

- Phone: the call strip is centred like every pop-up; its default height is 64.
- After End, an empty band stayed above the route list (a probe height left by
  a window that had gone). Probe heights are now kept per owner and dropped
  when the owner leaves (`WindowRegistry.setProbeHeight(_:owner:_:)`).
- Lists under Trip Options: rows that read the same "N mi along" go nearest
  the road first (`PlacesAlongRoute.answer`).
- Phone numbers read one way, "(608) 274-9662" (`PhoneNumber.display`); the
  number dialled is unchanged.
- Pressing a list row whose mark is outside the map brings the mark into view
  with the road (`ContentView.showFocusedMark`, `framedBounds`).
- Food with Meal timing off drew no marks: the meal lists, on leaving, wiped
  the marks the plain list had just put up. Each list now tags its marks and
  clears only its own (`FoodSearchStars.show/clear(by:)`).
- Phone: under a tall red alert the weight chip was cut and the Rest strip
  sat on it. The banner band was capped at a third of the screen; the cap is
  now the golden share, 0.382 (`WindowRegistry.relayout`).

Seen working, no change needed: Add turns to a purple Remove, pins a purple
mark, adds the "Stop on the way" line and reroutes; Remove takes all of that
back; pressing a mark on the road lights its row and scrolls it into view
(83-mile trip, Food list); "BP" in capitals; Risk legend bottom right with the
trip bar above it; Vehicle limits title bold and larger than its rows; Routes
and Plan Trip words the same size; the Routes X as large as the icons; the
directions centred with the degrees under the compass; nothing above the
directions; pop-up words one size with even gaps at full and phone size.

Left as they are: both road cards can say "Shortest" on the 0.1-mile demo
trip (a tie); with Meal timing on, a trip that passes no meal time shows three
empty meal lists; several marks at one spot light the top one's row.

Not seen yet: presses on Apple's own map places (the screen tool cannot make
that press on the Mac; needs taps in the iPhone simulator), pointer hover.

### Third pass (2026-11-16, walked in the iPhone simulator)

Gate run before this pass (gate3): format, both typechecks, Rust tests,
FLOWSTests (1014 run, 1 skipped, 0 failed) and the size sweep were green; the
land gate stopped at "tree not clean, commit first", as it should with no
commit approved.

Faults found by looking, and fixed:

- Star row: "4.4" broke over two lines and the gold glint showed as a white
  box on a light card. The number stays on one line and the glint is masked
  to the stars (`StarsAndBucks`).
- Lists that scroll gave no hint. One shared foot fade (`footFade` in
  Theme.swift) now marks the drive stop list, the Trip Options list and the
  route list when more is below.
- The route chip said "+29 min" while the key point under it gave another
  figure. Both now come from `FastestRoute.chipMinutes`.
- A town's box on the map asked for opening hours and a phone number. Only
  places of business ask now (`placeCardWords`).
- Meal timing on a trip that passes no meal time showed three empty meals.
  The plain list shows instead, under one line that says why.
- A short trip with Meal timing on: the food asked for is kept when the card
  tucks away, so the list is there when the card comes back.
- Towing opened over the food picker left Food lit and Towing unlit, and the
  picker came back when Towing closed. One card at a time now: a picker that
  is still asking is dropped, an open list tucks into its lit button, and
  the Towing button is lit while its card is open (`setAsideStopCard`).

Seen working on the phone: Add in Trip Options shows the "Stop on the way"
row with Remove; GO drives with the stop; taps work as soon as the drive
starts; Gas, Hotels, the food picker and Towing open from the drive bar; the
Rest strip and the directions are centred; a press on a map place opens its
box.

Still open after this pass: no visible confirmation after "Add stop" in the
drive list; the gap above GO in Trip Options is wider than the chip gaps; the
Meal timing switch sits flush at the right edge; the map place box sits left
of centre to clear the icon column; pointer hover on the Mac; load order and
preloading; the safe effect for F13.

### Fourth pass (2026-11-16, iPhone simulator, after checkpoint 53c4e42)

Saved first, as the owner asked: local commit 53c4e42 on the work branch (not
pushed), a bundle of the work and the owner pictures in
`FLOWS_backups/checkpoint-2026-11-16`. The old main stays as the compressed
bundle in `FLOWS_backups/pre-waterfall-2026-11-12`; it is not to be deleted.

Fixed and seen on the phone:

- "Add stop" in a drive list now says "<name> added. The route now stops
  there first." under the directions (`addStop`).
- The gap above GO in Trip Options matched no other gap (an empty preload row
  added a second one). The preload hangs on the stack itself now.
- One menu at a time on a phone (third post): opening the map key or Vehicle
  limits by hand tucks Routes or the planner, and bringing those back tucks
  the side menu (`oneMenuAtATime`, `tuckToMakeWay`). The trip bar and the
  info card are left alone; the pure layout did not change.
- Drive bar, one card at a time: Food then Towing leaves Food dark and Towing
  lit; a stop list then Radio tucks the list and its lit button brings it back.

Fixed, to be seen after the next build:

- One station listed twice under two names with one phone number (BP and
  CITGO, Lake Mills Truck Stop and Mobil). Rows that share a full phone
  number within about 300 m are one row, in the Trip Options lists
  (`dropPhoneTwins`) and the drive lists (`dedupIndices`).
- A drive-list row for a place already on the trip said "Add stop". It reads
  "Added" in the added-stop colour and cannot be added twice (`isDriveStop`).
- On a phone the shower words sat beside the miles and squeezed them into a
  narrow stack. They take the next line there.
- "Add" in Trip Options and "Add stop" in the drive lists are one size.

Still open: the Meal timing switch at the right edge; the map place box left
of centre; pointer hover on the Mac; load order and preloading; the safe
effect for F13; taking an added stop off again while driving.

### Fifth pass (2026-11-16, iPhone simulator)

Seen on the phone:

- The four "to be seen" items of the fourth pass. One row per station, the
  "Added" state, the shower words on their own line, one Add size.
- Taking an added stop off while driving (second post: "Add" becomes
  "Remove"). The row of a place on the trip reads "Remove". Pressing it shows
  "BP removed. The route no longer stops there." under the directions, the
  bar goes back to "Total remaining to destination", and the row reads
  "Add stop" again (`removeDriveStop`). A stop that is only queued leaves the
  queue with no new route. If no other road is found the stop stays and the
  note says so.
- The stop-button row on the drive bar fades at its right edge when more
  buttons wait there (`sideFade`); the last button clears the fade.
- Rest stops listed a parking garage. Rule in Rust (`is_rest_noise`), with a
  seeded case in the central test: garages, ramps, stations and offices are
  not rest stops unless the name says rest, welcome, travel or plaza.

Fixed, to be seen after the next build:

- Rest stops still listed "Destination Madison" and "Wisconsin Department of
  Tourism". Office words joined the rule.
- Hotel rows on a phone put "Add stop" under all the words and cut the name.
  The button sits on the name's line and the name takes two lines.

Seen, left as is: the gas button's spinner turns until hours and prices land.

Still open: the Meal timing switch at the right edge; the map place box left
of centre; pointer hover on the Mac; load order and preloading; the safe
effect for F13; no fade at the left edge of the scrolled stop-button row;
Trip Options says "CITGO" where the drive list says "BP" for one station;
the map can sit under Routes after a tuck and restore; the legend is narrower
than Routes on a phone.

### Sixth pass (2026-11-16, iPhone simulator)

Seen on the phone:

- Rest stops. The word list kept letting junk through (tourism offices, a
  campus hall, a veterans post). The rule is now the other way round
  (`is_rest_stop`): a place stays when its name says rest stop or the map
  files it as a stopping place, and a garage or an office never stays. The
  list showed visitor centers, travel centers, a travel plaza and a State
  rest area. Seeded case in the central test.
- Hotel rows: "Add stop" on the name's line, the name on two lines, nothing
  cut.
- One station under two names keeps its place in the list under the name
  that sorts first (`twinNameWins`), so Trip Options and the drive list agree.
- A phone held upright shows one main menu at a time: Plan or Routes up
  sends the legend and the sliders to their icons (`mainMenuUpKey`).
- Parking, gyms and medical lists: rows even, nothing cut, phone numbers
  blue.
- Shelter list. A cafe and a market read "Emergency shelter". They come
  from the ordinary-building search, which is on purpose (`ShelterPolicy`),
  but the label was wrong. They now read "Indoors"; a pull-off found for
  weather that is a driving problem reads "Place to park"; "Emergency
  shelter" stays for the official search. Rule in Rust (`shelter_type`),
  seeded case in the central test.
- A one-line name in the narrow row left a blank band over the miles. The
  miles now sit beside the button with the name.
- The stop buttons shrank while the widest picture was swapped for the
  spinner, and the row slid. The spinner is drawn over the hidden picture.

Checks before the shelter work: format clean, Mac build, 1014 Swift tests
(1 skipped, 0 failed), both typechecks, all Rust tests.

Still open: the Meal timing switch at the right edge; the map place box left
of centre; pointer hover on the Mac; load order and preloading; the safe
effect for F13; no fade at the left edge of the scrolled stop-button row;
the legend is narrower than Routes on a phone; dashes in two titles
("Shortest — 80 mi", "Gas ahead — best price + detour first").

### Seventh pass (2026-11-16, iPhone simulator)

Fixed and seen on the screen:

- Shelter labels: a place found by an indoor search now says "Indoors", and
  one found by a parking search says "Place to park". Three records in the
  frozen Swift check changed on purpose; the check allows exactly those three.
- Settings while driving on a phone was a system sheet that slid up over the
  live directions. It is now a drive-screen window: under the directions,
  above the drive bar. The gear and the other right-side icons hide while it
  is open on a small screen, so nothing sits on its X.
- Typing in Settings: the drive bar steps aside and Settings runs down to the
  keys. The directions stay in view.
- After the keys went away the drive bar never came back. A hidden bar
  measured as no height, a window with no height was not drawn, so it could
  never be measured again. The directions and the bar now keep a place to
  draw in (WindowBox.drawRect). The older station-search case had the same
  trap and is covered by the same fix.
- The Voice name wrapped to two lines beside spare room. It has first call
  on the row now. The vehicle shape picker also stays on one line.
- The Music, Voice, shape and map zoom pickers stood 12 points right of
  their own titles (the system sets a menu label in). They start on the
  left text edge now (`menuPickerFlush`).
- Every switch in Settings reached about 2 points past the right text edge
  (the system draws its ring past its own frame). They end on the edge now
  (`EdgeSwitchStyle`, iPhone and iPad only).
- A phone on its side showed two lines of Settings between the directions
  and the drive bar. There Settings takes the whole room under the
  directions and the bar steps aside; closing Settings brings the bar back.

Checks: format clean, Mac build, iPhone build, 1014 Swift tests (1 skipped,
0 failed), both typechecks, all Rust tests.

Still open: the map place box left of centre; pointer hover on the Mac; load
order and preloading; the safe effect for F13; no fade at the left edge of
the scrolled stop-button row; the legend is narrower than Routes on a phone;
dashes in two titles and in some Settings help lines; Settings while driving
not yet looked at on an iPad.

### Eighth pass (2026-11-16, iPhone simulator)

- **Freeze when a phone is turned back upright while driving: fixed.** The
  app stayed drawn at the sideways size with the lower half black. It was
  not a sizing fault: the main thread never left the turn's layout pass.
  The debugger showed the instruments window storing its measured height
  as 225.50399999999996, then 225.50400000000002, over and over; each new
  number redrew the screen, which measured again. The height is now stored
  only when it moves by half a point (`NavigationHUD.instrumentColumn`).
  Seen in the simulator: drive, turn left, turn right, twice in a row, the
  drive screen comes back whole each time.
- The same half-point guard now sits on every other stored measurement
  (`WindowBox.natural`, the scroll card's content height, the alert card
  width, the stop list height, the route list heights, the walkthrough
  card, the tutorial words), so none of them can loop the same way.
- Settled, no change needed: sideways, the fuel gauge window sits at its
  own icon's height (closing it puts the icon where the X was).
- Checks: swift format CLEAN; iOS build and Mac build SUCCEEDED;
  FLOWSTests 1014 tests, 1 skipped, 0 failures.

### Ninth pass (2026-11-16, iPhone simulator and Mac sweep)

- **Music and radio menu slow to open: fixed.** It took 1.1 to 1.7 s; it
  now takes about 0.2 s (sweep: 200 ms on 402x874, 196 ms on 1460x812,
  175 ms on 1024x768, against the 500 ms budget). Three causes: the
  list had no height cap when the directions window had no size yet, so
  all four radio types were built at once (`cardRoom`); a "build the
  rest later" helper built it before the first frame anyway and laid the
  card out twice (removed); and the weather-radio rows sorted and copied
  the whole transmitter table on every draw (`WeatherTransmitters.near`).
- The radio list fades at its foot when more is below.
- Rows that roll sideways (stop buttons, radio and streaming chips, the
  favourite chips) fade at the right edge, and at the left edge once
  rolled (`SideFadeRow`), so a button cut at an edge reads as "more".
- **Two cards for the same road: fixed.** Madison to Milwaukee showed
  "88 min, 80 mi via I-94 E" twice, both marked Shortest. A detour whose
  point lay on a road already offered came back as that road. A detour
  as long (within a quarter mile) and as slow (within two minutes) as a
  road already listed is dropped (`RouteService.sameRoad`). Seen after:
  I-94, I-43 and US-18, three different roads.
- The tapped-place box is centred on a phone; the Rest strip stops
  breathing when the vehicle stands still.
- **Loading ahead on the drive bar (N8).** Stop-button presses are
  counted in the choice log (erased by the erase button). When one
  button passes the confidence rule (`preload.rs`), its nearest searches
  are asked when the drive starts, when a list closes, and every four
  minutes, and kept five minutes for the press (`POIService
  .loadLikelyAhead`). Not in Low Data; never more than three searches;
  a list the driver opens cancels it. Food, Stores and first-time Fuel
  ask first, so they load nothing ahead.
- **F13, safe effect.** The painted radio swells twice a second while the
  station is really playing (`WalkthroughRadio.isPlaying`), and stands
  still when muted, loading or with Reduce Motion. It is a steady thump,
  not the song beat: reading the beat of a streamed station needs an
  unsafe audio tap, which the standard rules out.

### Tenth pass (2026-11-16, iPhone simulator and Mac sweep)

- **Risk legend reaches the bottom right corner on a phone.** Upright, the
  open legend now spans the full width once it sits below the icon strip;
  on its side it reaches the right edge at the bottom (`layoutPhoneCards`).
  It stays left of the icons only when it would touch them. Seen both ways.
- **Road framing on a phone on its side.** The road was not fitted when the
  phone lay sideways. The free map area there is now the space between the
  left menu and the icon strip (`WindowRegistry.freeMapArea`), and
  `ContentView.frameTrip` no longer skips a sideways phone. Seen: the whole
  road shows between menu and icons, and in the band again after turning
  upright.
- **A third kind of twin card: fixed.** Madison to Milwaukee showed
  "Toll-free, 1 h 31 min, 80 mi via I-94 E" under "1 h 30 min, 79 mi via
  I-94 E". The toll-free and local-road answers were compared by buckets
  (400 m, 45 s), so a pair across a bucket edge slipped through. An answer
  with the same road name, within a mile and two minutes of one already
  kept, is now dropped (`RouteService.hasTwin`). A toll-free answer is only
  dropped against a road that has no tolls, so a short dodge around a toll
  booth keeps its card. Seen after: I-94 and I-43.
- Sweep note: the sweep has a rotate step, so its result line names the
  size it ended on. All four states passed at phone and iPad sizes before
  these edits (worst drive menu 230 ms); the rerun after them is recorded
  below when it ends.
- **Settings pickers, fields and the vehicle editor: one size.** The menu
  pickers (Shape, Music, Voice, Map zoom) and the vehicle editor pickers
  (Make, Model, and Year, Make, Model for the full list) are drawn by one
  label (`SettingsMenuPicker`) at the section title size, flush with the
  left text edge. The text fields in Settings and the editor use the same
  size. Cancel in the editor is no longer bigger than "Edit vehicle".
  Settings has the foot fade like the other long lists. Seen on the iPad:
  Shape, Voice and Make menus open and keep the pick, the full-list row
  shows Year, Make, Model in line; nothing was saved. Seen on the sideways
  phone: Settings fills the screen, Music picker at title size.
- **Rerun sweep after the tenth-pass edits: all pass.** Seed 4800, twelve
  runs: planning, routes, trip options and driving at 402x874, 874x402 and
  1024x768. Worst drive menu 290 ms (budget 500 ms). Format check clean,
  typecheck clean for macOS and iOS, FLOWSTests 1014 run, 0 failed, 1
  skipped.
- **The Music window is gone (owner, 2026-11-16: all music and radio go
  through Radio).** Removed: the drive-screen Music card, the "What do you
  play music with?" card, and the Music part of Settings. The drive bar
  keeps back, play and forward. Play with no service picked, or with Apple
  Music turned off for FLOWS, now opens Radio; the turned-off note and its
  Open Settings button sit in Radio under Streaming. Seen on the iPad
  drive screen: Radio holds AM/FM, Streaming, Scanner and Emergency radio;
  play on the bar starts and pauses with no other card coming up.
  Open for the owner: services that only open their own app (Pandora and
  the like) can no longer be picked on a screen, since Radio lists Apple
  Music and Spotify only (owner rule 2026-10-01); the first-run
  walkthrough still asks about music; the Spotify status line that sat in
  the Music card is not shown anywhere now.
- **Emergency radio picker at row size.** The station picker was drawn by
  the system menu style, far bigger than the rows and in blue. It now has
  the size, weight and colour of every row name, and the two notes under
  it are at the size of the card's other notes. Its menu still opens.
- **Second sweep (seed 4900, on 63f8539): all pass.** Driving 402x874
  181 ms, driving 1024x768 211 ms, planning 0 ms both sizes. After the
  Music removal: format clean, typecheck clean for macOS and iOS,
  FLOWSTests 1014 run, 0 failed, 1 skipped.

- **Radio rows at the stop-list sizes (2026-11-16).** The Radio window read a step smaller than the stop lists. Its part titles are now size 14 bold, row names size 14 semibold, details and notes caption size, chips size 12; the emergency station picker follows the row size (this replaces the earlier note that it follows the card notes). Seen on the iPad and on a sideways iPhone: no cut words.
- **Sideways phone: the bar window takes the room (2026-11-16).** Between the directions and the drive bar a sideways phone left one row of Radio and one stop. Now the drive bar steps aside while its window (Radio, Towing, a stop list, a picker) is open, as it already did for Settings, and comes back when the window closes (`WindowLayout.layoutDriving`, `NavigationHUD.cardInShortWindow`, `stopListMax`). A crash check-in keeps the bar. Seen on the iPhone 17 sideways: Radio shows stations, Rest shows two and a half stops, the directions, Rest strip and gear stay clear, the bar returns with the lit button.
- **Sweep list.** The sweep still timed a Music menu that no longer exists and failed on it (seed 5100, times 159 to 176 ms). The list now holds Radio and Shelter. Seed 5200 passed in driving and planning at all sizes.
- **Shower words at the row size.** On a stop row the shower label and its "no showers?" link were a step smaller than the miles beside them; both are caption size now. Not yet seen live (needs Trucker mode and a stop with showers).

- Sweep seed 5300 (driving, four sizes) failed at 874x402: the drive bar and its window overlapped. Cause: the view asked the size class whether the window is short (never true on the Mac) while the layout used the window shape. Fix: `cardInShortWindow` now reads the planned frames (the bar steps aside exactly when the layout puts its window into the bar row). Seed 5400 (driving, 402x874, 874x402, 1024x768) passes, worst open 306 ms; the one slow Radio open (590 ms) did not repeat. FLOWSTests 1014 run, 0 failed, 1 skipped; format clean. Seen again on the sideways iPhone 17: Radio and the Rest list.

- Showers list (found while checking the shower words live, Trucker mode on by launch flag for one run): "Showers ahead" listed travel agents (Ananya Holidays, Rothberger Travel) because the "travel center" search term matches them, and a U-Haul desk inside a truck stop as a second row. New Rust rule `shower_stop_admissible` (truck stop brand, or a name that says truck stop, truck plaza, travel center, travel plaza or travel stop; never a rental desk), bridged and used in `POIService` for the search hits and the remembered rows. Seen on the sideways iPhone 17: TA Travel Center with "Showers" and "no showers?" at row size, Truckers Inn, Lake Mills Truck Stop; no travel agents.
- Seen and left (data, not named by the owner): in Trucker mode the Rest list near downtown Madison shows visitor centers and a university building with "in 0 mi" and a 22 minute detour.

### 2026-11-16, later: truck parking and showers lists

- Showers: a rental desk inside a truck stop ("U-Haul Neighborhood Dealer @ Truckers Inn Travel Plaza") is left out; the stop has its own row. Rows remembered from an earlier search go through the same rule. Seen on the iPhone 17: TA Travel Center, Truckers Inn Travel Plaza, Lake Mills Truck Stop, Edgerton Travel Plaza; no rental desk.
- Truck parking: between Madison and Milwaukee the list said "No truck parking found ahead on this route." while two truck stops stood on the way. The search asked only for "truck parking". It now also asks for "truck stop" and "rest area", and the rule leaves out truck businesses that are not parking (rental, dealer, repair, sales). Seen on the iPhone 17: TA Travel Center, Truckers Inn Travel Plaza, Lake Mills Truck Stop.
- Weigh station list and Trucker radio seen upright: rows even, no cut words.
- Rust: full `cargo +1.93.0 test` had 0 failures before the truck parking change; the places tests (26) pass after it; `cargo fmt --check` clean.
- Swift: format clean; FLOWSTests 1014 run, 0 failed, 1 skipped; iOS build succeeded.

### 2026-11-16, later: iPad walk while driving

- Drive screen on the iPad (A16): directions centred at the top, Rest strip centred under them, gauge X above the "F" and clear of the arc (N16 seen), drive bar rows even.
- Settings while driving on the iPad: opens under the gear on the right, at the Rest strip height, in place of the gauge; the directions and drive bar stay clear; the foot fades.
- **Settings notes at one size.** Some grey notes in Settings (parking brake note, voice notes, text size note and 20 more) were a step smaller than the others. All notes and small buttons in Settings are caption size now, like the rows (`SettingsSheet`, `SettingsSwitchList`). Seen on the iPad from Fuel type to Connected vehicle: no cut words, even sizes.
- N3 (less space between border and content) seen on the iPad in Settings and the drive bar.
- After the change: Swift format clean; FLOWSTests 1014 run, 0 failed, 1 skipped; iOS and Mac builds succeeded.
- Rust: full `cargo +1.93.0 test` rerun on the code with the truck parking change: 0 failures.

### 2026-11-16, later: owner's fourteenth and fifteenth messages

- **Text glow on half-clear cards.** A small black glow behind white text in the dark theme and a small white glow behind black text in the light theme (`FloatingCard`, Theme.swift). Seen in dark. Not seen in the light theme: the simulator copy drew dark.
- **Upright phone bar.** All twelve buttons show in two even rows with no scrolling and no empty room (`NavigationHUD.buttonGrid`). Seen on the iPhone 17.
- **Pop-ups widest first.** The pop-ups under the directions are ordered by width, widest on top (`WidestFirstVStack`, `WindowLayout.boxEarly`). Seen on the iPhone 17 and the iPad: place box above the Rest strip.
- **Pop-ups hug their words.** New `GoldenHug` layout (Theme.swift): a pop-up takes the smallest golden cut of its place that still holds its content. Used by the Rest strip and the place box. Seen: the Rest strip went from 280 to about 214 points on the iPhone; the iPad place box lost about 200 points of blank width; a long place name still wraps on the iPhone.
- **Compass.** Degrees and letter sit under the rose as in the backup, and at a standstill the reading falls back to the road ahead (`roadAheadBearing`). Seen: "271° W" on both devices.
- **Map centring.** Default: centred on the vehicle. After planning: the whole route framed in the part of the screen no window covers. Seen on the iPhone 17 and the iPad.
- **Sideways phone picture** for the owner: drafts/pictures/sideways-phone-fuel-window.png.
- Checks after these edits: Swift format clean; typecheck OK for Mac and iOS; FLOWSTests 1014 run, 0 failed, 1 skipped; Mac and iOS builds succeeded. No Rust edits.
- Not seen: the Mac copy (window capture failed three times, screen likely locked).
- Showers: no code change. Options given to the owner (more truck-stop chains, gyms marked members only).
- Sweep seed 5500 (driving and planning, three sizes) passed, worst open 372 ms.

## Fifteenth pass, 2026-11-16 (sixteenth owner post and the vehicle icon note)

- **Vehicle icon (owner note, same day).** Only a live drive draws the vehicle alone and swaps flat pictures by angle (back, a lean into a turn, a side in the turn, the roof on a flat map). Every other screen keeps the round icon as before (`ContentView.travelerMarker`, `VehicleAspect.drawing`). Seen on the iPhone 17: round icon while planning, car back view with no circle while driving. Limit: Apple ships all four views only for the car and the SUV; pickup, van, box truck, 18 wheeler and motorcycle have a side picture only, so they need drawn art to turn.
- **Top three rows** on phones for Trip Options lists, meal lists, Radio types and Where to suggestions (`ScrollWhenTight(topRows:)`, `StopPicks.rowsInView`). Seen on the iPhone 17.
- **Ranking in Rust** (`flows_core::stop_picks`): fuel cut to the stretch up to the red line with green, yellow and red dots; other lists by special worth, past picks, stars, reviews, usual cost, miles off the road; a place known to be closed sinks below every open one. Central test `seeded_fuel_lists_stop_at_the_red_line`.
- **Food.** Cuisine button hides the search bar; meal windows are the middle 30 minutes; a picked meal drops out of the next lists.
- **Map place box** has no question line; **website row** above the phone number; **Radio** lists playable stations first.
- **PDF page** redrawn (blue name band, three fact boxes, every stop with its picture, banded steps, footer). Fault fixed: the old sheet listed only the first stop. Not yet seen rendered in the print preview.
- Checks: Swift format clean; typecheck OK for Mac and iOS; Rust 689 passed, 0 failed; FLOWSTests succeeded; iOS build succeeded. Mac build, sweep, iPad and Mac walks not run in this pass.

## Sixteenth pass, 2026-11-17 (sixteenth owner post, the unfinished items)

- **Showers.** The list now also asks the phone's map search for gyms and marks them "Members only" with a coloured gym icon; a shower anyone can use (truck stop, travel center) ranks above a gym (`PlacesAlongRoute.showerCandidates`, `StopRanking.worth`). Seen on the iPhone 17.
- **Timed-out map data reply.** An Overpass reply that carries a "remark" (it ran out of time) was read as "nothing found". It is now treated as a failed try, so the next mirror is asked (`LiveHazardFeeds.overpassElements`, both forms).
- **Stale pins cleared.** Opening one Trip Options list clears the map pins of the others (`FoodSearchStars.clearOthers(than:)`).
- **Early open and closed facts.** The top rows are asked about as soon as the list has places, so the order settles sooner (`PlaceList.earlyFacts`, `learnFacts`).
- **Closed place sinks.** Fault found: "Life Time, Closed" led the Showers list. The ranking read the hours on this device's clock and the row read them on the place's clock. The ranking now gets the place's own time zone, and a row tells its list when it learns open or closed (`StopRanking.facts`, `PlaceFactsLookup.learned`, `PlaceList.rowLearned`). Seen: three open rows on top.
- **Meal lists ignore "closed now".** A meal is hours ahead, so a breakfast place closed at midnight is not pushed down (`MealLists.ordered`). Seen: Fast food, Breakfast and Lunch lists with three rows each. Open note: a place that opens after the meal window still ranks; that needs hours at meal time.
- **Row cut measured by one row.** `TopRowMark` measures only the last wanted row, so Showers stops at three rows on the phone (Theme.swift).
- **Radio opens faster.** The AM/FM list draws its first rows at once and the rest lazily (`NavigationHUD`). Opening took 823 and 1159 ms before, 157 to 267 ms after.
- **PDF.** The "#" heading shows; the page was seen in the print preview.
- **A picked breakfast** folds to one line with Remove; later meals keep their lists. Seen on the iPhone 17 (test stop removed again; one habit count written in the simulator only).
- **Confirmed in code, no change:** blue toll mark on the map route and green "+$X toll est." on the route card (owner, 2026-11-14), toll counted in the trip cost when known; time-delayed auto-centre; lane highlighting; learned picks in the ranking; weather asked in parallel; the route panel tucking itself in after planning is intended.
- **Sweep seed 5900** (driving and planning; 402x874, 874x402, 1024x768): all pass. Driving worst open 181 to 267 ms.
- **Open notes.** A meal-window label on the map is cut at the left screen edge. On the phone the Radio window and the meal lists still cover much of the route. At a standstill the live-drive car showed its side view. Not seen in this pass: iPad row counts, the Mac walk, the light-theme glow.
- **Waiting on the owner.** Lane guidance distances (resend), drawn art for pickup, van, truck and motorcycle views, the campground account and key.
- Checks after all edits: Swift format clean; typecheck OK for Mac and iOS; FLOWSTests succeeded; Mac and iOS builds succeeded. No Rust edits since the fifteenth pass (689 passed there).

## Seventeenth pass, 2026-11-17 (seventeenth owner post: Rest buttons, shower campgrounds, food scroll)

- **Rest stops has two buttons.** Visitor Centers and Campgrounds sit under the Rest button, over the list (`RestButtons.swift`, `PlannerStage.restPick`). With neither pressed the rest stops show as before. Pressing one shows that kind and lights the button; pressing it again goes back. Both stay in view because there are only two (Food swaps its grid for a name and an X). Seen on the iPhone 17: each list, its title and its map marks.
- **What counts.** A plain highway rest area is not a visitor center. A welcome center or a place with "visitor center" in its name or tag is one, and also stays in the rest list (`rest_filter::is_visitor_center`, kinds 9 and 10).
- **Federal table.** `federal_recreation.tsv` (5,235 campgrounds, 153 with showers, 680 visitor centers) is built by `flows-train/src/bin/recreation-table.rs` from the Recreation.gov data and stamped in `TABLES.tsv`. No key in the app, no live calls. The Sources page names ridb.recreation.gov with the agreed wording.
- **Showers.** A federal campground with showers shows as "Campers only", ranked with gyms below truck stops (`StopRanking.worth`, note 4). On the Campgrounds list the same place says "Has showers". Cabins are left out. Not seen on the walk: no shower campground lies near the Madison to Colorado Springs road; the seeded test covers it.
- **Not a campground.** Fault found on the walk: a storage lot showed among the campgrounds. Names with storage, sales, dealer, repair, parts or rental are refused whatever the map files them under (`rest_filter::is_campground`); one more seeded case in `central.rs`.
- **Food list holds its place.** While a list is rolled off its top, the order shown at that moment stays, new places join at the end, and later facts do not reorder it (`HeldRows.apply`, `ScrollWhenTight.scrolled`, `MealLists.held`, `PlaceList.heldOrder`). A reload of the same search keeps its rows instead of clearing them. Seen: American with Meal timing on, breakfast rows scrolled three seconds after the pick, seven pictures over 13 seconds all the same. On one earlier cold load the scrolled list moved by one row once; not seen again, cause not proven.
- **Open notes.** A summer camp the map files as a campground (seen: "Camp Woodbrooke") passes; the name alone cannot tell. Row order can differ between a first load and a cached load, since stars and cost arrive for the top six only. The plain food list (Meal timing off) took about 20 seconds for Mexican and showed its rows in one go, so it could not be scrolled mid-load; it uses the same hold rule. The drive-bar Rest button was not split. Not seen: the Mac walk, iPad.
- **Two warnings of mine cleared.** A `@ViewBuilder` mark on a function that returns by hand (NavigationHUD) and a main-actor constant read in a geometry closure (`TopRowEdges.space`, now `nonisolated`).
- Checks after all edits: Swift format clean; typecheck OK for Mac and iOS with no warnings; Rust full run 0 failed; FLOWSTests succeeded; Mac and iOS builds succeeded. Land gate not run (nothing landed).

## Eighteenth pass, 2026-11-17 (owner asleep: open items)

The owner asked for the open items within my control to be finished overnight. No questions asked; owner-only choices are listed at the end.

- **Summer camps are not campgrounds.** A row the phone map alone files as a campground (`source=map`) needs a camping word in its name. "Camp Something" with none, or a name with scout, youth, church, bible, retreat or kids, is refused (`rest_filter::is_campground`); seeded cases in `central.rs`.
- **Plain food list shows its first rows early.** The road is asked a stop at a time and the rows found so far go up after each answer (`PlacesAlongRoute.search(early:)`, `PlaceList`). The list no longer waits for the far end of a long road.
- **A list opened again keeps its order.** What was learned about a place a short while ago (stars, cost, hours) goes back in before the rows show (`StopRanking.remember`, `remembered`, `PlaceList.recall`). Kept in memory only, so no new store.
- **Closed for the whole meal stretch sinks.** A place whose own hours say it is closed from the time the drive reaches the meal stretch to the time it leaves it sinks in that meal's list (`OpenHours.Weekly.closedThrough`, `MealOval.fromTime/toTime`, `MealLists`). Unit tests in `PoiAndCostTests`. Not seen live: no meal stretch fell on the test trips at the hours I walked.
- **Meal label side.** The meal name sits on the side the road runs toward the screen centre, by the road's own west to east share (`ContentView.ovalRoadWestEast`, `MealOvalsLayer`). Not seen live for the same reason.
- **Side view finishes its turn at a stop.** A marker that stops part way through a turn settles on the last course the camera took (`VehicleTrack.heading(heldCourse:)`). Unit tests in `VehicleTrackTests`. Not seen live: it needs a real drive.
- **Fault found on the Mac walk: Trip Options kept a hidden road.** With "No weak bridges" on, a road the driver had pressed GO on (Plan Trip Yes) was later hidden by the filter when the bridge data failed. The map moved its highlight to another road, but Trip Options stayed open on the hidden one and its bottom GO would have started it. Now Trip Options closes back to the roads when its road is no longer offered, and its GO does not show for such a road (`RouteFilter.stillOffered`, `AppModel.isOffered`, `ContentView`, `GoButton`). Unit test `testARoadAFilterHidIsNoLongerOffered`. Not seen live: the late failure could not be made to happen again on demand.
- **Walks.** iPad: Where to, roads, Plan Trip Yes, Trip Options, Showers ("Campers only", "Members only"), Food grid, Pizza list (four rows and a fifth peeking). Mac: Trip Options, Food grid, Pizza list, Showers. The Mac presses on Food, Pizza and Showers may have added to habit counts. Plan Trip is back at No on the Mac copy.
- **Seen, reported only.** "YMCA Child Care" shows as a shower row. The Where-to card sits bottom centre on the iPad with the keyboard down. Greek search shows Pizza Huts. Casey's leads Pizza. The Radio window and meal lists cover much of the road on the phone. The drive-bar Rest button is not split. The pale yellow favourites star is faint on white.
- **Waiting on the owner.** Lane guidance distances (to be sent again). Drawn art for pickup, van, truck and motorcycle. Approval to land.
- **Gate checks, no landing.** The land gate's own checks were run up to, but not including, its push step. First run: clippy refused a long type in `recreation-table.rs` (from the seventeenth pass); it now has a named type. Second run: Rust format and clippy clean, 59 Rust suites pass, release oracles pass, bindings settled, Swift format clean, typecheck OK, memory safety clean on Mac and iOS, 1019 Swift tests with 0 failures, and the four Release builds (iOS, Mac, Watch, device) with 0 warnings. Nothing pushed, nothing landed.

## Nineteenth pass, 2026-11-17 (eighteenth owner post: lane timing, weather card)

The owner sent the lane guidance distances and five notes on the weather risk card. No picture came through with the post; the card faults were found from the words.

- **Lane reminder for a highway exit.** Two miles out FLOWS says "Start moving to the right lane for your exit." One mile out it says "Be in the right lane for your exit." The line shows in green under the live directions and is spoken once per phase (`lane_timing.rs`, `LaneTiming.swift`, `LaneReminderTracker`, `AppModel.updateLaneReminder`, `NavigationHUD`).
- **City highways shrink both distances.** The exits of the driver's own road are counted from the car to the driver's exit, up to four miles ahead (`LiveHazardFeedFetcher.motorwayJunctions`, through the Overpass mirror ladder; `lane_timing::exits_ahead` keeps only junctions that sit on the route's own line, so the other carriageway does not count). Mean gap is that road length over the count. Start moving at one mean gap, be in the lane for the last half of it. With one exit each quarter mile that is the owner's example: move from 0.25 to 0.125 mile, in the lane from 0.125 mile.
- **How the math was improved.** Distance alone is too short at speed, so two time floors apply: at least 5 seconds in the exit lane, and 4 seconds for each lane to cross (lanes known from the road's tags, at most three; two when not known). At 65 mph the quarter-mile example starts at about 0.27 mile. Nothing ever starts earlier than two miles. The phase only moves forward, so a slow stretch cannot take "be in the lane" back to "start moving". An exit waits for its exit count before it speaks, so a city exit is not called two miles early; if the lookup fails, the plain two miles and one mile stand.
- **Turns off the highway.** A turn gets the same two lines, timed at 30 seconds out (200 to 800 m), and only where the road is tagged with two lanes or more. A one-lane road gets no lane line.
- **Never a fast lane.** FLOWS only names the side of the next exit or turn. It says nothing about moving left to go faster, and nothing at all when the side is not known. "Take exit 5" is taken as a right exit unless the road's lane tags light only left lanes (a left exit).
- **Risk card badge.** The badge shows the number in the band's colour, "47% | σ2%", in place of the colour's name. A screen reader says "Risk 47 percent, usually within 2 points of that" (`RiskSpread.badge`, `spoken`).
- **What σ is.** The default is the records: the standard deviation of the ZIP's twenty-year weekly scores over the six weeks each side of now (`risk_spread::seasonal_sigma`). Each reading the device takes of a place is then one more example, filed by ZIP, hazard, season and part of the day (sixteen buckets), one reading an hour at most. The two are blended with the records counting as twelve readings (`blended_sigma`). Rain, tornado and ice are not families in the records, so they borrow the nearest one (`stand_in_family`). A spread under one point shows as "σ<1%".
- **Limits of σ, said plainly.** The records hold a smooth season curve, not year-to-year scatter, so the default is small in most weeks (seen: "σ<1%"). It grows as the device takes readings. Readings come only from points the sweep finds elevated. A point with no ZIP (open water) shows the percent alone.
- **The records file is now in the app.** `history_harmonic.bin` (5.5 MB) was read from the repository folder, which the sandboxed Mac copy and every phone cannot reach, so the records default did not exist anywhere. It now ships in `FLOWS/Resources`. Side effect to know: the long-term ZIP scores on the map are again set for the current week at launch, as commit 11a5545 meant them to be. To undo, delete that one file.
- **Risk readings are a behaviour store.** `RiskSpreadMemory` is sealed by `SecureBehaviorStore`, is wiped by "Erase everything FLOWS has learned", and Settings lists it as "Risk readings kept".
- **Closing the card leaves nothing behind.** The X closes the card. It used to shrink it to a round icon at the top right of the screen.
- **X in the top right corner.** The card's row now lines up at the top, so the X sits in the corner at any text width.
- **Summary sentence.** A low-risk place reads "Risk here is low. Conditions *could* still make driving harder." A higher one reads "Conditions here *could* make driving harder. Drive with care." The words about watching for official warnings are gone. A ZIP with its own summary, or a warning in force, still shows that line.
- **From the old "seen, reported only" list: YMCA Child Care.** Child care, day care, preschool, early learning and after school names are refused as shower gyms (`rest_filter::is_shower_gym`); seeded cases in `central.rs`.
- **Tests.** `central.rs`: `seeded_lane_reminders_leave_time_to_move_over` and `seeded_risk_spread_from_the_records_and_the_readings`. Mutation run on `lane_timing.rs` and `risk_spread.rs`: 13 killed, 1 survivor (the junction match distance), killed after the test moved its off-road junction. Swift: `testLaneReminderWaitsForTheGapAndOnlyMovesForward`, `testRiskSpreadIsLearnedOneReadingAnHourAndErased`.
- **Walks.** Phone: tapped the green area near Beaver Dam. Card top centre, "Rain chance", green "47% | σ<1%", "Risk here is low. Conditions *could* still make driving harder." with could in italics, X in the corner. X pressed: card gone, no icon left. Settings, "What FLOWS has learned about you": "Risk readings kept 3". Mac: same area, "43% | σ<1%", X in the corner, X pressed, no icon left. No habit counts were touched on the Mac.
- **Not seen live.** The lane reminder on a real highway drive: the simulator cannot follow a road at speed. It rests on the seeded test and the tracker test.
- **Seen, reported only.** On the Mac the card opens above the planner, not top centre. A "Rain chance" card can carry the ZIP's own line "Storms are common here in some seasons." Still open from before: Where-to card bottom centre on the iPad, Greek search showing Pizza Huts, Casey's leading Pizza, Radio window and meal lists covering the road on the phone, drive-bar Rest not split.
- **Waiting on the owner.** A highway drive to hear the lane lines. Whether the records file should stay in the app (5.5 MB). Drawn art for pickup, van, truck and motorcycle. Approval to land.
- **Gate checks, no landing.** The land gate's own checks were run up to, but not including, its push step. First run: the data-table test refused the records file because it had no line in `scripts/tables/TABLES.tsv`; it is now listed and stamped with the day it was built (2026-07-11). Second run: Rust format and clippy clean, 59 Rust suites pass, release oracles pass, bindings settled, Swift format clean, typecheck OK, memory safety clean on Mac and iOS, 1021 Swift tests with 0 failures (one skipped as before: it needs a file only the pipeline machine has), and the four Release builds (iOS, Mac, Watch, device) with 0 warnings. Nothing pushed, nothing landed.

## Twentieth pass, 2026-11-18 (nineteenth owner post: bridges, wind, records tables, phone space)

The owner answered the nineteenth pass report with twenty notes, and on 2026-11-18 added: "Looking at the simulation it looks like you need to fill the huge bridge information gap."

- **Erase is for the person only.** "Erase everything FLOWS has learned" no longer touches the weather readings. They are numbers by ZIP, not habits (`AppModel.eraseEverythingLearned`).
- **Lane arrow wave.** While the driver should be moving over, the lit lane arrow's green rises and falls in a slow wave, 2.4 seconds a turn. When the phase ends, the wave runs on to the next moment it equals the solid green and holds there, so no jump is seen (`LanePulse`, `NavigationHUD`).
- **Risk card.** The hazard's colour runs down the card's left side as a banner with the icon centred in it. The title, the number and the X share the top line; the words under them use the card's whole width.
- **Why "no bridge data, no weight data".** FLOWS only had posted signs from the map, and most bridges carry none there. Now the federal National Bridge Inventory 2025 ships in the app (`bridges.fbr`, 3.5 MB, public domain, only the bridges that can limit a vehicle; packed by `bridge_pack`, read by `flows_core::bridges`). It answers first and needs no network; posted signs add to it.
- **Over or under.** The federal records give a point, not which road passes beneath. Where they do not say, the map's own shape of the bridge settles it (`BridgeTable.settled`, `flows_bridges_settle_roles`). A crossing at a slant settles as "under" (owner, 2026-11-18); the seeded test's assertions were changed for that, as a new requirement.
- **A road nothing could check never fits.** With No low bridges or No weak bridges on, a road passes only when every bridge on it was checked and fits. Each road row reads green (fits), red (fails) or yellow (not checked). A failing bridge says whether it is lower than the vehicle or only short of the two feet of room (`FilterLimits.heightRead`, `weightRead`, `tooLowWords`).
- **Yellow bridge marks.** While a bridge filter is on, a round yellow bridge mark stands exactly where a bridge is that the records cannot answer for (`BridgeGlyph`, `uncheckedBridges`).
- **Red lines on Vehicle limits.** The height slider carries a fixed red line at the vehicle's own height, the grade slider one at the maker's advised grade, and the weight scales the same moving red lines as the Towing card.
- **No high winds looks for a calm road.** When every road is windy, FLOWS first asks for roads around the windy stretch, then for one road that takes local roads only through the windy part and the fast road elsewhere (`RouteWind.windy`, `windDetours`, `localThroughWind`, `route_variety::wind_via`, `searchPastWind`). Each step runs once per plan. Only when both come back windy does the card say so.
- **"No route fits every filter".** The line is gone when a closest match is named under it; it said the same thing twice.
- **Five-year spread.** `history_spread.bin` (1.2 MB) holds, for each ZIP, season and record family, how much the score moved from year to year over 2020 to 2024 (NOAA Storm Events, public domain; built by `history-baseline spread`). Only the spread ships, not the years.
- **The records file: two tables.** `flows_records.bin` on the device is made once at its full size (about 25 MB on paper, far less on disk until written) and never grows. Table one: per ZIP, season and family a count, a mean and a scatter, started from the five years so one day cannot swing it. Table two: the last thirty days, a slot a day holding the day's highest reading; the day that turns thirty-one drops into table one. Each read or write touches a few bytes at an offset worked out from the ZIP's row; nothing walks the table (`flows_core::records`, `flows-bridge/src/records.rs`, `RiskRecords`).
- **What changed from the nineteenth pass.** The sealed hourly list (`RiskSpreadMemory`, sixteen season and time-of-day buckets, `learn`, `blended_sigma`) is removed; its file is shredded on first launch. Time-of-day buckets are gone. Settings no longer lists the readings under "What FLOWS has learned about you"; a line under the erase button says "Weather readings kept by ZIP" with the count, and that they are about the weather, not the person, so they stay.
- **Honest limits of the records file.** Seasons stand in for 365 daily rows (a daily table would be hundreds of megabytes). Writes are positioned writes, not a writable mmap: a writable map needs unsafe code, which the project forbids. A new ZIP list in an app update starts the file over. Hazards outside the eight record families borrow one or are not kept. The third, personal table already exists in function as the sealed stores the erase button wipes; joining them into one fixed file is not done.
- **Long-trip notice.** Shorter words, and the words and the buttons share one row.
- **Next-stop chip.** It says "Food", not a kind of food the driver never picked (`TripNeeds.Need.chipLabel`).
- **Small phone bar.** Three rows of buttons, no more: the time sits over the miles.
- **Round icons during a drive.** They stand right under the directions, beside the notices, not below them (`WindowLayout`).
- **Fuel types.** The "Not set" row is gone.
- **Fuel gauge.** The X is level with the top of the dial; the instruments start under the notices on a phone.
- **Live directions on a phone.** The compass and the exit sign ride the distance's line, so the words run to the edge and the window is a line shorter.
- **From the "seen" list.** The info card stands top centre on the Mac too. A "Rain chance" card no longer carries the ZIP's "Storms are common here" line (`risk_summary::family`, `summary(at:speaksOf:)`).
- **Credits.** Settings names the two new public sources: the National Bridge Inventory and NOAA's Storm Events Database.
- **A joined road is driven to its real end (found on the walk).** A road made of several requests (through planned stops, a via road, the new local-roads-through-wind road) was guided on its first part only: a 988 mile wind road read "375 mi" left and would have said "arrived" where the first part ends. The fault came in with the joined roads of the earlier waterfall commits, not this pass. Now the engine reads every part in order (`NavigationEngine.flatten(road:)`, `LegGeometry.joinedWords`); where two parts meet the words are "Continue" unless the joint is a stop the driver asked for (`PlannedRoute.stopsAtJoints`). The drive's traffic check, call corridor, offline save, trip learner and camera read the whole line. A faster road is not offered on a joined road, since it would drop the stop or the calm stretch.
- **Tests.** Central Rust test: 53 pass (records tables, bridge table and roles, wind via points, summary family). Swift: records file, lane wave, bridge reads, chip label, joined words; 1026 pass.
- **Walks (iPhone 17 simulator, builds ios31 and ios32).** Records file made at fixed size; plan to Colorado Springs with bridge counts in the log (584 bridges on the road, 10 still not known after the map's shapes); risk card banner; Fuel type without "Not set"; No high winds on: four detours tried, then the local-roads road named as closest match; drive screen: directions box, long-trip notice, icons beside the notice, "Food in 235 mi", gauge X, speed bar, three-row bar; 989 mi left on the joined road after the fix; Settings caption and credits.
- **Not seen live.** The lane arrow wave (needs a moving drive near an exit). A wind detour that passes as calm (every detour was windy that day). The risk card on the Mac (map clicks from the test tool did not open it; its place is covered by the layout rule and was seen on the phone). Seen on the Mac (Camp Randall, an existing recent): Vehicle limits with the four red lines, road rows in green, red and yellow ("13 ft 10 in" low bridge in red, "1 bridge not checked" in yellow), the yellow bridge mark on the map, and "Closest match" with No low bridges named.
- **Seen, reported only.** Layout log warnings: legend icon over routes icon, gear over the left menu, left menu over the risk card by 18 pt. Existing strings with long dashes. A reroute off a joined road plans one plain road to the end.
- **Waiting on the owner.** Whether the two feet of bridge room should stay. Whether a spread of "under 1%" from five quiet years reads right. Whether the unsealed weather readings (which follow where the map was swept) are fine to keep through an erase, as asked. Seasons instead of 365 daily rows.
- **Gate checks, no landing.** Rust fmt, clippy, 60 suites, release oracles; swift format; typecheck; memory safety; 1026 Swift tests; Release builds for iOS, Mac, Watch and device with 0 warnings.
