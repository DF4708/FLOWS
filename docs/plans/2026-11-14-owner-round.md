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

## Phase E: places, hours, parking, phone

- E1. Hours for every kind that lacks them (Fuel and others).
- E2. Red "Closed" with the reopening time in plain colour in brackets, or "(Permanently)". Green "Open" with the closing time, or "(Always open)".
- E3. Paid parking: a link to the provider for national brands in the USA, Canada, Mexico; a price where one can be had; the mark in the brand's letters and colours; open hours where they apply (for example park lots).
- E4. Blue phone number on place boxes and Add stop rows. Tapping it calls.
- E5. Call window on the left, level with and about the size of the fuel and speed window: answer, mute, FaceTime, end. See question 5.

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

## Phase H: tutorial, download and delete

- H1. Last question "Take a tutorial?". Yes starts a click-through of each main screen: a white box round the icon or area, a bold white arrow, the words at the arrow's other end, and what it looks like when pressed.
- H2. It also shows the pop-ups: crash, lost child alert, entering a red risk area and others.
- H3. It can be started again from Settings.
- H4. Intro and tutorial content is deleted after use and fetched again when started from Settings. See question 3.
- H5. Never delete on this Mac development copy. Only on device installs and GitHub installs.

---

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
