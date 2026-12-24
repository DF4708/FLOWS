# Research: Siri, "Hey Flows", voices, spoken text (2026-11-13)

Plan items: V3, V4, R1; owner answers 9 and 10. Read-only research.
Method: Apple pages fetched with curl (generic agent). Three Haiku helpers
did lookups; the claims marked CHECKED I re-read at the source myself, the
rest are the helpers' word and are marked as such.

Confidence words: HIGH = Apple page says it plainly and I read it. MEDIUM =
a helper read it, or Apple is silent and the code or a WWDC talk shows it.
LOW = inference; test on a device before building on it.

## 1. Siri: can "Hey Siri, play Taylor Swift in FLOWS" give FLOWS the free text?

### What exists in the repo today
- apple/FLOWS/Sources/FLOWSIntents.swift: `PlayMusicSearchIntent` has a plain
  `String` parameter `music` with `requestValueDialog: "What do you want to
  hear?"`. Its App Shortcut phrases are "Play something in FLOWS", "Play some
  music in FLOWS", "Put on music in FLOWS", "Put something on in FLOWS".
  So today the owner says "Hey Siri, play something in FLOWS", Siri asks
  "What do you want to hear?", the owner says "Taylor Swift", FLOWS gets the
  string "Taylor Swift". This already works as a two-step ask.
- `FLOWSShortcuts` already uses 10 App Shortcuts (Apple's cap is 10; the file
  comment says so). A new phrase must reuse a slot, not add one.
- apple/FLOWS/Sources/FLOWSSchemaIntents.swift (iOS 27 / macOS 27) already has
  `@AppIntent(schema: .audio.playAudio)` with a `LiveRadioStationEntity`
  (`.audio.liveRadioStation`). Its header says music entities were "not
  adopted" because FLOWS has no song or artist results to give.

### App Shortcuts phrases (AppShortcutsProvider)
- Every phrase must contain the app name (`\(.applicationName)`), and a phrase
  may hold a parameter only if its type is an `AppEntity` or `AppEnum`.
  Open-ended types (String, Int, Date) are rejected by Xcode ("Invalid
  parameter type. AppEntity and AppEnum are the only allowed types").
  Source: WWDC22 "Implement App Shortcuts with App Intents"
  https://developer.apple.com/videos/play/wwdc2022/10170/ and the forum thread
  https://developer.apple.com/forums/thread/772347 (a forum reply says an
  intent with an open-ended parameter "can't be a developer-defined App
  Shortcut phrase"). Confidence MEDIUM (Apple's API reference pages for
  AppShortcutPhrase are empty of this rule; it is in the WWDC talk and the
  compiler error).
- An `AppEntity` can be dynamic (WWDC23 https://developer.apple.com/videos/play/wwdc2023/10102/),
  but Siri matches the spoken words against the names the app has told the
  system about (`updateAppShortcutParameters()`), and parameterised phrases
  work only after the app has launched once and published its values. So an
  artist-name entity works only for names FLOWS lists ahead of time, never
  for any artist on earth. Confidence MEDIUM.
- Therefore "Hey Siri, play Taylor Swift in FLOWS" as one sentence with
  free-text Taylor Swift: NOT possible through an App Shortcut phrase.
  Confidence HIGH for the String rule, MEDIUM for the whole conclusion.
- Closest that works today: say "Hey Siri, play something in FLOWS", wait for
  "What do you want to hear?", then say the artist. (Already built.) Siri may
  also fill a String parameter when the user says the intent title with the
  value in one breath inside the Shortcuts app; do not count on it by voice.

### SiriKit media domain (INPlayMediaIntent)
- INPlayMediaIntent (Intents framework): iOS 12.0+, iPadOS, Mac Catalyst 13.1,
  tvOS 14.0, visionOS 1.0, watchOS 5.0. macOS (native) is NOT listed.
  CHECKED: https://developer.apple.com/documentation/intents/inplaymediaintent
  (JSON: .../tutorials/data/documentation/intents/inplaymediaintent.json).
- It is the intent behind "Hey Siri, play Taylor Swift on <app>". A third-party
  app handles it in an Intents app extension (WWDC19 session 207,
  https://developer.apple.com/videos/play/wwdc2019/207/, helper-read, MEDIUM).
  Siri resolves the media words (artist, album, song) and hands the app an
  `INMediaSearch` with the text. This DOES give free text.
- Catch: the app must be the one that plays the audio (or hand off with
  `.handleInApp`, which opens the app). Handing playback to Apple Music or
  Spotify from inside the handler is not something Apple documents as a
  supported path; the music apps themselves are what Siri talks to for
  "play X". Confidence LOW on any hand-off trick. Also it needs the SiriKit
  media entitlement/Info.plist declaration and a Siri capability on the
  target, and Apple has reviewed such apps as music/audio apps only
  (LOW; no Apple quote found).
- iOS-only in practice: not on native macOS (the FLOWS Mac app is native, not
  Catalyst per project.yml bundle id com.flows.app.mac; LOW on Catalyst).
- Dated by now: Apple's newer direction is App Intents with assistant schemas
  (below), but INPlayMediaIntent still works on current iOS.

### Apple Intelligence assistant schemas (iOS 27)
- The repo already adopts `.maps.*` and `.audio.*` schemas. The `.audio.playAudio`
  schema takes an `AudioItem` the app supplies as entities; Siri finds an
  entity by asking the app's entity query. With such a query FLOWS would
  receive the spoken words as the search string (`EntityStringQuery`), so a
  free-text "play Taylor Swift" could reach FLOWS in principle.
  Confidence LOW: I could not read the schema's case list in the SDK, and Apple
  gives no doc stating that Siri routes "play <anything>" to a non-default
  music app without the app name. The coordinator should have Coder B test on
  an iOS 27 device: say "Hey Siri, play Taylor Swift in FLOWS" with a string
  query on the radio entity and see what arrives.
- What FLOWS could honestly answer: the string becomes a radio genre or artist
  search (`playRadioMusicAsk`), the Apple Music search (`MusicKitCatalog.playSearch`)
  or the linked Spotify search. Those paths already exist in
  `PlayMusicSearchIntent.perform()`.

### What cannot work
- A custom wake word for Siri ("Hey Flows" to Siri). Siri's wake phrase is
  fixed by Apple; there is no API to add one. Confidence HIGH (no API exists
  in AppIntents, SiriKit, Speech docs; Siri settings only offer "Siri" /
  "Hey Siri" choices, https://support.apple.com/guide/iphone/change-siri-settings-iphc28624b81abc/ios).
- The phrase must contain the app name ("in FLOWS", or "on FLOWS" where the
  locale allows it) for an App Shortcut; schema intents may be found without it.

### Recommended approach (for the owner's answer 9)
1. Keep the working path: "Hey Siri, play something in FLOWS" then the free
   text. Make the first prompt shorter and add one more phrase to the same
   slot such as "Play music in FLOWS". No new slot.
2. Test the schema route (`.audio.playAudio` + a string entity query) on an
   iOS 27 device; ship only if the device proves it delivers the words.
3. Add INPlayMediaIntent only if step 2 fails and the owner accepts an
   Intents extension target (iOS only, new entitlement, App Review risk).
4. Say in Settings text: "Say 'Hey Siri, play something in FLOWS'".

## 2. In-app "Hey Flows" wake phrase

### What exists
- apple/FLOWS/Sources/Core/VoiceReply.swift: short listens (6 s yes/no,
  5 s dictation) with `SFSpeechAudioBufferRecognitionRequest`,
  `requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition`,
  `.playAndRecord` + `.voiceChat` session. Tap helper:
  apple/FLOWS/Sources/Core/Islands/SpeechAudioFeed.swift (`append` only).
- apple/FLOWS/Sources/Core/ScannerListener.swift: a longer on-device listener
  (dispatch feed) that restarts after an ended task (retry after 60 s) and
  checks text on a 60 s timer. This is the nearest thing to a continuous
  listener and is a separate feature with its own consent text.
- Crash check-in listens in CrashDetectionService.swift.
- No wake-phrase code exists. Search for "Hey Flows" or "VoiceCommands" finds
  nothing under apple/.
- project.yml: `UIBackgroundModes` = location, audio. Mic and Speech usage
  strings say FLOWS listens "never in the background" - a background wake
  word would require changing that promise.

### Apple facts
- SFSpeechRecognizer: "Plan for a one-minute limit on audio duration" and the
  framework "stops speech recognition tasks that last longer than one minute".
  CHECKED, https://developer.apple.com/documentation/speech/sfspeechrecognizer
  (iOS 10, macOS 10.15, no watchOS). Apple states it for the recognizer in
  general; on-device requests are widely reported to run longer, but I found no
  Apple sentence saying so. MEDIUM: design for restart every under 60 s.
- `supportsOnDeviceRecognition` / `requiresOnDeviceRecognition` keep audio on
  the device. Already used.
- SpeechAnalyzer / SpeechTranscriber (iOS 26, macOS 26, no watchOS): newer,
  on-device, built for long audio. https://developer.apple.com/documentation/speech/speechanalyzer
  (helper-read). No time limit or background rule found in the page. MEDIUM
  that it suits an always-on listener better than SFSpeechRecognizer; LOW on
  battery cost (no Apple figure).
- Microphone use is shown to the user by the system recording indicator (orange
  dot). I found no Apple doc page; it is system behaviour users will see.
  LOW as a citation, HIGH as behaviour.
- App Review 2.5.4: background services only for intended purposes (VoIP,
  audio playback, location...), and it names the microphone: "This includes
  any use of the device camera, microphone...". Helper-read, MEDIUM,
  https://developer.apple.com/app-store/review/guidelines/. A forum report
  (https://developer.apple.com/forums/thread/671366) says the audio mode was
  rejected without persistent audible playback (unofficial, LOW).
- 5.1.1 needs clear consent and clear purpose strings; the existing
  `NSMicrophoneUsageDescription` must be rewritten if FLOWS listens for a wake
  phrase.

### Answers
- While the app is open and in front (iOS, macOS): YES, on-device, using a
  loop of short recognitions or SpeechAnalyzer, matching the phrase "hey flows"
  in partial results. Needs a switch the user turns on, the mic/Speech
  permissions already requested, and a visible "Listening for Hey Flows"
  indicator. Expect battery cost and the orange dot. Confidence MEDIUM.
- Screen locked / app in background while driving: technically the `audio`
  background mode is already set (for radio) and keeps the app alive while
  audio plays, and a `.playAndRecord` session can keep a mic tap running;
  but Apple's guideline 2.5.4 names the microphone, the system shows the
  indicator, and nothing in Apple's docs promises recognition in the
  background. Treat it as RISKY for App Review and NOT safe to promise.
  Recommend: wake listener only while the app is in the foreground and a trip
  is running (screen kept awake in the drive view); in the background, rely on
  "Hey Siri ... in FLOWS". Confidence MEDIUM.
- CarPlay: CarPlay map apps use Siri and the car's own controls; an app's own
  continuous mic listener is not a documented CarPlay feature. LOW; the repo
  has apple/FLOWS/Sources/CarPlay. Do not plan on it.
- What would be added: a `WakePhraseListener` (new file under Core, with a
  tap feed like SpeechAudioFeed), phrase match rules in Rust or Core (accept
  "hey flows", "hey flow", "a flows"), a Settings switch, a restart loop under
  60 s, audio session coordination with VoiceAnnouncer (it already tracks
  `VoiceReply.isListening` / `checkInHoldsSession`), erase/consent wiring
  (the nine-store rule applies only if anything is stored; store nothing).
  After the phrase: call `VoiceReply.listenForDictation` and route the text to
  `playRadioMusicAsk` / existing music ask code.

## 3. Voices (Tessa, Daniel, Rishi, Moira, Karen, Samantha)

### Can the app bring them in?
- No documented API requests, triggers or bundles a system voice download.
  AVSpeechSynthesisVoice gives `speechVoices()`, `identifier`, `name`,
  `language`, `quality`, `voiceTraits`; `AVSpeechSynthesizer` gives
  `availableVoicesDidChangeNotification` (only a notice that the list
  changed; FLOWS already listens in VoiceAnnouncer.voicesChanged). Quality:
  default = "available on the device by default", enhanced and premium =
  "you must download to use". Helper-read from
  https://developer.apple.com/documentation/avfaudio/avspeechsynthesisvoicequality ;
  I confirmed the API list in avspeechsynthesisvoice.json. HIGH for "no
  request API found" within those pages (MEDIUM overall: an absence).
- `AVSpeechSynthesizer.requestPersonalVoiceAuthorization` is only for the
  user's own Personal Voice (already used in VoiceAnnouncer.swift).
- Licence: nothing found that lets an app redistribute Apple's voices. The
  iOS/iPadOS 27 licence says "You may not rent, lease, lend, sell,
  redistribute, or sublicense the Apple Software"
  (https://www.apple.com/legal/sla/docs/iOS27_iPadOS27.pdf, helper-read).
  Voices are Apple Software assets. Plan: do NOT bundle or copy any voice.
  The Developer Program licence page could not be read: UNKNOWN there.
  Answer to owner 10: the app cannot bring them in at install; show the
  voices present and tell the user how to get the others.

### Where the user downloads them
- iPhone / iPad: Settings > Accessibility > Spoken Content > Voices, pick the
  language, tap the voice, tap the download arrow ("Enhanced-quality voices can
  be 100 MB or larger"). https://support.apple.com/en-us/111798 (helper-read).
  Also reachable from Settings > Accessibility > VoiceOver > Speech > Voice.
  Premium voices appear in the same list where Apple ships them.
- Mac: System Settings > Accessibility > Spoken Content > System voice, click
  the control next to the pop-up to see more voices, click a voice with a
  download button. https://support.apple.com/guide/mac-help/change-the-voice-your-mac-uses-to-speak-text-mchlp2290/mac
  (helper-read; the label "Manage Voices" was not on the page, so the
  menu wording may differ by macOS version: MEDIUM).
  Mac wording "Read & Speak" appears in older macOS guides.
- Siri's own voice is a separate setting (Settings > Siri > Voice) and is not
  an AVSpeechSynthesisVoice.

### How to match the six
- No Apple table of identifiers was found. Do not hard-code identifiers as
  the only match. Unofficial forum posts (developer.apple.com/forums/thread/109572,
  /738048) show these shapes: `com.apple.voice.compact.en-US.Samantha` and the
  older `com.apple.ttsbundle.Tessa-compact`. By analogy the better tiers read
  `com.apple.voice.enhanced.<lang>.<Name>` and `com.apple.voice.premium...`.
  LOW: shapes are unverified for Rishi, Tessa enhanced/premium.
- Safe rule: enumerate `AVSpeechSynthesisVoice.speechVoices()` and match on
  `name` + `language`:

  | Voice | name | language |
  |---|---|---|
  | Tessa | Tessa | en-ZA |
  | Moira | Moira | en-IE |
  | Karen | Karen | en-AU |
  | Samantha | Samantha | en-US |
  | Daniel | Daniel | en-GB |
  | Rishi | Rishi | en-IN |

  Pick the highest `quality` present for each (premium over enhanced over
  default). Names and languages are the well-known ones (my knowledge, MEDIUM);
  a voice may exist only at compact quality, or be absent on a device.
- How FLOWS lists voices now: `VoiceAnnouncer.installedVoices()` in
  apple/FLOWS/Sources/Core/VoiceAnnouncer.swift:72-95 returns every voice
  except novelty and Personal Voice, with quality and gender; the language
  filter lives in `SpeechVoiceRules` (Core/SpeechVoiceRules.swift) and
  `VoiceAnnouncer.spokenLanguage`. V4 would change the filter to the six
  names, order them (Tessa, Moira, Karen, Samantha; Daniel, Rishi), pick the
  best quality per name, and add "Get more voices" text with the paths above.
  Missing voices: show them greyed with the path, because the app cannot
  download them.

## 4. Where spoken text is built (for V3: "mph" as "miles per hour")

Choke points (both take a plain `String`):
- `VoiceAnnouncer.start` at apple/FLOWS/Sources/Core/VoiceAnnouncer.swift:297-306
  makes `AVSpeechUtterance(string: entry.line)`. All `announce` calls end here.
- `CrashDetectionService.swift:385` makes its own `AVSpeechUtterance(string: text)`
  and speaks directly, bypassing VoiceAnnouncer (CHECKED). It must be moved to
  the same text clean-up, or the clean-up misses the crash prompt.
- `DriveVoice.speak` (Core/DriveVoice.swift:35-39) only forwards to
  `VoiceAnnouncer.announce`.

Text builders found (helper grep, spot-checked at the two choke points):
- Swift/FLOWSApp.swift: lines 725 (sample "In a quarter mile, turn right
  onto Main Street."), 770 and 778 (turn instruction from MapKit text and
  `spokenTurnDistance`), 1042-1186 (music and radio lines, no units),
  1476, 1538-1577, 2030 (alert warning), 3024 (dispatch call with place text),
  3932 (camera ahead), 4133 (fuel advice), 5770 (alert escalation), 6062-6117
  (reroute errors), 6807, 6840, 6874 (faster-route lines).
- apple/FLOWS/Sources/Core/SiriSummaries.swift: lines ~62-102 (minutes),
  81-88 (miles/feet), 107 (escalation), 192-219 (spoken warning, "N minutes").
- apple/FLOWS/Sources/Core/FuelWarning.swift:202-240 (`spokenAdvice`: "miles
  ahead", "N mi").
- Turn instructions come from MapKit (`NavigationEngine.swift:325`), so road
  names, "St", "Rd", "I-94" and abbreviations arrive as Apple's text and are
  not built by FLOWS.
- Rust builds no spoken sentence (flows-bridge/src/trip_readouts.rs returns
  numbers; Swift writes the words). Rust only strips "mph"/"ft" when parsing
  (places_text.rs:1275, tags_and_replies.rs:149).
- Not traced by the helper: SiriSummaries callers at lines 40, 114, 135, 236
  and the NWS event or headline text (national feeds): they can carry "mph"
  and "kt". Check them in the design phase.

Plan for V3: one pure function `SpokenText.expand(_:)` (testable, in Core)
called in `VoiceAnnouncer.start` and in the crash path. Rules (word-bounded,
after a digit or in known position): mph, mi, km, ft, min, hr, kt, "St",
"Rd", "Ave", "Blvd", "Hwy", "I-94" as "Interstate 94", "US-12" as "U S 12",
"SR-" as "State Route", degree sign. Keep it case-aware: "St" before a
number or after a name means "Street", but "St." before a name is "Saint".
Order matters: do the Saint check first.

Can AVSpeechUtterance help? Apple's API reference lists
`AVSpeechUtterance(attributedString:)` and the attribute
`AVSpeechSynthesisIPANotationAttribute` (CHECKED present in
avspeechutterance.json; iOS 10+). IPA works for fixing one name's
pronunciation, not for expanding units: it needs a phonetic spelling for
each word. Simple string replacement ("miles per hour") is cheaper and works
on every voice, so use it for V3. Use IPA only for a known mispronounced
place name if the owner reports one. Confidence HIGH for the plain replace,
MEDIUM that IPA is honoured equally by all six voices.

## Summary of risks to carry into design
- One-sentence free-text Siri phrase: not possible via App Shortcuts; the
  schema route is unproven (test on a device).
- Background "Hey Flows": App Review risk (2.5.4) and the privacy promise in
  the usage strings; foreground-only is the safe version.
- Voices: cannot be installed by the app; names and languages, not
  identifiers, are the match key.
