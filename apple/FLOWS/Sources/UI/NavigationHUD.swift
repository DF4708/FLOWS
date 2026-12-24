// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import Combine
import MapKit
import SwiftUI

/// Turn-by-turn chrome: instruction banner up top, trip stats + gas/food/
/// medical/shelter quick actions + end-navigation controls at the bottom;
/// flashing escalation prompts (driver-approved reroute) when corridor risk
/// rises mid-drive. Same floating-card language as the planning UI so the
/// mode flip still feels like one app.
struct NavigationHUD: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var registry: WindowRegistry
    /// Position, speed and the distance left move on every fix of a drive;
    /// this screen shows them, so it alone is redrawn for them.
    @ObservedObject private var tick = DriveTick.shared
    @Environment(\.golden) private var golden
    @Environment(\.mapKeyComesBack) private var mapKeyComesBack
    let isCompact: Bool
    /// The open detail cards from ContentView (a tapped hazard, a tourist
    /// stop, the towing limits, the crash check-in): they join this HUD's own
    /// card column above the drive bar.
    let detailCards: AnyView?
    /// Short window (phone held sideways): the floating cards get the room
    /// the inline fuel cluster would take.
    #if os(iOS)
        @Environment(\.verticalSizeClass) private var verticalSizeClass
        private var isShort: Bool { verticalSizeClass == .compact }
    #else
        private let isShort = false
    #endif
    @State private var escalationPulse = false
    /// The last-chance fuel banner's own pulse: sharing escalationPulse, which
    /// it set and never reset, it left the next reroute banner standing still
    /// (a pulse starts only when its value changes).
    @State private var fuelPulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Environment(\.openURL) private var openURL
    @StateObject private var music = MusicController.shared
    /// Spotify Web API remote (token-gated) — observed here for the plain-
    /// words status in the radio card.
    @StateObject private var spotify = SpotifyRemote.shared
    /// The one menu card open in the menu window (W14): opening another
    /// replaces it.
    /// There is no music card (owner, 2026-11-16): all music and radio go
    /// through Radio.
    enum DrivingMenu: Equatable { case shelter, radio }
    @State private var openMenu: DrivingMenu?
    /// The stop list's rows, measured: taller than its room, the foot fades.
    @State private var poiListHeight: CGFloat = 0
    private var showRadio: Bool {
        get { openMenu == .radio }
        nonmutating set { setMenu(.radio, newValue) }
    }
    private var showShelterSheet: Bool {
        get { openMenu == .shelter }
        nonmutating set { setMenu(.shelter, newValue) }
    }
    private func setMenu(_ menu: DrivingMenu, _ on: Bool) {
        if on {
            setAsideStopCard()
            openMenu = menu
            model.showTowingCard = false  // one card at a time
            registry.openWindow(.cards)
        } else if openMenu == menu {
            openMenu = nil
        }
    }
    /// One card at a time: a stop picker that is still asking is dropped,
    /// and an open stop list tucks into its own lit button. Without this
    /// the Food button stayed lit under the Towing card, and the picker
    /// came back by itself when that card closed.
    private func setAsideStopCard() {
        let poi = model.poi
        if poi.pendingFoodChoice || poi.pendingStoreChoice || poi.pendingFuelChoice {
            poi.clearResults()
        } else if !poi.results.isEmpty {
            model.collapsedPanels.insert("stops")
        }
    }
    /// Ticks once a second while sheltering so the countdown moves.
    @State private var shelterTick = Date()
    /// The shelter Find Shelter added to the trip, named in the shelter
    /// chip under the directions until the wait ends.
    @State private var shelterStopName: String?
    /// The banner compass's needle angle, unwrapped (turnCompass).
    @State private var compassTurn: Double = 0
    /// Whether a real course has arrived yet; until then the reading is a dash.
    @State private var compassKnown = false
    /// Held, not built in `body`: inline, a new timer was made on every
    /// redraw (about once a GPS fix), so the countdown skipped or froze —
    /// the failure ContentView's redAlertTimer records.
    @State private var shelterTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    /// AM/FM search field text (radio-browser.info directory).
    @State private var stationSearch = ""
    /// Streaming search field text (a song, an artist, an album).
    @State private var streamSearch = ""
    /// Scanner search field text (a city).
    @State private var scannerSearch = ""
    /// The radio card's search field holding the keyboard, if any (see
    /// searchingInShortWindow).
    enum RadioSearch: Hashable { case station, streaming, scanner }
    @FocusState private var radioSearchFocus: RadioSearch?
    /// The AM/FM kind currently on the dial, so its chip reads as chosen.
    @State private var radioGenre: BroadcastRadio.Kind?
    /// The genre last asked of the streaming service, so its chip reads as
    /// chosen.
    @State private var streamGenre: BroadcastRadio.Kind?
    /// The driver's own playlist last pressed, so its button reads as chosen.
    @State private var streamPlaylistID: String?
    /// What the radio card has learned from use (owner, 2026-11-14).
    @ObservedObject private var radioHabits = RadioHabits.shared
    /// The counts as they stood when the card opened. The card's order is
    /// worked from these, so nothing moves under a finger; the next opening
    /// shows the new order.
    @State private var radioHabitsAtOpen = RadioHabits.Stored()
    @Environment(\.colorScheme) private var colorScheme
    /// Long-trip share banner: recipient list expanded / contacts sheet up.
    @State private var showShareChooser = false
    @State private var showShareContactPicker = false
    /// Persisted station choice (67 bundled NOAA relays).
    @AppStorage("flows.radioChannel") private var radioChannelID = ""
    /// In-app mic states (music ask / radio ask) — "Listening…" feedback.
    @State private var musicMicListening = false
    @State private var radioMicListening = false
    @State private var scannerMicListening = false
    /// Live-economy inputs, fed by GPS fixes: current speed and a lightly
    /// smoothed acceleration (single-fix speed noise would flicker the bar).
    @State private var liveMph: Double = 0
    @State private var accelMphPerSec: Double = 0
    @State private var lastFixTime: Date?
    /// When the last fix with a real speed came: a gap in speed holds the
    /// reading only briefly.
    @State private var lastGoodSpeedAt: Date?
    @State private var lastFixMph: Double = 0
    /// Breathing phase for the over-the-red-line speed glow.
    @State private var overGlow = false
    /// Slow phase for the low-reachable-fuel tank.
    @State private var tankPulse = false
    /// The instruments window's height without its speed bar.
    @State private var instrumentRest: CGFloat = 0
    /// The instruments' height with the speed bar out and "Average" in.
    @State private var instrumentSlim: CGFloat = 0

    var body: some View {
        let icons = driveIcons + registry.collapsedSlots.map { StripIcon.noRoom($0) }
        return ZStack {
            Color.clear
            // The alerts, offers and chips share the banners band at the top;
            // a crash check-in takes the pop-up band under it (its buttons
            // never scroll away).
            WindowBox(slot: .banners, probe: true) { bannerContent }
                .onChange(of: bannersFlushLeft, initial: true) { _, flush in
                    registry.setBannersFlushLeft(flush)
                }
                .onDisappear { registry.setBannersFlushLeft(false) }
            PopupHost()
            // Typing a station search in a short window leaves only the
            // strip above the keyboard: the directions window and the drive
            // bar step aside for the card until the keyboard goes away.
            WindowBox(slot: .directions, measured: false) {
                if !searchingInShortWindow, !checkInInShortWindow {
                    Group {
                        if let arrived = model.arrivedAt {
                            arrivedBanner(arrived)
                        } else if let failure = model.continuationFailure {
                            continuationBanner(failure)
                        } else {
                            instructionBanner
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            WindowBox(slot: .bottomBar, measured: false, alignment: .bottom, tagsRegion: false) {
                if !searchingInShortWindow, !typingInSettings, !cardInShortWindow {
                    bottomBar
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            WindowBox(slot: .rest, alignment: .top) {
                if showsRestWindow { RestWindow() }
            }
            WindowBox(slot: .call, alignment: .top) {
                if let call = model.activeCall { CallCard(call: call) }
            }
            if instrumentsFit {
                WindowBox(slot: .instruments, measured: false, alignment: .top) {
                    instrumentColumn
                }
            }
            // The detail cards (hazard, tourist stop, towing) have their own
            // window; the radio, pickers and stop list share the one
            // menu window, the last one opened.
            WindowBox(slot: .infoCard) {
                if let detailCards {
                    detailCards
                }
            }
            WindowBox(slot: .cards) {
                cardsContent
                    // Half see-through background, words and buttons solid
                    // (owner, 2026-11-14). One card at a time, so none reads
                    // through another.
                    .environment(\.halfClearCards, true)
            }
            WindowBox(slot: .settings, measured: false) { SettingsWindowBody() }
            ForEach(Array(icons.enumerated()), id: \.element.id) { index, icon in
                if registry.iconFrames.indices.contains(index) {
                    let frame = registry.iconFrames[index]
                    StripIconView(icon: icon, makeRoom: makeRoom)
                        .chromeRegion("icon." + icon.id)
                        .position(x: frame.midX, y: frame.midY)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: syncValue, initial: true) { _, value in
            registry.sync(state: value.state, open: value.open, icons: value.icons)
        }
        // A new stop list or picker is the last thing opened: it replaces
        // the radio card instead of stacking under it.
        .onChange(of: modelCardOpen) { _, open in
            if open {
                openMenu = nil
                model.showTowingCard = false
            }
        }
        #if FLOWS_SWEEP
            .sweepActions([
                "menu.radio": { showRadio = true },
                "menu.shelter": { showShelterSheet = true },
                "menu.close": { openMenu = nil },
            ])
        #endif
        // A short window (a phone held sideways) cannot fit the directions
        // window, the instruments and the drive bar at the largest text
        // sizes, so the HUD's type stops growing a step earlier there.
        .dynamicTypeSize(
            isShort
                ? DynamicTypeSize.xSmall...DynamicTypeSize.accessibility1
                : DynamicTypeSize.xSmall...DynamicTypeSize.accessibility5
        )
        .onReceive(shelterTimer) { now in
            // Fixes that stop coming altogether (a long tunnel) left the
            // last speed on the bar for good: the check above only runs when
            // a fix arrives. Ten seconds with none is no reading. One write,
            // so the idle HUD still does not redraw each second.
            if liveMph != 0, let at = lastGoodSpeedAt, now.timeIntervalSince(at) > 10 {
                liveMph = 0
                accelMphPerSec = 0
                lastFixTime = nil
            }
            // Only while sheltering — a per-second tick on an idle HUD would
            // redraw the whole thing for nothing.
            guard model.shelterSession != nil else { return }
            shelterTick = now
            model.clearFinishedShelter()
            if model.shelterSession == nil { showShelterSheet = false }
        }
        .onChange(of: model.shelterSession == nil) { _, over in
            // A wait the app ended itself (Head back) left the card's flag
            // up, and the next wait opened "Stop timer and drive on" unasked.
            if over {
                showShelterSheet = false
                shelterStopName = nil
            }
            // The countdown reads from the last tick, which stood still
            // while not sheltering: two hours in, a 40-minute wait first
            // read "2 h 40 min".
            shelterTick = Date()
        }
        .onChange(of: model.showRadioCardRequested) { _, wants in
            guard wants else { return }
            showRadio = true
            model.showRadioCardRequested = false
        }
        .onReceive(model.location.$latest) { fix in
            guard let fix else { return }
            // A negative speed is "unknown" (a tunnel, a Wi-Fi fix), not a
            // stop: read as 0 mph, one bad fix made a hard stop and a hard
            // start and turned the economy icon red. The last reading stands
            // for a few seconds; longer, it is no reading at all (0, and no
            // rate) rather than an old 70 shown indefinitely. The next good
            // fix starts the rate afresh.
            guard fix.speed >= 0 else {
                lastFixTime = nil
                if lastGoodSpeedAt.map({ fix.timestamp.timeIntervalSince($0) > 5 }) ?? true {
                    liveMph = 0
                    accelMphPerSec = 0
                }
                return
            }
            lastGoodSpeedAt = fix.timestamp
            let mph = fix.speed * 2.236936
            if let last = lastFixTime {
                let dt = fix.timestamp.timeIntervalSince(last)
                if dt > 0.2 {
                    accelMphPerSec =
                        accelMphPerSec * 0.7
                        + ((mph - lastFixMph) / dt) * 0.3
                }
            }
            lastFixTime = fix.timestamp
            lastFixMph = mph
            liveMph = mph
        }
    }

    // MARK: fuel cluster — gauge + economy readouts while driving

    /// The cluster is a driving instrument: motor routes only (walking has
    /// no tank), and only once a vehicle profile exists to read from.
    /// The cluster is a CAR instrument. A walker has no tank and no
    /// speedometer, and neither does a passenger on a plane, bus or train —
    /// SpeedSign.shouldShow already draws that line for the speed bar, so
    /// the gauge and the economy readouts follow it rather than testing only
    /// for a walking route.
    private var showsFuelCluster: Bool {
        model.drivingInstrumentsApply && !model.collapsedPanels.contains("fuel")
    }

    /// On a phone or in a short window an emergency message (a red or yellow
    /// alert, the crash check-in) takes the instruments' place until it is
    /// answered. They come back afterwards unless the driver tucked them away.
    private var emergencyTakesInstrumentsPlace: Bool {
        // A warning the driver tucked away (its X) is not on screen, so it
        // takes nothing's place — it hid the instruments until it expired.
        (isCompact || isShort)
            && ((model.imminentWarning != nil && !model.imminentWarningTucked)
                || model.crash.state != .idle)
    }

    /// A Settings text field has the keyboard on a small screen, or the
    /// phone is on its side: the drive bar steps aside so Settings keeps the
    /// room under the directions.
    private var typingInSettings: Bool {
        model.showSettings && golden.small && (registry.screenShrunk || isShort)
    }

    /// A phone on its side with the drive bar's window open (radio, towing, a
    /// stop list): the bar steps aside so the window has the whole room
    /// under the directions, and comes back when the window closes
    /// (`WindowLayout.layoutDriving`).
    private var cardInShortWindow: Bool {
        // The layout decides: its window reaches into the bar's row only
        // when the bar steps aside. Asking the frames, not the size class,
        // keeps the view and the layout in step on every platform.
        guard cardsShown, model.crash.state == .idle,
            let card = registry.frame(for: .cards), let bar = registry.frame(for: .bottomBar)
        else { return false }
        return card.maxY > bar.minY + 0.5
    }

    /// The station search has the keyboard in a short window.
    private var searchingInShortWindow: Bool {
        isShort && radioSearchFocus != nil
    }

    /// A crash check-in is up in a short window (a phone on its side). The
    /// car has stopped: the directions window and the instrument row step
    /// aside so the check-in, the alerts and the drive bar all fit.
    private var checkInInShortWindow: Bool {
        isShort && model.crash.state != .idle
    }

    /// A red shelter alert on a phone with no call up and the gauge tucked
    /// away: the banner is wider and shorter, its left edge on the
    /// directions card's, so it never covers the vehicle icon.
    private var bannersFlushLeft: Bool {
        guard registry.windowClass == .phone, model.activeCall == nil, !instrumentsFit,
            let warning = model.imminentWarning, !model.imminentWarningTucked,
            warning.action == .shelter
        else { return false }
        return true
    }

    /// Everything that arrives at the top — the offline pill, alerts,
    /// offers, prompts and chips — the banners band above the directions
    /// window. The band scrolls past a third of the screen instead of
    /// pushing the drive bar off the bottom of it.
    @ViewBuilder
    private var bannerContent: some View {
        // Widest on top (owner, 2026-11-16).
        WidestFirstVStack(spacing: golden.pad) {
            if OfflinePill.shows(model.breadcrumbs) {
                OfflinePill()
            }
            do {
                Group {
                    if let warning = model.imminentWarning, !model.imminentWarningTucked {
                        imminentBanner(warning)
                    }
                    if let escalation = model.escalation {
                        escalationBanner(escalation)
                    }
                    if model.tripSharePrompt {
                        tripShareBanner
                    }
                    if let lastChance = model.fuelWarningText {
                        lastChanceFuelBanner(lastChance)
                    }
                }
            }
            do {
                // Every pop-up sits centred at the top, under the live
                // directions (owner, 2026-11-16); the chips used to hug the
                // leading edge.
                Group {
                    if let note = model.placeNote {
                        PlaceNoteChip(note: note)
                    }
                    // The one-line weather strip holds no state: it lies flat
                    // with the chips, so the map beside it still pans.
                    if model.escalation == nil, model.imminentWarning == nil,
                        !model.alerts.activeHeadlines.isEmpty
                    {
                        alertStrip
                    }
                    if model.shelterSession != nil {
                        shelterCountdown
                    }
                    if model.stopDelayAheadSeconds > 0 {
                        shelterDelayChip
                    }
                    if let need = model.nextTripNeedForChip {
                        tripNeedChip(need)
                    }
                    if let fuelNote = model.fuelRecommendation {
                        fuelRecommendationChip(fuelNote)
                    }
                    if let camera = model.cameraWarning {
                        cameraChip(camera)
                    }
                    if let steep = model.upcomingSteepGrade {
                        steepGradeChip(steep)
                    }
                    if model.notifyTraffic, model.workZonesAhead > 0 {
                        Label(
                            model.workZonesAhead == 1
                                ? "Work zone ahead"
                                    + (model.workZoneRoad.map { " · \($0)" } ?? "")
                                : "\(model.workZonesAhead) work zones ahead",
                            systemImage: "cone.fill"
                        )
                        .scaledFont(size: 15, weight: .bold)
                        .goldenPadding(.horizontal, 12)
                        .goldenPadding(.vertical, 8)
                        .background(Color.orange.opacity(0.92))
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                        .shadow(color: Theme.cardShadow, radius: 8, y: 3)
                    }
                    // While the one-shot warning below is up it carries the
                    // same words — one red chip, not two.
                    if model.towingActive, model.towingWarning == nil,
                        let worst = model.towingViolations.first
                    {
                        Button {
                            setAsideStopCard()
                            openMenu = nil
                            model.showTowingCard = true
                        } label: {
                            Label(worst.title, systemImage: "exclamationmark.octagon.fill")
                                .scaledFont(size: 15, weight: .heavy)
                                .goldenPadding(.horizontal, 12)
                                .goldenPadding(.vertical, 8)
                                .background(Theme.riskRed.opacity(0.95))
                                .foregroundStyle(.white)
                                .clipShape(Capsule())
                                .shadow(color: Theme.cardShadow, radius: 8, y: 3)
                        }
                        .buttonStyle(.plain)
                    }
                    if let lowTire = model.lowTireWarning {
                        Label(lowTire, systemImage: "exclamationmark.tirepressure")
                            .scaledFont(size: 15, weight: .bold)
                            .goldenPadding(.horizontal, 12)
                            .goldenPadding(.vertical, 8)
                            .background(Theme.riskYellow.opacity(0.92))
                            .foregroundStyle(.black)
                            .clipShape(Capsule())
                            .shadow(color: Theme.cardShadow, radius: 8, y: 3)
                    }
                    // Live towing-limit violation: red banner the moment active weights
                    // exceed a manufacturer rating; tap to dismiss (the TowingCard's
                    // sliders/badges stay live in the submenu).
                    if let towWarn = model.towingWarning {
                        Button {
                            model.towingWarning = nil
                        } label: {
                            Label(towWarn, systemImage: "exclamationmark.triangle.fill")
                                .scaledFont(size: 15, weight: .bold)
                                .goldenPadding(.horizontal, 12)
                                .goldenPadding(.vertical, 8)
                                .background(Theme.riskRed.opacity(0.94))
                                .foregroundStyle(.white)
                                .clipShape(Capsule())
                                .shadow(color: Theme.cardShadow, radius: 8, y: 3)
                        }
                        .buttonStyle(.plain)
                    }
                    if let message = model.poi.emptyResultMessage {
                        Text(message)
                            .scaledFont(size: 15, weight: .semibold)
                            .goldenPadding(.horizontal, 12)
                            .goldenPadding(.vertical, 8)
                            .background(Theme.cardBackground)
                            .clipShape(Capsule())
                            .shadow(color: Theme.cardShadow, radius: 8, y: 3)
                    }
                    if let saved = model.fasterRouteSavedMinutes {
                        // FLOWS took a faster road on its own (owner item 9):
                        // nothing to answer, gone in a few seconds.
                        HStack(spacing: GoldenLive.gap(8)) {
                            Image(systemName: "arrow.triangle.branch").scaledFont(size: 15, weight: .bold)
                            Text("Took a faster route — saves \(saved) min")
                                .scaledFont(size: 15, weight: .bold)
                        }
                        .goldenPadding(.horizontal, 12)
                        .goldenPadding(.vertical, 8)
                        .background(Theme.riskGreen.opacity(0.92))
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                        .shadow(color: Theme.cardShadow, radius: 8, y: 3)
                    }
                    // The traffic switch hides the chip at once; FLOWS still
                    // weighs the jam and takes a road that adds no risk.
                    if model.notifyTraffic, let delay = model.trafficDelayMinutes {
                        HStack(spacing: GoldenLive.gap(8)) {
                            Image(systemName: "car.rear.waves.up.fill").scaledFont(size: 15, weight: .bold)
                            Text("Traffic ahead — +\(delay) min")
                                .scaledFont(size: 15, weight: .bold)
                            // Nothing to take: red, no faster road, or past the turn.
                            if !model.trafficOfferBlocked {
                                Button(
                                    model.trafficOfferUnchecked
                                        ? "Not checked. Take it?"
                                        : model.trafficOfferRiskier ? "Faster, more risk" : "Faster route"
                                ) {
                                    Task { await model.rerouteForTraffic() }
                                }
                                .scaledFont(size: 15, weight: .heavy)
                                .buttonStyle(.plain)
                                .goldenPadding(.horizontal, 12)
                                .goldenFrame(minHeight: 32)
                                .background(Color.white)
                                .foregroundStyle(.orange)
                                .clipShape(Capsule())
                            }
                        }
                        .goldenPadding(.horizontal, 12)
                        .goldenPadding(.vertical, 8)
                        .background(Color.orange.opacity(0.92))
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                        .shadow(color: Theme.cardShadow, radius: 8, y: 3)
                    }
                    if let note = model.stopFailNote, !model.addingStop {
                        Button {
                            model.stopFailNote = nil
                        } label: {
                            HStack(spacing: GoldenLive.gap(6)) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                Text(note)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .scaledFont(size: 15, weight: .semibold)
                            .goldenPadding(.horizontal, 12)
                            .goldenPadding(.vertical, 8)
                            .background(Theme.cardBackground)
                            .clipShape(RoundedRectangle(cornerRadius: GoldenLive.gap(16), style: .continuous))
                            .shadow(color: Theme.cardShadow, radius: 8, y: 3)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Closes this note")
                    }
                    if model.addingStop {
                        HStack(spacing: GoldenLive.gap(6)) {
                            ProgressView().controlSize(.small)
                            Text("Adding stop — replanning route…")
                        }
                        .scaledFont(size: 15, weight: .semibold)
                        .goldenPadding(.horizontal, 12)
                        .goldenPadding(.vertical, 8)
                        .background(Theme.cardBackground)
                        .clipShape(Capsule())
                        .shadow(color: Theme.cardShadow, radius: 8, y: 3)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// A picker or list the app opened on its own (the stop list, a
    /// category choice).
    private var modelCardOpen: Bool {
        model.poi.pendingFoodChoice
            || model.poi.pendingStoreChoice || model.poi.pendingFuelChoice
            || (!model.poi.results.isEmpty && !model.collapsedPanels.contains("stops"))
    }

    private var cardsShown: Bool { openMenu != nil || modelCardOpen || model.showTowingCard }

    /// The one menu card in the menu window: the one the driver opened last.
    @ViewBuilder
    private var cardsContent: some View {
        // Towing opens from the drive bar, so it shows in the bar's window
        // like the radio (owner, 2026-11-14), not in the detail column.
        if model.showTowingCard {
            TowingCard()
        } else {
            menuCard
        }
    }

    @ViewBuilder
    private var menuCard: some View {
        switch openMenu {
        case .shelter:
            shelterSheet
        case .radio:
            radioCard
        case nil:
            if model.poi.pendingFoodChoice {
                foodCategoryCard
            } else if model.poi.pendingStoreChoice {
                storeCategoryCard
            } else if model.poi.pendingFuelChoice {
                fuelTypeCard
            } else if !model.poi.results.isEmpty, !model.collapsedPanels.contains("stops") {
                poiListCard
            }
        }
    }

    /// The round icons of the strip: the gear, then the tucked windows.
    private var driveIcons: [StripIcon] {
        guard showsCornerRow else { return [] }
        // A small screen gives Settings the whole room under the directions,
        // and its own close button stands where the gear was.
        if model.showSettings, golden.small { return [] }
        var icons: [StripIcon] = [.gear]
        for badge in CollapsedPanelTray.visible(model, mapKeyComesBack: mapKeyComesBack) {
            icons.append(.tucked(badge))
        }
        return icons
    }

    /// A rest is near or due and the window is not tucked into its icon.
    private var showsRestWindow: Bool {
        RestPresence.applies(model.restState) && !model.collapsedPanels.contains("rest")
    }

    private var syncValue: PlanningSync {
        var open: [WindowSlot] = []
        if showsRestWindow { open.append(.rest) }
        if model.activeCall != nil { open.append(.call) }
        if cardsShown { open.append(.cards) }
        if detailCards != nil { open.append(.infoCard) }
        if instrumentsFit { open.append(.instruments) }
        if model.showSettings { open.append(.settings) }
        return PlanningSync(state: .driving, open: open, icons: driveIcons.count)
    }

    /// The height between the directions window and the drive bar, which
    /// is the most a menu card can take.
    private var cardRoom: CGFloat? {
        // With the bar aside the room runs to the window's own foot.
        let foot =
            cardInShortWindow
            ? registry.frame(for: .cards).map { $0.maxY + golden.pad }
            : registry.frame(for: .bottomBar)?.minY
        guard let bottom = foot else { return nil }
        // With no directions up yet (the trip is still loading) the room
        // starts where they would stand. Without this the radio list had no
        // cap at all, and every row of every radio type was built at once.
        let top =
            registry.frame(for: .directions)?.maxY
            ?? registry.result.frames[.directions]?.minY ?? golden.pad
        return max(bottom - top - 2 * golden.pad, 0)
    }

    /// How tall the stop list may be: its golden share of the screen, or
    /// on a phone on its side (the drive bar aside) the room the window has,
    /// less the title, as the radio list does.
    private var stopListMax: CGFloat {
        guard cardInShortWindow, let room = cardRoom else { return golden.listMaxHeight }
        return max(golden.listMaxHeight, room - 96)
    }

    /// A window with no room asks for it.
    private func makeRoom(_ slot: WindowSlot) {
        withAnimation(.easeInOut(duration: 0.2)) { registry.openWindow(slot) }
    }

    /// The instruments show on the right wall: a car with a vehicle on file,
    /// not tucked away, and not giving their place to an emergency. An open
    /// card sits beside them, never over them.
    private var instrumentsFit: Bool {
        showsFuelCluster && !emergencyTakesInstrumentsPlace
    }

    /// The top-right corner: the settings gear and the tucked-menu icons
    /// (the instruments' own icon among them when they are tucked away).
    private var showsCornerRow: Bool {
        !searchingInShortWindow && !checkInInShortWindow
    }

    /// Average economy from the vehicle's habit-learned figures (rolling
    /// speed + idle history); the plain rated number before any history.
    private var averageEconomy: Double? {
        guard let profile = model.vehicle.profile else { return nil }
        guard profile.tankCapacityUnits > 0 else { return profile.ratedMilesPerUnit }
        return profile.effectiveRangeMiles(
            averageSpeedMph: model.vehicle.averageSpeedMph,
            idleFraction: model.vehicle.idleFraction) / profile.tankCapacityUnits
    }

    /// How wide the instrument column on the right wall is.
    private var instrumentWidth: CGFloat { WindowLayout.instrumentWidth(golden) }

    /// The driving instruments, stacked down the right wall of the map
    /// (owner, 2026-10-01: "vertical instead of horizontal so that they sit
    /// on the center-right wall"): the fuel gauge, average economy, the
    /// range left, how thriftily you are driving, and the live speed bar
    /// standing upright — 0 at the foot, the scale's top at the head.
    private var instrumentColumn: some View {
        let vehicle = model.vehicle
        // Real fuel data when current — the same source as "mi left" below it.
        let fraction = min(max(vehicle.displayedFuelFraction ?? 0.5, 0), 1)
        let electric = vehicle.profile?.fuelType == .electric
        return VStack(spacing: GoldenLive.gap(8)) {
            GaugeDial(
                fraction: .constant(fraction),
                alarming: model.fuelGaugeAlarming,
                showsQuartileLabels: false
            )
            .frame(width: instrumentWidth * 0.79, height: instrumentWidth * 0.79 * 0.6)
            .allowsHitTesting(false)
            if model.fuelReachabilityTight {
                Image(systemName: "fuelpump.fill")
                    .scaledFont(size: 16, weight: .bold)
                    .foregroundStyle(Theme.riskRed.opacity(tankPulse ? 1 : 0.15))
                    .help("Few fuel stops left within your range")
            }
            if let economy = averageEconomy, averageFits {
                readout("Average") {
                    Text(
                        electric
                            ? "\(economy.fixed(1)) mi/kWh"
                            : "\(economy.fixed(0)) MPG")
                }
            }
            if let range = vehicle.expectedRangeMiles {
                readout("Fuel Tank") {
                    Text(String("\(range.fixed(0)) mi left"))
                }
            }
            if showsSpeedSign, speedBarFits {
                readout("Efficiency") { efficiencyIcon }
                verticalSpeedBar
            }
        }
        // The X sits in the empty corner above the "F", level with the top
        // of the dial, so no row is spent on it (owner, 2026-11-14 and
        // 2026-11-17: the dial stood a row below the X).
        .goldenPadding(.horizontal, 8)
        .goldenPadding(.top, 1)
        .goldenPadding(.bottom, 10)
        .frame(width: instrumentWidth)
        .onGeometryChange(for: CGFloat.self) {
            $0.size.height
        } action: {
            // Measured only while the bar is up, so the answer to "does the
            // bar fit" does not change because the bar left.
            // Stored only when it moved by half a point: the height came back
            // a hair different each pass (225.50399999999996, then
            // 225.50400000000002), every new number redrew the screen, and a
            // phone turned back upright while driving never finished the
            // turn.
            if !showsSpeedSign || speedBarFits {
                let rest = max($0 - speedBarHeight, 0)
                if abs(rest - instrumentRest) > 0.5 { instrumentRest = rest }
            } else if averageFits, abs($0 - instrumentSlim) > 0.5 {
                instrumentSlim = $0
            }
        }
        .background(Theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: GoldenLive.gap(12), style: .continuous))
        .shadow(color: Theme.cardShadow, radius: 8, y: 3)
        .overlay(alignment: .topTrailing) {
            // A small X whose mark stays inside the corner, clear of the
            // green arc; its tap room reaches past the corner instead.
            minimizeButton("fuel", help: "Tuck the driving instruments away", lineSize: 10)
                .goldenFrame(width: 18, height: 18)
                .goldenPadding(13)
                .contentShape(Rectangle())
                .offset(x: 11, y: -11)
        }
        // Reduce Motion holds the tank at full strength instead.
        .animation(
            model.fuelReachabilityTight && !reduceMotion
                ? .easeInOut(duration: 1.1).repeatForever(autoreverses: true)
                : .default,
            value: tankPulse
        )
        .onChange(of: model.fuelReachabilityTight, initial: true) { _, tight in
            tankPulse = tight
        }
        // Reset when the instruments leave (tucked, or a card took their
        // place): the pulse starts only on a change, and coming back while
        // still tight set true over true — the pump icon stood still.
        .onDisappear { tankPulse = false }
    }

    /// The shared X that tucks a driving instrument into the top-right tray.
    private func minimizeButton(_ id: String, help: String, lineSize: CGFloat = 15) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                _ = model.collapsedPanels.insert(id)
            }
        } label: {
            CloseGlyph(lineSize: lineSize)
        }
        .buttonStyle(.plain)
        .help(help)
    }

    /// One instrument reading under its own underlined title, so each
    /// number says what it is without a driver having to infer it.
    private func readout<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .scaledFont(size: 9, weight: .bold)
                .foregroundStyle(.secondary)
                .fixedSize()
            Rectangle()
                .fill(Color.secondary.opacity(0.45))
                .goldenFrame(height: 1)
            content()
                .scaledFont(size: 12, weight: .semibold)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: live speed bar — how fast, how legal, how thriftily

    /// A driving instrument: hidden for a walker and for a passenger on a
    /// plane, bus, or train (SpeedSign.shouldShow).
    private var showsSpeedSign: Bool {
        SpeedSign.shouldShow(
            isNavigating: model.mode == .navigating,
            isWalking: model.walkingMode
                || model.navigation.route?.isWalkingEstimate == true,
            isPassengerTransit: model.isPassengerTransit)
    }

    /// The grade of the road underfoot, for the efficiency verdict — the
    /// route's own measured elevation profile at the current mile.
    private var currentGradePercent: Double {
        guard let route = model.navigation.route else { return 0 }
        let mile = (model.navigation.guidance?.alongMeters ?? 0) / 1609.344
        return TripReadouts.grade(atMile: mile, in: route.gradeProfile)
    }

    /// Green leaf / half-and-half / red pump, from throttle, drag and hill
    /// (DriveEfficiency).
    private var efficiencyVerdict: DriveEfficiency.Verdict {
        let profile = model.vehicle.profile
        let ratings = model.towingRatings
        return DriveEfficiency.verdict(
            DriveEfficiency.Inputs(
                speedMph: liveMph,
                accelMphPerSec: accelMphPerSec,
                gradePercent: currentGradePercent,
                // Wind along the direction of travel: a headwind is air the
                // vehicle has to push, a tailwind is help.
                windMph: model.corridorWindMph,
                windFromDegrees: model.corridorWindFromDegrees,
                headingDegrees: model.location.course >= 0 ? model.location.course : nil,
                efficientCruiseMph: DriveEfficiency.efficientCruiseMph(
                    city: profile?.cityMilesPerUnit, highway: profile?.highwayMilesPerUnit),
                cityMPU: profile?.cityMilesPerUnit,
                highwayMPU: profile?.highwayMilesPerUnit,
                loadedWeightLbs: model.towVehicleWeightLbs + model.towTrailerWeightLbs > 0
                    ? model.towVehicleWeightLbs + model.towTrailerWeightLbs : nil,
                vehicleWeightLbs: model.towVehicleWeightLbs > 0
                    ? model.towVehicleWeightLbs : ratings.gvwrLbs,
                towing: model.towingActive,
                fuelFraction: model.vehicle.displayedFuelFraction))
    }

    /// The limit the yellow and red lines are drawn from. The posted one
    /// wherever the road is tagged; otherwise the ordinary limit for the
    /// kind of road being driven, so BOTH LINES ARE ALWAYS ON THE BAR. A bar
    /// with no lines teaches a driver nothing, and unmapped stretches are
    /// common enough that the lines were blinking out mid-drive.
    private var lawLimitMph: Double {
        SpeedLaw.effectiveLimitMph(
            postedLimitMph: model.postedSpeedLimitMph,
            speedMph: liveMph)
    }

    /// The top of the bar, which FOLLOWS the driving: it grows to keep the
    /// current speed and both legal lines in view and shrinks back when they
    /// fall away, so a 30 mph street doesn't leave most of the bar empty.
    private var barTopMph: Double {
        SpeedLaw.dynamicTopMph(
            speedMph: liveMph,
            postedLimitMph: lawLimitMph,
            vehicleTopSpeedMph: model.vehicle.profile?.topSpeedMph)
    }

    private var speedStanding: SpeedLaw.Standing {
        SpeedLaw.standing(speedMph: liveMph, postedLimitMph: lawLimitMph)
    }

    /// The fill color follows the law: normal below the posted limit, yellow
    /// once past it (a state violation), red at gross excess.
    private var speedBarColor: Color {
        switch speedStanding {
        case .legal: return Theme.riskGreen
        case .stateViolation: return Theme.riskYellow
        case .federalViolation: return Theme.riskRed
        }
    }

    /// The shortest speed bar that still reads.
    private static let speedBarFloor: CGFloat = 30

    /// Whether the wall has room for the speed bar at its shortest. A phone
    /// held sideways does not: the window hung 17 points off the screen's
    /// foot (screen sweep, 874x402), so the bar and its efficiency mark step
    /// out and the fuel readings stay.
    private var speedBarFits: Bool {
        guard instrumentRest > 0, registry.instrumentRoom > 0 else { return true }
        return registry.instrumentRoom >= instrumentRest + Self.speedBarFloor * golden.unit - 0.5
    }

    /// Whether "Average" still fits once the speed bar has stepped out. On a
    /// phone held sideways it does not: the window ran about 20 points over
    /// the drive bar. The dial and the miles left stay.
    private var averageFits: Bool {
        if !showsSpeedSign || speedBarFits { return true }
        guard instrumentSlim > 0, registry.instrumentRoom > 0 else { return true }
        return registry.instrumentRoom >= instrumentSlim - 0.5
    }

    /// How tall the upright speed bar stands: the height over φ³ (23.6%), kept
    /// over a readable floor.
    private var speedBarHeight: CGFloat {
        let wanted = max(golden.size.height / pow(goldenRatio, 3), 110 * golden.unit)
        // Never taller than the wall has room for, so the window's top stays
        // at its icon's height and its foot stays on screen.
        guard instrumentRest > 0, registry.instrumentRoom > 0 else { return wanted }
        let wall = registry.instrumentRoom
        return min(wanted, max(wall - instrumentRest, Self.speedBarFloor * golden.unit))
    }

    /// The live speed bar, upright: 0 at the foot, the scale's top at the
    /// head, ticked like a real gauge — a mark every 10 mph and a shorter
    /// one every 5. A thick yellow line marks where state law is broken and a
    /// thick red one excessive speed, each with its number beside it; the
    /// fill takes the color of whichever has been passed, and passing red
    /// sets the bar breathing. The current speed reads under the bar.
    private var verticalSpeedBar: some View {
        let top = barTopMph
        let fill = min(max(liveMph / max(top, 1), 0), 1)
        let stateMph = SpeedLaw.stateThresholdMph(postedLimitMph: lawLimitMph)
        let fedMph = SpeedLaw.federalThresholdMph(postedLimitMph: lawLimitMph)
        let stateFrac = SpeedLaw.barFraction(stateMph, topMph: top)
        let fedFrac = SpeedLaw.barFraction(fedMph, topMph: top)
        let over = speedStanding == .federalViolation
        return VStack(spacing: GoldenLive.gap(4)) {
            HStack(alignment: .top, spacing: GoldenLive.gap(4)) {
                // The scale's numbers, each beside its own line.
                GeometryReader { geo in
                    let h = geo.size.height
                    let w = geo.size.width
                    ZStack(alignment: .topLeading) {
                        // The top, unless a legal number lands on it.
                        if !crowdsTheTop(fedFrac) {
                            Text("\(Int(top))")
                                .scaledFont(size: 10, weight: .bold)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .position(x: w / 2, y: 6)
                        }
                        if let stateMph, let stateFrac {
                            OutlinedText(
                                text: stateMph.fixed(0),
                                color: Theme.riskYellow,
                                font: .system(size: 10, weight: .bold)
                            )
                            .fixedSize()
                            .position(x: w / 2, y: clampY(h * (1 - stateFrac), h))
                        }
                        if let fedMph, let fedFrac {
                            Text(String(fedMph.fixed(0)))
                                .scaledFont(size: 10, weight: .bold)
                                .monospacedDigit()
                                .foregroundStyle(Theme.riskRed)
                                .position(x: w / 2, y: clampY(h * (1 - fedFrac), h))
                        }
                        Text("0")
                            .scaledFont(size: 10, weight: .bold)
                            .foregroundStyle(.secondary)
                            .position(x: w / 2, y: h - 6)
                    }
                }
                .goldenFrame(width: 26)
                GeometryReader { geo in
                    let h = geo.size.height
                    ZStack(alignment: .bottom) {
                        Capsule().fill(Theme.fill(0.07))
                        Capsule()
                            .fill(speedBarColor)
                            .frame(height: h * fill)
                        // Ticks ride OVER the fill — a scale you can still
                        // read once the bar has run past it.
                        verticalTicks(height: h, topMph: top)
                        if let stateFrac {
                            legalMarker(
                                at: h * stateFrac, color: Theme.riskYellow,
                                passed: liveMph >= (stateMph ?? .infinity))
                        }
                        if let fedFrac {
                            legalMarker(at: h * fedFrac, color: Theme.riskRed, passed: over)
                        }
                    }
                    .animation(.easeOut(duration: 0.35), value: fill)
                    .animation(.easeInOut(duration: 0.5), value: top)
                }
                .goldenFrame(width: 16)
            }
            .frame(height: speedBarHeight)
            // Outlined only while yellow — the other two read on their own.
            Group {
                if speedStanding == .stateViolation {
                    OutlinedText(
                        text: max(liveMph, 0).fixed(0),
                        color: Theme.riskYellow,
                        font: .system(size: 18, weight: .heavy, design: .rounded))
                } else {
                    Text(String(max(liveMph, 0).fixed(0)))
                        .goldenFont(size: 18, weight: .heavy, design: .rounded)
                        .monospacedDigit()
                        .foregroundStyle(speedBarColor)
                }
            }
            Text("mph")
                .scaledFont(size: 10, weight: .bold)
                .foregroundStyle(.secondary)
        }
        .shadow(
            color: over ? Theme.riskRed.opacity(overGlow ? 0.9 : 0.15) : .clear,
            radius: over ? (overGlow ? 12 : 3) : 0
        )
        // The pulse is animated ON THIS VIEW ONLY. Driving a repeatForever
        // through withAnimation put every view updated in that transaction
        // into the same repeating animation — which is why unrelated menus
        // (the music picker's green rows) were seen blinking. Reduce Motion
        // holds the glow at full strength instead.
        .animation(
            over && !reduceMotion
                ? .easeInOut(duration: 0.9).repeatForever(autoreverses: true)
                : .default,
            value: overGlow
        )
        .onChange(of: over, initial: true) { _, isOver in
            overGlow = isOver
        }
        .onDisappear { overGlow = false }  // as tankPulse: comes back pulsing
        .help(SpeedLaw.federalNote)
    }

    /// Would the red line's number sit on the scale's top number?
    private func crowdsTheTop(_ fraction: Double?) -> Bool {
        (fraction ?? 0) > 0.88
    }

    /// A label's centre kept inside the bar's own height.
    private func clampY(_ y: CGFloat, _ height: CGFloat) -> CGFloat {
        min(max(y, 6), height - 6)
    }

    /// Speedometer ticks across the upright bar: wider every 10 mph,
    /// narrower every 5.
    private func verticalTicks(height: CGFloat, topMph: Double) -> some View {
        let stops = Array(stride(from: 5.0, to: topMph, by: 5.0))
        return ZStack(alignment: .bottom) {
            ForEach(Array(stops.enumerated()), id: \.offset) { _, mph in
                let major = mph.truncatingRemainder(dividingBy: 10) == 0
                Rectangle()
                    .fill(Color.black.opacity(major ? 0.7 : 0.45))
                    .goldenFrame(width: major ? 8 : 5, height: major ? 1.5 : 1)
                    .offset(y: -height * (mph / topMph))
            }
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
    }

    /// A legal threshold across the upright bar: thick, so it reads over the
    /// fill. Once the fill runs PAST a line it takes that line's colour and
    /// the mark would disappear into it — red on red — so a crossed mark
    /// gets a solid white surround: the line just crossed is the one the
    /// driver most needs to see.
    private func legalMarker(at y: CGFloat, color: Color, passed: Bool = false) -> some View {
        let core: CGFloat = passed ? 6 : 3
        let outer: CGFloat = passed ? core + 4 : core
        return ZStack {
            if passed {
                Rectangle()
                    .fill(.white)
                    .goldenFrame(width: 22, height: outer)
            }
            Rectangle()
                .fill(color)
                .goldenFrame(width: 18, height: core)
                .overlay(
                    passed
                        ? nil
                        : Rectangle().stroke(Color.white.opacity(0.6), lineWidth: 0.5))
        }
        .frame(height: outer)
        .offset(y: -max(y - outer / 2, 0))
        .frame(maxHeight: .infinity, alignment: .bottom)
    }

    /// How thriftily the vehicle is being driven right now. Green leaf when
    /// it's efficient; an exhaust cloud in red when it isn't — the waste
    /// itself, rather than a fuel pump, which is where you FIX the problem
    /// rather than what the problem is. The middle is literally between the
    /// two: the leaf's top corner and the exhaust's bottom corner, split by
    /// a diagonal.
    @ViewBuilder
    private var efficiencyIcon: some View {
        switch efficiencyVerdict {
        case .efficient:
            Image(systemName: "leaf.fill")
                .scaledFont(size: 18, weight: .bold)
                .foregroundStyle(Theme.riskGreen)
                .goldenFrame(width: 24)
                .contentTransition(.symbolEffect(.replace))
                .help(efficiencyHelp)
        case .wasteful:
            // A bare cloud reads as weather; the CO2 glyph reads as exhaust.
            Image(systemName: "carbon.dioxide.cloud.fill")
                .scaledFont(size: 17, weight: .bold)
                .foregroundStyle(Theme.riskRed)
                .goldenFrame(width: 24)
                .contentTransition(.symbolEffect(.replace))
                .help(efficiencyHelp)
        case .fair:
            MixedEfficiencyIcon(size: 20)
                .goldenFrame(width: 24)
                .help(efficiencyHelp)
        }
    }

    private var efficiencyHelp: String {
        switch efficiencyVerdict {
        case .efficient: return "Driving efficiently for this vehicle"
        case .fair: return "Middling — some speed, throttle or hill cost"
        case .wasteful: return "Burning fuel hard right now (throttle, speed or grade)"
        }
    }

    // MARK: food category picker — shown when Food is tapped

    private var foodCategoryCard: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
            HStack {
                Text("What kind of food?")
                    .scaledFont(size: 15, weight: .bold)
                Spacer()
                Button {
                    model.poi.clearResults()
                } label: {
                    CloseGlyph().foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            // Even rows, never one button alone on the last (BalancedRows);
            // a cuisine with a country wears its flag, the others a small
            // drawn picture of the food. The word sits on a dark pill so it
            // reads over either.
            CuisineButtons { category in
                Task { await model.poi.chooseFood(category, aheadOf: model.effectivePosition) }
            }
        }
        .floatingCard()
        .frame(maxWidth: isCompact ? .infinity : golden.cardMax)
    }

    // MARK: store category picker — shown when Stores is tapped

    private var storeCategoryCard: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
            HStack {
                Text("What kind of store?")
                    .scaledFont(size: 15, weight: .bold)
                Spacer()
                Button {
                    model.poi.clearResults()
                } label: {
                    CloseGlyph().foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            BalancedRowsLayout(minItemWidth: 96, spacing: GoldenLive.gap(6)) {
                ForEach(StoreCategory.allCases) { category in
                    Button {
                        Task {
                            await model.poi.chooseStore(category, aheadOf: model.effectivePosition)
                        }
                    } label: {
                        Label(category.rawValue, systemImage: category.symbol)
                            .scaledFont(size: 13, weight: .bold)
                            .lineLimit(1)
                            .goldenFrame(maxWidth: .infinity, minHeight: 34)
                            .background(Theme.fill(0.05))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .floatingCard()
        .frame(maxWidth: isCompact ? .infinity : golden.cardMax)
    }

    // MARK: fuel type picker — first Gas press only; remembered afterwards

    private var fuelTypeCard: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
            HStack {
                Text("What does this vehicle take?")
                    .scaledFont(size: 15, weight: .bold)
                Spacer()
                Button {
                    model.poi.clearResults()
                } label: {
                    CloseGlyph().foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            // One row when the words fit whole; stacked when the card is
            // narrow (the instruments share the middle) — never a word
            // broken across two lines.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: GoldenLive.gap(8)) { fuelChoices }
                VStack(spacing: GoldenLive.gap(8)) { fuelChoices }
            }
            Text("Remembered for future Gas requests — change it anytime under ⚙ Settings.")
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
        }
        .floatingCard()
        .frame(maxWidth: isCompact ? .infinity : golden.cardMax)
    }

    private var fuelChoices: some View {
        ForEach(FuelType.allCases) { fuel in
            Button {
                Task {
                    await model.poi.chooseFuel(fuel, aheadOf: model.effectivePosition)
                }
            } label: {
                Label(fuel.rawValue, systemImage: fuel.symbol)
                    .scaledFont(size: 14, weight: .bold)
                    .lineLimit(1)
                    .fixedSize()
                    .goldenPadding(.horizontal, 12)
                    .goldenFrame(maxWidth: .infinity, minHeight: Theme.tapMinimum)
                    .background(Theme.fill(0.05))
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: ranked results list — ahead-only, ordered per kind

    private var poiListCard: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(6)) {
            HStack {
                Text(listTitle)
                    .scaledFont(size: 15, weight: .bold)
                Spacer()
                // X = tuck the list back into its own button on the drive
                // bar — no second icon up in the corner. The results (and
                // their map pins) stay: the lit button brings the list back,
                // and pressing it again clears the search for real.
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        _ = model.collapsedPanels.insert("stops")
                    }
                } label: {
                    CloseGlyph().foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Tuck the stop list away — its button below brings it back")
            }
            // Either key supplies stars (Google is asked first), so the
            // hint is for a driver with neither. Yelp is no longer free,
            // and its old developer page moved; Settings says where to go.
            if model.yelpAPIKey.isEmpty, model.googlePlacesAPIKey.isEmpty,
                model.poi.activeKind == .food || model.poi.activeKind == .hotel
            {
                HStack(spacing: GoldenLive.gap(6)) {
                    Text("Stars and hours need a Google Places or Yelp key:")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                    // Named the way Settings heads the key fields.
                    Button("add in ⚙ → Keys for extra info") { model.showSettings = true }
                        .buttonStyle(.plain)
                        .scaledFont(.caption, weight: .bold)
                        .foregroundStyle(.blue)
                }
            }
            // Reader: tapping a pin on the MAP selects its row here — scroll
            // that row into view, the same way tapping a route card brings
            // its route forward on the map.
            ScrollViewReader { scroller in
                ScrollView {
                    // The rows fill the window's width; the lazy stack builds only the
                    // ones on screen, and the tiles are picked after the first frame.
                    PoiRows(results: model.poi.results) { ranked, local in
                        poiRow(ranked, local: local)
                            .frame(maxWidth: .infinity)
                            .id(ranked.id)
                    }
                    .onGeometryChange(
                        for: CGFloat.self,
                        of: { $0.size.height },
                        action: { if abs(poiListHeight - $0) > 0.5 { poiListHeight = $0 } })
                }
                .frame(maxHeight: stopListMax)
                .footFade(poiListHeight > stopListMax + 0.5)
                .onChange(of: model.poi.selected?.id) { _, id in
                    guard let id else { return }
                    // To the top of the list: centred, a short list cut the
                    // rows above and below the chosen one.
                    withAnimation { scroller.scrollTo(id, anchor: .top) }
                }
            }
        }
        .collapsibleMenu("stops")
        .floatingCard()
        .frame(maxWidth: isCompact ? .infinity : golden.cardMax)
    }

    private var listTitle: String {
        // Nothing ranked on the route: the rows are the nearest ones around
        // it, and the title must not call them "ahead".
        let results = model.poi.results
        if !results.isEmpty, results.allSatisfy({ $0.placement == .offRoute }) {
            return "None on your route — the nearest ones near it"
        }
        if let category = model.poi.activeFoodCategory {
            return "\(category.rawValue) ahead — soonest first"
        }
        if let category = model.poi.activeStoreCategory {
            return "\(category.rawValue) stores — top-rated first"
        }
        if model.poi.activeKind == .gas, let fuel = model.poi.fuelType {
            return "\(fuel.rawValue) ahead — best price + detour first"
        }
        return "\(model.poi.activeKind?.rawValue ?? "Stops") ahead"
    }

    private func poiRow(_ ranked: POIService.RankedPOI, local: LocalMarks.Mark) -> some View {
        let isSelected = ranked.id == model.poi.selected?.id
        return Group {
            if isCompact {
                // A phone's row can be too narrow for the words and the
                // button side by side (a name and a phone number were cut):
                // the button then sits on the name's line, and the name
                // takes a second line. It used to go under all the words,
                // which left a hotel row a third taller with a blank band.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: GoldenLive.gap(8)) {
                        poiLead(ranked, local: local)
                        Spacer(minLength: 8)
                        poiAddButton(ranked)
                    }
                    HStack(spacing: GoldenLive.gap(8)) {
                        poiLead(ranked, local: local, buttonOnNameLine: true)
                    }
                }
            } else {
                HStack(spacing: GoldenLive.gap(8)) {
                    poiLead(ranked, local: local)
                    // Only as much room as the longest row needs (the card
                    // sizes to that row), so the price sits close to the name.
                    Spacer(minLength: 8)
                    poiPriceColumn(ranked)
                    poiAddButton(ranked)
                }
            }
        }
        .goldenPadding(8)
        .background(Color.black.opacity(isSelected ? 0.08 : 0.02))
        .clipShape(RoundedRectangle(cornerRadius: GoldenLive.gap(10), style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: GoldenLive.gap(10), style: .continuous))
        .onTapGesture { model.poi.choose(ranked) }
    }

    /// The tile and the words of one stop row.
    private func poiLead(
        _ ranked: POIService.RankedPOI, local: LocalMarks.Mark, buttonOnNameLine: Bool = false
    ) -> some View {
        Group {
            // The tile left of the name: a major chain's official logo, else
            // its initials in its own colours, else the local business's own
            // initials and colour.
            brandTile(ranked, local: local)
            VStack(alignment: .leading, spacing: 1) {
                // The brand as it writes itself: the map says "bp".
                if buttonOnNameLine {
                    // The miles ride beside the button too: under a
                    // one-line name the button's height left a blank band
                    // above them (seen on the shelter list, 2026-11-16).
                    HStack(alignment: .top, spacing: GoldenLive.gap(8)) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(BrandMark.displayName(ranked.item.name ?? "Stop"))
                                .scaledFont(size: 14, weight: .semibold)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                            poiMilesLine(ranked)
                                .scaledFont(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        poiAddButton(ranked)
                    }
                } else {
                    Text(BrandMark.displayName(ranked.item.name ?? "Stop"))
                        .scaledFont(size: 14, weight: .semibold)
                        .lineLimit(1)
                        .goldenFrame(maxWidth: 240, alignment: .leading)
                }
                // A phone's card has no room for the shower words beside the
                // miles (the miles wrapped into a narrow stack): they take
                // the next line there.
                let line =
                    isCompact
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 1))
                    : AnyLayout(HStackLayout(spacing: GoldenLive.gap(6)))
                line {
                    if !buttonOnNameLine { poiMilesLine(ranked) }
                    if ranked.showers == .standard || ranked.showers == .likely {
                        HStack(spacing: GoldenLive.gap(6)) {
                            Label(ranked.showers.rawValue, systemImage: "shower.fill")
                                .scaledFont(.caption, weight: .semibold)
                                .foregroundStyle(.blue)
                            // Driver correction. The shower claim here is a brand
                            // assumption ("Love's has showers"), and a trucker who
                            // detours for one and finds none has earned the right
                            // to say so — `ShowerAvailability.disprove` has been
                            // implemented and persisted all along with nothing
                            // able to call it, so the top rung of the resolution
                            // ladder (.disproven) was unreachable.
                            Button {
                                let c = ranked.item.placemark.coordinate
                                ShowerAvailability.disprove(lat: c.latitude, lon: c.longitude)
                                model.poi.refreshShowerResolution()
                            } label: {
                                Text(isCompact ? "no showers?" : "· no showers?")
                                    .scaledFont(.caption)
                                    .foregroundStyle(.secondary)
                                    .underline()
                            }
                            .buttonStyle(.plain)
                            .help("Report that this stop has no showers — FLOWS will stop claiming it does")
                        }
                    }
                }
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
                // Open or closed and until when, then the number to call
                // (owner, 2026-11-14), on a line of their own so the times fit.
                PlaceFactsRow(
                    status: ranked.openStatus
                        ?? ranked.isOpenNow.map { OpenStatus(isOpen: $0, until: .unknown) },
                    phone: ranked.phone, placeName: ranked.item.name ?? "this place",
                    stacked: isCompact
                )
                .scaledFont(.caption)
                // The parking company's own site, where a driver finds and
                // pays for a lot (owner, 2026-11-14).
                if model.poi.activeKind == .parking,
                    let brand = ParkingBrands.brand(for: ranked.item.name ?? ""),
                    let url = brand.url
                {
                    Link(destination: url) {
                        Text("Pay or book at \(brand.name)")
                            .foregroundStyle(.blue)
                            .underline()
                            .lineLimit(1)
                    }
                    .scaledFont(.caption)
                    .accessibilityLabel("Open the \(brand.name) website")
                }
                if ranked.rating != nil || ranked.costTier != nil {
                    StarsAndBucks(
                        stars: ranked.rating, costTier: ranked.costTier,
                        currency: model.costCountry.currencySymbol,
                        url: ranked.businessURL,
                        credit: ranked.ratingCredit)
                }
                // A phone's card is too narrow for a price column: the price
                // rides under the name as one line.
                if isCompact, let price = priceWords(ranked) {
                    Text(price.unit.map { "\(price.figure) \($0)" } ?? price.figure)
                        .scaledFont(.caption, weight: .semibold)
                        .monospacedDigit()
                        .foregroundStyle(price.posted ? Theme.cta : Color.secondary)
                }
            }
        }
    }

    /// How far a stop is and what it adds, with its fee or shelter kind.
    private func poiMilesLine(_ ranked: POIService.RankedPOI) -> some View {
        HStack(spacing: GoldenLive.gap(6)) {
            // Only a stop ranked along the route has miles AHEAD and a
            // detour; the rest are a straight line from the vehicle.
            let miles = max(ranked.aheadMeters, 0) / 1609.344
            switch ranked.placement {
            case .onRoute:
                // One text, so a narrow card wraps it between words
                // instead of stacking "in 2" over "mi".
                Text(
                    String(
                        "in \(miles.fixed(0)) mi · +\((2 * ranked.detourMeters / POIRanking.detourSpeedMps / 60).fixed(0)) min detour"
                    ))
            case .straightLine:
                Text(String("\(miles.fixed(0)) mi away"))
            case .offRoute:
                Text(String("\(miles.fixed(0)) mi away · not on your route"))
            }
            if let fee = ranked.parkingFee {
                Text(fee ? "· Paid" : "· Free")
                    .fontWeight(.semibold)
                    .foregroundStyle(fee ? Color.secondary : Theme.riskGreen)
            }
            if let type = ranked.shelterType {
                Text("· \(type)").fontWeight(.semibold)
            }
        }
    }

    /// The price column of a wide stop row.
    @ViewBuilder
    private func poiPriceColumn(_ ranked: POIService.RankedPOI) -> some View {
        if let price = priceWords(ranked) {
            VStack(alignment: .trailing, spacing: 0) {
                Text(price.figure)
                    .scaledFont(
                        size: price.big ? 19 : 10,
                        weight: price.big ? .heavy : .semibold,
                        design: price.big ? .rounded : .default
                    )
                    .monospacedDigit()
                    .foregroundStyle(price.posted ? Theme.cta : Color.secondary)
                if let unit = price.unit {
                    Text(unit)
                        .scaledFont(size: 9, weight: .semibold)
                        .foregroundStyle(.secondary)
                }
            }
            .goldenPadding(.trailing, 2)
        }
    }

    private func poiAddButton(_ ranked: POIService.RankedPOI) -> some View {
        // A place already on the trip wears the added-stop colour of its map
        // pin and its button takes it off again (owner 2026-11-15: "Add"
        // turns into "Remove"). It cannot be added twice.
        let name = ranked.item.name ?? "Stop"
        let at = ranked.item.placemark.coordinate
        let added = model.isDriveStop(name: name, coordinate: at)
        return Button(added ? "Remove" : "Add stop") {
            guard !added else {
                Task { await model.removeDriveStop(name: name, coordinate: at) }
                return
            }
            // A picked chain's logo stays cached (LogoCache's weekly check).
            if !BrandMark.logoClientID.isEmpty,
                let domain = BrandMark.logoDomain(for: ranked.item.name ?? "")
            {
                LogoCache.shared.notePicked(domain)
            }
            Task { await model.addStop(ranked.item) }
        }
        .scaledFont(size: 13, weight: .heavy)
        .lineLimit(1)
        .fixedSize()
        .buttonStyle(.plain)
        .goldenPadding(.horizontal, 12)
        .goldenFrame(minHeight: 32)
        .background(added ? AddedStopMark.color : Theme.cta)
        .foregroundStyle(added ? Color.white : Theme.onCTA)
        .clipShape(Capsule())
        .accessibilityLabel(
            added
                ? "Remove \(BrandMark.displayName(ranked.item.name ?? "Stop")) from the trip"
                : "Add \(BrandMark.displayName(ranked.item.name ?? "Stop")) as a stop")
    }

    /// A stop's price, in words. PRICE: the big slot shows LIVE station
    /// prices only (TomTom key, or Mexico's CRE feed) — a state average
    /// isn't a price, so it rides small and grey instead of masquerading as
    /// one. Gas and hotels only.
    private func priceWords(_ ranked: POIService.RankedPOI)
        -> (figure: String, unit: String?, big: Bool, posted: Bool)?
    {
        let kind = model.poi.activeKind
        guard kind == .gas || kind == .hotel else { return nil }
        if model.costCountry == .mexico, kind == .gas,
            ranked.isLivePrice, let mx = ranked.pricePerUnit
        {
            // The price is kept in US dollars a gallon so stations rank
            // like with like (livePriceProvider); shown as that under a
            // pesos-a-litre label, 23.80 a litre read "MX$5.02 /L". Back to
            // pesos a litre for the driver. It may be the CRE's posted
            // price or TomTom's, so the label claims neither.
            let pesosPerLitre = mx * FuelPrices.mxnPerUSD / FuelPrices.litersPerGallon
            return ("MX$\(pesosPerLitre.fixed(2))", "/L · posted", true, true)
        }
        if kind == .gas, !ranked.isLivePrice {
            return (
                ranked.pricePerUnit.map { "~$\($0.fixed(2)) est." } ?? "$ —",
                nil, false, false
            )
        }
        if kind == .hotel, ranked.pricePerUnit == nil {
            // No live nightly: a tier-anchored typical rate, clearly an
            // estimate — never a blank "$ —".
            return (
                "~$\(RatingsAndCost.estimatedNightly(costTier: ranked.costTier).fixed(0)) est.",
                "per night", false, false
            )
        }
        let unit =
            kind == .gas
            ? (model.poi.fuelType == .electric ? "/kWh" : "/gal")
            : "per night"
        return (
            ranked.pricePerUnit.map { "$\($0.fixed(2))" } ?? "$ —",
            unit, true, ranked.pricePerUnit != nil
        )
    }

    /// A stop's tile (owner, 2026-10-01): a major chain's official logo
    /// (BrandMark.logoURL — Brandfetch, once the app carries its client ID),
    /// shown over the chain's own initials and colours (BrandMark) while it
    /// loads or when there is none; a local business gets its own initials
    /// and colour, unique in the list (LocalMarks).
    private func brandTile(_ ranked: POIService.RankedPOI, local: LocalMarks.Mark) -> some View {
        let name = ranked.item.name ?? ""
        let mark = BrandMark.mark(for: name)
        // A parking company's letters and sign colours on a Parking row
        // (owner, 2026-11-14).
        let parking =
            ranked.parkingFee != nil || model.poi.activeKind == .parking
            ? ParkingBrands.brand(for: name) : nil
        let initials = parking?.initials ?? mark?.initials ?? local.initials
        let background = parking?.background ?? mark?.background ?? local.background
        let ink = parking?.ink ?? mark?.ink ?? local.ink
        return ZStack {
            RoundedRectangle(cornerRadius: GoldenLive.gap(7), style: .continuous)
                .fill(Color(red: background.r, green: background.g, blue: background.b))
            Text(initials)
                .font(
                    .system(
                        size: initials.count > 2 ? 10 : 13, weight: .heavy,
                        design: .rounded)
                )
                .foregroundStyle(Color(red: ink.r, green: ink.g, blue: ink.b))
                .minimumScaleFactor(0.6)
            if !BrandMark.logoClientID.isEmpty, let domain = BrandMark.logoDomain(for: name) {
                ChainLogo(domain: domain)
            }
        }
        .goldenFrame(width: 32, height: 32)
        .accessibilityHidden(true)
    }

    /// A chain's logo over its tile, from LogoCache: the picture already in
    /// memory shows on the first frame, so a list reopened does not blink
    /// from initials to logos.
    private struct ChainLogo: View {
        let domain: String
        @State private var image: Image?

        init(domain: String) {
            self.domain = domain
            _image = State(initialValue: Self.decoded[domain])
        }

        /// Decoded once per logo, not once per redraw.
        @MainActor private static var decoded: [String: Image] = [:]

        var body: some View {
            ZStack {
                if let image {
                    image.resizable().scaledToFit()
                        .goldenPadding(3)
                        .goldenFrame(width: 32, height: 32)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: GoldenLive.gap(7), style: .continuous))
                }
            }
            .task(id: domain) {
                LogoCache.shared.noteShown(domain)
                if let ready = Self.decoded[domain] {
                    image = ready
                    return
                }
                guard let data = await LogoCache.shared.data(domain: domain),
                    let made = Self.picture(data)
                else { return }
                if Self.decoded.count >= 64 { CacheEviction.dropHalf(&Self.decoded) }
                Self.decoded[domain] = made
                image = made
            }
        }

        private static func picture(_ data: Data) -> Image? {
            #if canImport(UIKit)
                return UIImage(data: data).map { Image(uiImage: $0) }
            #else
                return NSImage(data: data).map { Image(nsImage: $0) }
            #endif
        }
    }

    /// At the stop, but the way on could not be planned. Plain words, and
    /// NOT the arrival banner: nothing has been arrived at.
    private func continuationBanner(_ text: String) -> some View {
        HStack(spacing: GoldenLive.gap(12)) {
            Image(systemName: "exclamationmark.triangle.fill")
                .scaledFont(size: 20)
            Text(text)
                .scaledFont(size: 15, weight: .semibold)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Spacer()
            Button("Done") { model.endNavigation() }
                .buttonStyle(.borderedProminent)
        }
        .goldenPadding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: GoldenLive.gap(14), style: .continuous))
    }

    /// Arrival confirmation — navigation doesn't just vanish.
    private func arrivedBanner(_ name: String) -> some View {
        HStack(spacing: GoldenLive.gap(12)) {
            Image(systemName: "checkmark.circle.fill")
                .scaledFont(size: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text("Arrived")
                    .scaledFont(size: 15, weight: .bold)
                    .opacity(0.85)
                Text(name)
                    .scaledFont(size: 15, weight: .bold)
                    .lineLimit(1)
            }
            Spacer()
            // A round trip: the way back, planned the way the trip there was.
            if model.roundTripHome != nil {
                Button(model.headingBack ? "Planning…" : "Head back") {
                    Task { await model.headBack() }
                }
                .scaledFont(size: 15, weight: .heavy)
                .buttonStyle(.plain)
                .goldenPadding(.horizontal, 16)
                .goldenFrame(minHeight: Theme.tapMinimum)
                .background(Color.white)
                .foregroundStyle(Theme.riskGreen)
                .clipShape(Capsule())
                .disabled(model.headingBack)
            }
            Button("Done") { model.endNavigation() }
                .scaledFont(size: 15, weight: .heavy)
                .buttonStyle(.plain)
                .goldenPadding(.horizontal, 16)
                .goldenFrame(minHeight: Theme.tapMinimum)
                .background(model.roundTripHome != nil ? Color.white.opacity(0.25) : Color.white)
                .foregroundStyle(model.roundTripHome != nil ? Color.white : Theme.riskGreen)
                .clipShape(Capsule())
        }
        .goldenPadding(14)
        .frame(maxWidth: isCompact ? .infinity : golden.cardMax)
        .background(Theme.riskGreen.opacity(0.95))
        .foregroundStyle(.white)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .shadow(color: Theme.cardShadow, radius: 14, y: 5)
    }

    // MARK: long-trip share — one nudge per trip (200+ mile route or day)

    /// "Tell someone where you're going." iOS cannot start a Find My live
    /// share for the user (no API — only Messages/Find My can), so this is
    /// the honest version: a prefilled text the driver sends with one tap.
    /// Trigger + message live in TripShareLogic; the one-per-trip latch in
    /// AppModel.maybeOfferTripShare.
    private var tripShareBanner: some View {
        shareBannerBody
            // The picker rides the BANNER (always rendered while the offer is
            // up) — mounted on the fuel cluster it never appeared for walking
            // routes or drivers with no saved vehicle.
            #if os(iOS)
                .sheet(isPresented: $showShareContactPicker) {
                    ContactPicker { name, phone in
                        sendShare(name: name, phone: phone)
                    }
                }
                // A sheet is presented into its own environment root and does
                // NOT inherit the presenter's appearance — say it again here or
                // settings opens bright white in a dark cab.
                .presentationColorScheme(model.resolvedColorScheme)
            #endif
    }

    @State private var shareErrorText: String?

    private var shareBannerBody: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(4)) {
            Label(
                "Long trip. Share your route?",
                systemImage: "paperplane.fill"
            )
            .scaledFont(size: 15, weight: .bold)
            if let shareErrorText {
                Text(shareErrorText)
                    .scaledFont(size: 15, weight: .semibold)
                    .foregroundStyle(.red)
            }
            if showShareChooser {
                shareChooserRows
            } else {
                // The words and the buttons share one row, so the box is no
                // taller than it has to be (owner, 2026-11-17).
                HStack(spacing: GoldenLive.gap(8)) {
                    Text("Sends your route, arrival time and a map.")
                        .scaledFont(size: 12)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Not now") {
                        model.tripSharePrompt = false
                        shareErrorText = nil
                    }
                    .scaledFont(size: 15, weight: .bold)
                    .buttonStyle(.plain)
                    .fixedSize()
                    .goldenPadding(.horizontal, 12)
                    .goldenFrame(minHeight: Theme.tapMinimum)  // HIG driving target
                    .background(Color.white.opacity(0.25))
                    .clipShape(Capsule())
                    Button("Share") { startShare() }
                        .scaledFont(size: 15, weight: .heavy)
                        .buttonStyle(.plain)
                        .fixedSize()
                        .goldenPadding(.horizontal, 14)
                        .goldenFrame(minHeight: Theme.tapMinimum)
                        .background(Color.white)
                        .foregroundStyle(Theme.onLight)
                        .clipShape(Capsule())
                }
            }
        }
        .goldenPadding(.horizontal, 12)
        .goldenPadding(.vertical, 8)
        .frame(maxWidth: isCompact ? .infinity : golden.cardMax)
        .background(Theme.cta.opacity(0.95))
        .foregroundStyle(Theme.onCTA)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .shadow(color: Theme.cardShadow, radius: 14, y: 5)
        .onDisappear { showShareChooser = false }
    }

    /// Share pressed: one obvious candidate → straight to Messages (the
    /// emergency contact is the default). Several → pick from a short list,
    /// best first. None → the contacts picker (iOS; macOS opens settings,
    /// where the emergency contact fields live — it has no CNContactPicker).
    private func startShare() {
        let candidates = model.tripShareCandidates()
        if candidates.count == 1 {
            sendShare(name: candidates[0].name, phone: candidates[0].phone)
        } else if candidates.isEmpty {
            #if os(iOS)
                showShareContactPicker = true
            #else
                model.showSettings = true
            #endif
        } else {
            showShareChooser = true
        }
    }

    /// Suggested people, best first: emergency contact, then the people
    /// actually texted before (frequency + recency, from on-device history).
    private var shareChooserRows: some View {
        VStack(spacing: GoldenLive.gap(6)) {
            ForEach(
                Array(model.tripShareCandidates().prefix(4).enumerated()),
                id: \.offset
            ) { index, person in
                Button {
                    sendShare(name: person.name, phone: person.phone)
                } label: {
                    HStack(spacing: GoldenLive.gap(8)) {
                        Image(systemName: index == 0 ? "star.fill" : "person.fill")
                            .scaledFont(size: 15)
                        Text(person.name)
                            .scaledFont(size: 15, weight: .semibold)
                            .lineLimit(1)
                        Spacer()
                        Text("Text")
                            .scaledFont(size: 15, weight: .heavy)
                            .goldenPadding(.horizontal, 12)
                            .goldenFrame(minHeight: 30)
                            .background(Color.white)
                            .foregroundStyle(Theme.onLight)
                            .clipShape(Capsule())
                    }
                    .goldenPadding(.horizontal, 10)
                    .goldenFrame(minHeight: Theme.tapMinimum)
                    .background(Color.white.opacity(0.18))
                    .clipShape(RoundedRectangle(cornerRadius: GoldenLive.gap(10), style: .continuous))
                }
                .buttonStyle(.plain)
            }
            #if os(iOS)
                Button("Someone else") { showShareContactPicker = true }
                    .scaledFont(size: 15, weight: .bold)
                    .buttonStyle(.plain)
                    .goldenFrame(maxWidth: .infinity, minHeight: 34)
                    .background(Color.white.opacity(0.25))
                    .clipShape(Capsule())
            #endif
        }
    }

    /// Open Messages prefilled (driver still taps send — apps cannot send a
    /// text silently) and remember the recipient for future suggestions.
    private func sendShare(name: String, phone: String) {
        guard let url = model.tripShareURL(phone: phone) else {
            // No usable number (a contact card with no phone) — keep the
            // banner up and say why, or the one-per-trip offer would vanish
            // with no message sent and never come back.
            shareErrorText = "That contact has no phone number. Pick someone else."
            // "Someone else" sits in the chooser, which a single contact never
            // opened: without this the banner could only repeat the error.
            showShareChooser = true
            return
        }
        openURL(url)
        model.shareHistory.recordShare(name: name, phone: phone)
        shareErrorText = nil
        showShareChooser = false
        model.tripSharePrompt = false
    }

    // MARK: escalating-risk prompt — flashing, driver-approved reroute

    private func escalationBanner(_ escalation: AppModel.Escalation) -> some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
            Label {
                Text(escalation.headline)
                    .scaledFont(size: 15, weight: .bold)
                    .lineLimit(2)
            } icon: {
                Image(systemName: "exclamationmark.octagon.fill")
                    .scaledFont(size: 20)
            }
            HStack(spacing: GoldenLive.gap(8)) {
                Text("Risk on this route has risen to \(FlowsCore.riskBand(score: escalation.newRisk).rawValue).")
                    .scaledFont(size: 15)
                Spacer()
                Button("Continue") { model.dismissEscalation() }
                    .scaledFont(size: 15, weight: .bold)
                    .buttonStyle(.plain)
                    .goldenPadding(.horizontal, 16)
                    .goldenFrame(minHeight: Theme.tapMinimum)  // HIG driving target
                    .background(Color.white.opacity(0.25))
                    .clipShape(Capsule())
                Button("Reroute") {
                    Task { await model.approveEscalationReroute() }
                }
                .scaledFont(size: 15, weight: .heavy)
                .buttonStyle(.plain)
                .goldenPadding(.horizontal, 18)
                .goldenFrame(minHeight: Theme.tapMinimum)
                .background(Color.white)
                .foregroundStyle(Theme.riskRed)
                .clipShape(Capsule())
            }
        }
        .goldenPadding(12)
        .frame(maxWidth: isCompact ? .infinity : golden.cardMax)
        .background(
            (FlowsCore.riskBand(score: escalation.newRisk) == .red
                ? Theme.riskRed : Theme.riskYellow)
                .opacity(escalationPulse ? 0.95 : 0.65)
        )
        .foregroundStyle(FlowsCore.riskBand(score: escalation.newRisk) == .red ? .white : .black)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .shadow(color: Theme.cardShadow, radius: 14, y: 5)
        // Scoped to THIS view. A repeatForever driven through withAnimation
        // puts every view updated in the same transaction into the repeating
        // animation — which is how a hazard pulse ended up blinking the
        // music menu's rows. Reduce Motion (and photosensitivity) holds the
        // banner at its strong opacity instead of breathing it.
        .animation(
            reduceMotion
                ? nil
                : .easeInOut(duration: 0.55).repeatForever(autoreverses: true),
            value: escalationPulse
        )
        .onAppear { escalationPulse = true }
        .onDisappear { escalationPulse = false }
    }

    // MARK: imminent hazard — shared banner (also shown while planning)

    private func imminentBanner(_ warning: AppModel.ImminentWarning) -> some View {
        let kind = ShelterPolicy.kind(
            forEvent: warning.event, severityScore: warning.severityScore)
        let live = model.mode == .navigating
        return ImminentBannerView(
            warning: warning, isCompact: isCompact,
            // Its X tucks it into the tray with the other icons; the warning
            // is still in force and a tap brings it back.
            onDismiss: { model.tuckImminentWarning() },
            onShelterDelay: warning.action == .shelter
                ? { findShelter(for: warning, kind: kind) } : nil,
            onFindRest: warning.action == .restArea
                ? {
                    model.collapsedPanels.remove("stops")
                    Task { await model.poi.request(.rest, aheadOf: model.effectivePosition) }
                } : nil,
            liveLine: live && warning.action == .shelter ? liveWarningLine(warning, kind: kind) : nil,
            vehicle: model.vehicleShape)
    }

    /// "Tornado warning 6 miles ahead, moving northeast at 35mph, shelter
    /// until 2:15pm." — the short line a live drive shows instead of the
    /// long message.
    private func liveWarningLine(
        _ warning: AppModel.ImminentWarning, kind: ShelterPolicy.Kind
    ) -> String {
        var miles: Double?
        if let at = warning.incidentCoordinate, let here = model.effectivePosition {
            miles = POIRanking.meters(at, here) / 1609.344
        }
        return LiveWarning.liveLine(
            event: warning.event, wait: kind == .inVehicle, miles: miles,
            motion: warning.motion, until: warning.expires)
    }

    /// "Find Shelter": pick the best shelter ahead on the road, route to it
    /// (or make it the next stop), and say so. The wait timer and ETA
    /// allowance still begin, as before.
    private func findShelter(for warning: AppModel.ImminentWarning, kind: ShelterPolicy.Kind) {
        model.beginShelter(for: warning)
        // Only look for a place when a place is the answer: for a
        // visibility or hydroplaning hazard the vehicle IS shelter.
        guard kind != .inVehicle else { return }
        // A fresh search brings a tucked stop list back out.
        model.collapsedPanels.remove("stops")
        Task {
            await model.poi.request(.shelter, aheadOf: model.effectivePosition)
            guard model.mode == .navigating, let best = model.poi.results.first else { return }
            if await model.addStop(best.item) {
                shelterStopName = BrandMark.displayName(best.item.name ?? "shelter")
                let words = LiveWarning.chosenLine(
                    name: BrandMark.displayName(best.item.name ?? "shelter"),
                    meters: best.aheadMeters)
                model.showPlaceNote(words)
                DriveVoice.shared.speak(words, force: true)
            }
        }
    }

    /// Sheltering time already added to the ETA — visible so the driver
    /// knows the arrival time includes it. Only the wait still ahead: it
    /// counts down with the shelter timer, as the ETA does (a part-minute
    /// reads as a whole one, never "+0 min").
    private var shelterDelayChip: some View {
        Label(
            String("+\(((model.stopDelayAheadSeconds / 60).rounded(.up)).fixed(0)) min stopped time in ETA"),
            systemImage: "clock.badge.exclamationmark"
        )
        .scaledFont(size: 15, weight: .semibold)
        .goldenPadding(.horizontal, 12)
        .goldenPadding(.vertical, 8)
        .background(Theme.cardBackground)
        .clipShape(Capsule())
        .shadow(color: Theme.cardShadow, radius: 8, y: 3)
    }

    /// Next scheduled trip need (fuel/food/rest cadence) with its countdown;
    /// tapping runs that need's POI search.
    private func tripNeedChip(_ event: TripNeeds.Event) -> some View {
        let currentMile = model.tripNeedsMile
        return Button {
            Task { await model.requestTripNeed(event) }
        } label: {
            HStack(spacing: GoldenLive.gap(6)) {
                Image(systemName: event.need.symbol)
                Text("\(event.need.chipLabel) in \(Int(max(event.mile - currentMile, 0).rounded())) mi")
            }
            .scaledFont(size: 15, weight: .semibold)
            .goldenPadding(.horizontal, 12)
            .goldenPadding(.vertical, 8)
            .background(Theme.cardBackground)
            .clipShape(Capsule())
            .shadow(color: Theme.cardShadow, radius: 8, y: 3)
        }
        .buttonStyle(.plain)
    }

    // MARK: instruction banner

    /// Top-center, built for a half-second glance: the DISTANCE COUNTDOWN is
    /// the biggest thing on screen (monospaced digits so it ticks in place),
    /// with the maneuver text right under it.
    @ViewBuilder
    private var instructionBanner: some View {
        if let g = model.navigation.guidance {
            // Off the planned road, the next turn on the old line is no
            // longer true. It stayed up, countdown and all, for as long as a
            // new road could not be found (no signal: up to two minutes
            // between tries) with nothing to say it was stale. The voice
            // already goes quiet here (speakTurn); the banner says why.
            if g.isOffRoute || model.navigation.isRerouting {
                banner(
                    distance: "Off the route",
                    instruction: "Finding a new way",
                    rerouting: model.navigation.isRerouting,
                    live: false, lost: true)
            } else {
                banner(
                    distance: distanceText(g.distanceToManeuver),
                    instruction: g.instruction,
                    rerouting: model.navigation.isRerouting,
                    live: true)
            }
        } else if let route = model.navigation.route {
            // No GPS fix yet: route preview instead of an empty HUD — first
            // real instruction plus a "waiting" chip so the state is obvious.
            banner(
                distance: "Waiting for GPS — previewing route",
                instruction: firstInstruction(of: route),
                rerouting: false,
                live: false)
        }
    }

    /// How much longer to sit out the hazard, and the shelter stop Find
    /// Shelter added, in a yellow strip under the directions (owner
    /// 2026-11-20: inside the directions window it crowded them). Tapping it
    /// reopens the alert with a way out.
    @ViewBuilder
    private var shelterCountdown: some View {
        if let session = model.shelterSession {
            let left = ShelterPolicy.countdownText(session.until.timeIntervalSince(shelterTick))
            Button {
                showShelterSheet = true
            } label: {
                HStack(spacing: GoldenLive.gap(6)) {
                    Image(systemName: session.kind == .inVehicle ? "car.fill" : "house.fill")
                    Text(shelterStopName.map { "Shelter stop: \($0)" } ?? "Shelter")
                        .lineLimit(1)
                    Text(left)
                        .monospacedDigit()
                        .goldenPadding(.horizontal, 6)
                        .background(Color.black.opacity(0.12))
                        .clipShape(Capsule())
                }
                .scaledFont(size: 15, weight: .bold)
                .foregroundStyle(Color.black)
                .goldenPadding(.horizontal, 12)
                .goldenPadding(.vertical, 8)
                .background(Theme.riskYellow)
                .clipShape(Capsule())
                .shadow(color: Theme.cardShadow, radius: 8, y: 3)
            }
            .buttonStyle(.plain)
            .help("Sheltering — tap to leave early or read the official alert")
            .accessibilityLabel(
                (shelterStopName.map { "Shelter stop \($0)" } ?? "Sheltering") + ", \(left) left")
        }
    }

    /// Tapping the countdown: the two things a sheltering driver might
    /// actually want — go anyway, or read the official word.
    @ViewBuilder
    private var shelterSheet: some View {
        if let session = model.shelterSession {
            VStack(alignment: .leading, spacing: GoldenLive.gap(10)) {
                HStack {
                    Label(session.event, systemImage: "clock.badge.exclamationmark")
                        .scaledFont(size: 15, weight: .bold)
                        .lineLimit(2)
                    Spacer()
                    Button {
                        showShelterSheet = false
                    } label: {
                        CloseGlyph()
                    }
                    .buttonStyle(.plain)
                }
                Text(session.kind.advice)
                    .scaledFont(size: 13)
                    .foregroundStyle(.secondary)
                Text("\(ShelterPolicy.countdownText(session.until.timeIntervalSince(shelterTick))) left")
                    .goldenFont(size: 22, weight: .heavy, design: .rounded)
                    .monospacedDigit()
                HStack(spacing: GoldenLive.gap(8)) {
                    Button {
                        model.endShelter()
                        showShelterSheet = false
                    } label: {
                        Text("Stop timer and drive on")
                            .scaledFont(size: 14, weight: .heavy)
                            .frame(maxWidth: .infinity)
                            .goldenFrame(minHeight: Theme.tapMinimum)
                            .background(Theme.cta)
                            .foregroundStyle(Theme.onCTA)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    if let url = session.sourceURL {
                        Link(destination: url) {
                            Text("Official report")
                                .scaledFont(size: 14, weight: .heavy)
                                .frame(maxWidth: .infinity)
                                .goldenFrame(minHeight: Theme.tapMinimum)
                                .background(Theme.fill(0.08))
                                .clipShape(Capsule())
                        }
                    }
                }
            }
            .floatingCard()
            .frame(maxWidth: isCompact ? .infinity : golden.cardMax)
        }
    }

    private func banner(
        distance: String, instruction: String,
        rerouting: Bool, live: Bool, lost: Bool = false
    ) -> some View {
        // A phone held upright: the compass and the exit sign ride the
        // distance's own line, so the words run the whole way to the edge
        // and the window is a line shorter (owner, 2026-11-17).
        let stretched = isCompact
        return HStack(spacing: GoldenLive.gap(stretched ? 10 : 14)) {
            // The lane box IS the arrow beside the directions (owner,
            // 2026-10-01): one arrow per lane, each the movement its lane
            // serves, the lanes to be in green — one green arrow when the
            // lanes aren't known. It MATCHES the words (ManeuverSymbol): a
            // right turn drawn beside "turn left" is worse than no icon.
            // Off the route there is no turn to draw, and the old turn's
            // lanes would be as wrong as its words.
            if lost {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .goldenFont(size: 22, weight: .bold)
                    .goldenFrame(minWidth: 40, minHeight: 40)
                    .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: GoldenLive.gap(8)))
                    .overlay(
                        RoundedRectangle(cornerRadius: GoldenLive.gap(8))
                            .stroke(Color.white.opacity(0.25), lineWidth: 1)
                    )
                    .accessibilityHidden(true)
            } else {
                laneBox(instruction: instruction, live: live)
            }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: GoldenLive.gap(8)) {
                    Text(distance)
                        .font(
                            live
                                ? .system(size: 30, weight: .heavy, design: .rounded)
                                : .system(size: 15, weight: .semibold)
                        )
                        .monospacedDigit()
                        .minimumScaleFactor(0.6)
                        .lineLimit(stretched ? 1 : nil)
                        .opacity(live ? 1 : 0.75)
                    if stretched {
                        Spacer(minLength: 4)
                        bannerTrailing(instruction: instruction, rerouting: rerouting, inline: true)
                    }
                }
                Text(instruction)
                    .scaledFont(size: live ? 16 : 19, weight: live ? .semibold : .bold)
                    .opacity(live ? 0.9 : 1)
                    .minimumScaleFactor(0.7)
                    .lineLimit(2)
                // The reminder to move over for the exit or turn ahead (owner,
                // 2026-11-17), else the lanes in words, under the directions.
                if !lost, let reminder = model.laneReminder {
                    Text(reminder)
                        .scaledFont(size: 11, weight: .semibold)
                        .foregroundStyle(Theme.riskGreen)
                        .minimumScaleFactor(0.8)
                        .lineLimit(2)
                } else if !lost, let lanesSaid = laneWords(instruction: instruction) {
                    Text(lanesSaid)
                        .scaledFont(size: 11, weight: .semibold)
                        .foregroundStyle(Theme.riskGreen)
                        .lineLimit(1)
                }
            }
            // Take the room between the icon and the compass instead of
            // leaving it empty.
            .frame(maxWidth: .infinity, alignment: .leading)
            if !stretched {
                bannerTrailing(instruction: instruction, rerouting: rerouting, inline: false)
            }
        }
        .goldenPadding(14)
        .frame(maxWidth: isCompact ? .infinity : golden.cardMax)
        .background(Theme.chrome.opacity(0.92))
        .foregroundStyle(.white)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .shadow(color: Theme.cardShadow, radius: 14, y: 5)
    }

    /// What stands at the directions' right: the rerouting spinner, the exit
    /// sign and the compass; the wait countdown sits under the directions.
    /// `inline` is the phone's form, small enough for the distance's own line.
    @ViewBuilder
    private func bannerTrailing(instruction: String, rerouting: Bool, inline: Bool) -> some View {
        if rerouting {
            ProgressView()
        }
        // On the highway, the exit to take in big numbers, left of the
        // compass (owner, 2026-10-01) — as the green sign shows it.
        if let exit = ManeuverSymbol.exitNumber(in: instruction) {
            exitSign(exit, inline: inline)
        }
        bannerCompass(inline: inline)
    }

    /// The side to light for this instruction, with the exit rule (LaneTiming.laneSide).
    private func exitAwareSide(instruction: String, lanes: [LaneData.Lane]) -> ManeuverSymbol.Side {
        let raw = model.location.latest?.speed ?? -1
        return LaneTiming.laneSide(
            instruction: instruction, lanes: lanes, speedMps: raw >= 0 ? raw : .nan)
    }

    /// The lane box: one arrow per lane (LaneBox), lit green where to be.
    /// Arrival keeps its pin; a single arrow is drawn large, many smaller so
    /// a five-lane interchange still fits the window.
    @ViewBuilder
    private func laneBox(instruction: String, live: Bool) -> some View {
        let lanes = model.upcomingLanes
        let arrows = LaneBox.arrows(
            lanes: lanes,
            recommended: LaneData.recommended(
                lanes: lanes, maneuver: exitAwareSide(instruction: instruction, lanes: lanes)),
            instruction: instruction)
        let arriving = ManeuverSymbol.symbol(for: instruction) == "mappin.circle.fill"
        let single: CGFloat = live ? 32 : 26
        let size = arrows.count <= 1 ? single : max(14, single - 4 - CGFloat(arrows.count - 1) * 3)
        HStack(spacing: arrows.count > 1 ? 4 : 0) {
            if arriving {
                Image(systemName: "mappin.circle.fill")
                    .font(.system(size: single, weight: .bold))
                    .foregroundStyle(Theme.riskGreen)
            } else {
                ForEach(Array(arrows.enumerated()), id: \.offset) { _, arrow in
                    LaneArrowGlyph(arrow: arrow, size: size, moving: model.laneMoving)
                }
            }
        }
        .goldenPadding(6)
        .goldenFrame(minWidth: live ? 46 : 40, minHeight: live ? 46 : 40)
        .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: GoldenLive.gap(8)))
        .overlay(RoundedRectangle(cornerRadius: GoldenLive.gap(8)).stroke(Color.white.opacity(0.25), lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(laneWords(instruction: instruction) ?? instruction)
    }

    /// The lanes in words ("Use the 2 right lanes"), from the tagged lanes or
    /// what the instruction says; nil when there is nothing to say.
    private func laneWords(instruction: String) -> String? {
        let lanes = model.upcomingLanes
        if !lanes.isEmpty {
            let lit = LaneData.recommended(
                lanes: lanes, maneuver: exitAwareSide(instruction: instruction, lanes: lanes))
            return LaneData.summary(lanes: lanes, recommended: lit)
        }
        return LaneGuidance.advice(for: instruction)?.text
    }

    /// The exit's number as the green highway sign gives it.
    private func exitSign(_ number: String, inline: Bool = false) -> some View {
        // On the distance's line the sign lies flat: "EXIT 12".
        let layout = inline ? AnyLayout(HStackLayout(spacing: 4)) : AnyLayout(VStackLayout(spacing: 0))
        return layout {
            Text("EXIT")
                .goldenFont(size: 9, weight: .heavy)
            Text(number)
                .goldenFont(size: inline ? 20 : 26, weight: .heavy, design: .rounded)
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .lineLimit(1)
        }
        .goldenPadding(.horizontal, 8)
        .goldenPadding(.vertical, inline ? 2 : 4)
        .foregroundStyle(.white)
        .background(
            Color(red: 0, green: 0.42, blue: 0.25),
            in: RoundedRectangle(cornerRadius: GoldenLive.gap(6), style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: GoldenLive.gap(6), style: .continuous)
                .stroke(Color.white, lineWidth: 1.5)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Exit \(number)")
    }

    /// A compass rose on the banner's right: the needle points north while
    /// the map turns with the road, so a glance answers "which way am I
    /// actually headed?" without hunting for a floating control.
    private func bannerCompass(inline: Bool = false) -> some View {
        let heading = CompassReading.normalized(compassTurn)
        // The needle turns with the same reading the words give.
        let needle = compassKnown ? compassTurn : (roadAheadBearing ?? 0)
        // On the distance's line the reading stands beside a smaller dial.
        let layout = inline ? AnyLayout(HStackLayout(spacing: 9)) : AnyLayout(VStackLayout(spacing: 2))
        let face = golden.iconCircle * (inline ? 0.66 : 0.82)
        return layout {
            ZStack {
                // A lighter face with a rim: on the near-black banner an
                // unrimmed circle simply disappeared.
                Circle().fill(Color.white.opacity(0.16))
                Circle().stroke(Color.white.opacity(0.45), lineWidth: 1)
                Image(systemName: "location.north.fill")
                    .scaledFont(size: inline ? 11 : 13, weight: .bold)
                    .foregroundStyle(Theme.riskRed)
                    .rotationEffect(.degrees(-needle))
                Text("N")
                    .scaledFont(size: inline ? 7 : 8, weight: .heavy)
                    .foregroundStyle(.white)
                    .offset(y: inline ? -10.5 : -13)
                    .rotationEffect(.degrees(-needle))
            }
            .frame(width: face, height: face)
            // The reading in words and degrees — the part a driver can use
            // without interpreting a needle.
            // No course yet (parked, or a Mac with no movement): the way
            // the road ahead runs, read from the route itself, so the
            // degrees and letters are always there (owner, 2026-11-16).
            // A dash only when there is no road to read either.
            Text(
                compassKnown
                    ? CompassReading.label(heading)
                    : roadAheadBearing.map(CompassReading.label) ?? "—"
            )
            .scaledFont(size: 10, weight: .bold)
            .monospacedDigit()
            .foregroundStyle(.white.opacity(0.9))
            .fixedSize()
        }
        .animation(.easeOut(duration: 0.3), value: compassTurn)
        .onAppear { turnCompass(to: model.location.course) }
        .onChange(of: model.location.course) { _, course in turnCompass(to: course) }
        .help("Heading")
    }

    /// The way the route runs just ahead of the vehicle, in degrees; nil
    /// with no route. The compass reads it while there is no course.
    private var roadAheadBearing: Double? {
        guard let route = model.navigation.route else { return nil }
        let mile = (model.navigation.guidance?.alongMeters ?? 0) / 1609.344
        return route.point(atMile: mile + 0.01)?.bearingDegrees
    }

    /// Turn the needle the short way to `course`: the angle is kept
    /// unwrapped, so 359° → 1° is two degrees, not the whole dial (the
    /// wrapped heading spun it on every jitter across north). A course of
    /// -1 is unknown — stopped — and the needle stays where it was instead
    /// of swinging to north.
    private func turnCompass(to course: CLLocationDirection) {
        guard course >= 0 else { return }
        compassKnown = true
        var step = (course - compassTurn).truncatingRemainder(dividingBy: 360)
        if step > 180 { step -= 360 } else if step < -180 { step += 360 }
        compassTurn += step
    }

    private func firstInstruction(of route: PlannedRoute) -> String {
        route.route.steps.first(where: { !$0.instructions.isEmpty })?.instructions
            ?? "Head toward \(route.destinationName)"
    }

    private var alertStrip: some View {
        Label(model.alerts.activeHeadlines[0], systemImage: "exclamationmark.triangle.fill")
            .scaledFont(size: 15, weight: .semibold)
            .lineLimit(1)
            .goldenPadding(.horizontal, 12)
            .goldenPadding(.vertical, 8)
            .background(Theme.riskYellow.opacity(0.92))
            .foregroundStyle(.black)
            .clipShape(Capsule())
    }

    // MARK: bottom bar

    /// Every button on the drive bar stands this tall — the controls in the
    /// first row and the stop buttons in the second alike (owner,
    /// 2026-10-01: the two rows' buttons were different sizes).
    private var barButtonHeight: CGFloat { golden.points(46) }

    private var bottomBar: some View {
        // The controls over the stop buttons, the two rows ONE width — the
        // wider of them — so a wide window never shows a first row spread
        // across it over a second row bunched in the middle (the Mac, owner
        // 2026-10-01): the trip total and End move in to meet the stop
        // buttons. One row of controls when it fits, two or three when it
        // doesn't; the stop buttons drop their words before they scroll.
        ViewThatFits(in: .horizontal) {
            barLayout(iconOnlyStops: false) { controlsRow }
            barLayout(iconOnlyStops: true) { controlsRow }
            barLayout(iconOnlyStops: true) { controlsTwoRows }
            // A screen held upright: the trip total, the music keys and End
            // on top, and under them EVERY other button in even rows that
            // fill the bar: nothing scrolls sideways and no row has a hole
            // in it (owner, 2026-11-16).
            VStack(spacing: GoldenLive.gap(8)) {
                HStack(spacing: 0) {
                    tripStats
                    Spacer(minLength: GoldenLive.gap(6))
                    if MusicController.isAvailable {
                        musicControls
                        Spacer(minLength: GoldenLive.gap(6))
                    }
                    endButton
                }
                buttonGrid
            }
            // A small phone: the time over the miles, so the total still
            // shares the music keys' row and the bar is three rows of
            // buttons tall, no more (owner, 2026-11-17).
            VStack(spacing: GoldenLive.gap(8)) {
                HStack(spacing: 0) {
                    tripStatsStacked
                    Spacer(minLength: GoldenLive.gap(6))
                    if MusicController.isAvailable {
                        musicControls
                        Spacer(minLength: GoldenLive.gap(6))
                    }
                    endButton
                }
                buttonGrid
            }
            // The largest text sizes: the total takes a row of its own.
            VStack(spacing: GoldenLive.gap(8)) {
                HStack {
                    tripStats
                    Spacer(minLength: 0)
                }
                HStack(spacing: GoldenLive.gap(10)) {
                    if MusicController.isAvailable {
                        musicControls
                    }
                    Spacer(minLength: 4)
                    endButton
                }
                buttonGrid
            }
        }
        .floatingCard()
        // The card itself is the bar's drawn box; its row is the whole width.
        .chromeRegion("window.bottomBar")
        // The windows the bar opens are no wider than the bar itself.
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            registry.setBarWidth($0)
        }
        // The bar hugs its content instead of stretching across the whole
        // window bottom; it stays centered and only goes edge-to-edge on
        // compact (phone-width) layouts.
        .frame(maxWidth: isCompact ? .infinity : nil)
        .frame(maxWidth: .infinity, alignment: .center)
    }

    /// The controls over the stop buttons. On a wide window the pair takes
    /// the wider row's own width and the other row stretches to it; on a
    /// phone both fill the bar.
    private func barLayout<Controls: View>(
        iconOnlyStops: Bool,
        @ViewBuilder controls: () -> Controls
    )
        -> some View
    {
        VStack(spacing: GoldenLive.gap(8)) {
            controls()
            poiButtonRow(iconOnly: iconOnlyStops)
        }
        .fixedSize(horizontal: !isCompact, vertical: false)
    }

    /// Trip total, the controls, End — one row.
    private var controlsRow: some View {
        HStack(spacing: GoldenLive.gap(10)) {
            tripStats
            Spacer(minLength: 12)
            recenterButton
            radioButton
            if MusicController.isAvailable {
                musicControls
            }
            towingButton
            Spacer(minLength: 12)
            endButton
        }
    }

    /// The same in two rows, for a window too narrow for one.
    private var controlsTwoRows: some View {
        VStack(spacing: GoldenLive.gap(8)) {
            HStack(spacing: GoldenLive.gap(10)) {
                tripStats
                Spacer(minLength: 8)
                recenterButton
                endButton
            }
            HStack(spacing: GoldenLive.gap(10)) {
                radioButton
                if MusicController.isAvailable {
                    musicControls
                }
                Spacer(minLength: 8)
                towingButton
            }
        }
    }

    /// Time and distance left, side by side in one type size under a single
    /// "Total" header whose rule spans both — one reading, not two chips.
    /// The tank's remaining range is NOT repeated here; the gauge cluster
    /// above already carries it.
    @ViewBuilder
    private var tripStats: some View {
        // To the final destination, the way on from an added stop included
        // (it used to be this leg alone, under this same header).
        if let remaining = model.tripRemaining {
            VStack(alignment: .leading, spacing: 1) {
                Text(remaining.toStop ? "Remaining to next stop" : "Total remaining to destination")
                    .scaledFont(size: 9, weight: .bold)
                    .foregroundStyle(.secondary)
                Rectangle()
                    .fill(Color.secondary.opacity(0.45))
                    .goldenFrame(height: 1)
                HStack(spacing: GoldenLive.gap(8)) {
                    Text(etaText(remaining.seconds))
                    Divider().goldenFrame(height: 16)
                    Text(distanceText(remaining.meters))
                }
                .scaledFont(size: 17, weight: .bold)
                .monospacedDigit()
            }
            .fixedSize()
        }
    }

    /// The same reading in a button's height: the time over the miles, the
    /// miles saying what they run to.
    @ViewBuilder
    private var tripStatsStacked: some View {
        if let remaining = model.tripRemaining {
            VStack(alignment: .leading, spacing: 1) {
                Text(etaText(remaining.seconds))
                    .scaledFont(size: 16, weight: .bold)
                Text(distanceText(remaining.meters) + (remaining.toStop ? " to stop" : " to go"))
                    .scaledFont(size: 12, weight: .semibold)
                    .foregroundStyle(.secondary)
            }
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
            .frame(maxHeight: barButtonHeight)
            .accessibilityElement(children: .combine)
        }
    }

    /// Back to the vehicle: a car under a magnifying glass (owner,
    /// 2026-10-01) — it zooms the map back onto the vehicle.
    @ViewBuilder
    private var recenterButton: some View { recenterButton(wide: false) }

    @ViewBuilder
    private func recenterButton(wide: Bool) -> some View {
        if model.mode == .navigating {
            Button {
                model.recenterRequested = true
            } label: {
                VehicleZoomIcon(
                    size: barButtonHeight * 0.5, symbol: model.vehicleShape.artName(.side)
                )
                .frame(maxWidth: wide ? .infinity : barButtonHeight)
                .frame(minWidth: barButtonHeight, minHeight: barButtonHeight, maxHeight: barButtonHeight)
                .background(Theme.fill(0.06))
                .clipShape(RoundedRectangle(cornerRadius: GoldenLive.gap(12), style: .continuous))
            }
            .buttonStyle(.plain)
            .help("Zoom back to the vehicle")
            .accessibilityLabel("Zoom back to the vehicle")
        }
    }

    /// Towing: a truck pulling a box trailer, the kind you rent to move.
    private var towingButton: some View { towingButton(wide: false) }

    private func towingButton(wide: Bool) -> some View {
        Button {
            if !model.showTowingCard { setAsideStopCard() }
            model.showTowingCard.toggle()
            if model.showTowingCard { openMenu = nil }  // one card at a time
        } label: {
            // Lit while its card is open, like the radio, and while towing is on.
            let lit = model.towingActive || model.showTowingCard
            TowingIcon(size: barButtonHeight * 0.36)
                .frame(maxWidth: wide ? .infinity : barButtonHeight)
                .frame(minWidth: barButtonHeight, minHeight: barButtonHeight, maxHeight: barButtonHeight)
                .background(lit ? Color.brown : Theme.fill(0.06))
                .foregroundStyle(lit ? .white : .primary)
                .clipShape(RoundedRectangle(cornerRadius: GoldenLive.gap(12), style: .continuous))
        }
        .buttonStyle(.plain)
        .help("Towing: check your weights against your vehicle's limits")
        .accessibilityLabel("Towing")
    }

    private var radioButton: some View { radioButton(wide: false) }

    private func radioButton(wide: Bool) -> some View {
        Button {
            // Show/hide only — the card is the radio's home and its stop
            // buttons end playback; hiding the card never cuts the audio.
            showRadio.toggle()
        } label: {
            Image(systemName: "radio.fill")
                .scaledFont(size: 15, weight: .semibold)
                .frame(maxWidth: wide ? .infinity : barButtonHeight)
                .frame(minWidth: barButtonHeight, minHeight: barButtonHeight, maxHeight: barButtonHeight)
                .background(showRadio ? Color.brown : Theme.fill(0.06))
                .foregroundStyle(showRadio ? .white : .primary)
                .clipShape(RoundedRectangle(cornerRadius: GoldenLive.gap(12), style: .continuous))
        }
        .buttonStyle(.plain)
        .help(model.truckerUI ? "Trucker radio" : "Radio")
    }

    private var endButton: some View {
        Button("End") { model.endNavigation() }
            .buttonStyle(PillCTAStyle())
            .frame(width: golden.points(74), height: barButtonHeight)
    }

    /// The stop buttons, every one as wide as the widest ("Parking" no
    /// longer wider than "Rest") and as tall as the controls above.
    private func poiButtonRow(iconOnly: Bool) -> some View {
        loadingLikelyAhead(
            EqualWidthHStack(spacing: GoldenLive.gap(6)) {
                ForEach(barKinds) { kind in
                    poiButton(kind, iconOnly: iconOnly)
                }
            })
    }

    private var barKinds: [POIService.Kind] {
        model.truckerUI ? POIService.Kind.truckerKinds : POIService.Kind.standardKinds
    }

    /// Every button of the bar but the music keys and End, in even rows
    /// that fill the bar's width (a screen held upright).
    private var buttonGrid: some View {
        loadingLikelyAhead(
            BalancedRowsLayout(minItemWidth: barButtonHeight, spacing: GoldenLive.gap(6)) {
                ForEach(barKinds) { kind in
                    poiButton(kind, iconOnly: true)
                }
                radioButton(wide: true)
                towingButton(wide: true)
                recenterButton(wide: true)
            }
            // Measured with no width on offer it asks for none, so the bar
            // takes the screen's width and the rows share it.
            .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity))
    }

    @ViewBuilder
    private func poiButton(_ kind: POIService.Kind, iconOnly: Bool) -> some View {
        Group {
            Group {
                let selected = model.poi.activeKind == kind
                Button {
                    // The lit button is its stop list's own icon: pressed
                    // while the list is tucked away it brings the list back;
                    // pressed again it clears the search.
                    let reopening = selected && model.collapsedPanels.contains("stops")
                    model.collapsedPanels.remove("stops")
                    guard !reopening else { return }
                    Task {
                        if model.poi.activeKind == kind {
                            model.poi.clearResults()
                        } else {
                            model.poi.noteButtonPress(kind)
                            await model.poi.request(kind, aheadOf: model.effectivePosition)
                        }
                    }
                } label: {
                    // Wording above, icon at the bottom; the outer
                    // ViewThatFits swaps in the icon-only variant when the
                    // labeled row can't fit the window.
                    Group {
                        if iconOnly {
                            icon(for: kind)
                        } else {
                            VStack(spacing: GoldenLive.gap(3)) {
                                Text(kind.rawValue)
                                    .scaledFont(size: 10, weight: .bold)
                                    .lineLimit(1)
                                    .fixedSize()
                                icon(for: kind)
                            }
                        }
                    }
                    // The icon-only variant loses its text — VoiceOver
                    // must not lose the button's name with it.
                    .accessibilityLabel("Find \(kind.rawValue)")
                    .goldenPadding(.horizontal, 8)
                    .goldenPadding(.vertical, 5)
                    .frame(maxWidth: .infinity, minHeight: barButtonHeight)
                    .background(selected ? Theme.cta : Theme.fill(0.06))
                    // The pressed-in chip is the CTA fill, so its contents
                    // take the CTA's ink — which inverts at dusk along with
                    // the fill. A fixed light gray here is white-on-white
                    // after dark and black-on-black before it.
                    .foregroundStyle(selected ? Theme.onCTA : Color.primary)
                    .clipShape(RoundedRectangle(cornerRadius: GoldenLive.gap(12), style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// The list this driver opens most starts loading before its button
    /// is pressed (owner, 2026-11-15): when the drive starts, each time a
    /// list closes, and every four minutes while none is open, so the
    /// answer kept is for where the vehicle is now.
    private func loadingLikelyAhead<Row: View>(_ row: Row) -> some View {
        row.task(id: model.poi.activeKind == nil) {
            while model.poi.activeKind == nil, !Task.isCancelled {
                model.poi.loadLikelyAhead(of: model.effectivePosition)
                try? await Task.sleep(for: .seconds(240))
            }
        }
    }

    /// LAST CHANCE: only a few stations selling this vehicle's fuel are
    /// still reachable on what's in the tank (FuelWarning). Blinks red, and
    /// the same advice was spoken aloud — one tap adds the cheapest
    /// reachable stop to the route.
    private func lastChanceFuelBanner(_ text: String) -> some View {
        HStack(spacing: GoldenLive.gap(8)) {
            Image(systemName: "fuelpump.exclamationmark.fill")
                .scaledFont(size: 20, weight: .bold)
            Text(text)
                .scaledFont(size: 15, weight: .bold)
                .lineLimit(2)
            Spacer(minLength: 4)
            if model.fuelWarningStation != nil {
                Button("Add stop") {
                    Task { await model.addRecommendedFuelStop() }
                }
                .scaledFont(size: 15, weight: .heavy)
                .buttonStyle(.plain)
                .goldenPadding(.horizontal, 12)
                .goldenFrame(minHeight: Theme.tapMinimum)
                .background(Color.white)
                .foregroundStyle(Theme.riskRed)
                .clipShape(Capsule())
            }
            Button {
                model.dismissFuelWarning()
            } label: {
                CloseGlyph(tint: .white)
                    .opacity(0.8)
            }
            .buttonStyle(.plain)
        }
        .goldenPadding(.horizontal, 12)
        .goldenPadding(.vertical, 8)
        .frame(maxWidth: isCompact ? .infinity : golden.cardMax)
        .background(Theme.riskRed.opacity(fuelPulse ? 0.95 : 0.6))
        .foregroundStyle(.white)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .shadow(color: Theme.cardShadow, radius: 10, y: 4)
        // Reduce Motion holds it at its strong red, like the escalation card.
        .animation(
            reduceMotion
                ? nil
                : .easeInOut(duration: 0.55).repeatForever(autoreverses: true),
            value: fuelPulse
        )
        .onAppear { fuelPulse = true }
        .onDisappear { fuelPulse = false }
    }

    /// Range is getting tight — plan a fuel stop now (vehicle range model).
    /// A fixed enforcement camera coming up. Quiet by design — it states
    /// the distance and gets out of the way, with no button to press,
    /// because the only useful response is to slow down.
    private func cameraChip(_ note: String) -> some View {
        HStack(spacing: GoldenLive.gap(6)) {
            Image(systemName: "camera.fill")
                .scaledFont(size: 15, weight: .bold)
            Text(note)
                .scaledFont(size: 15, weight: .bold)
                .lineLimit(1)
        }
        .goldenPadding(.horizontal, 12)
        .goldenPadding(.vertical, 8)
        .background(Color.black.opacity(0.85))
        .foregroundStyle(Theme.onDark)
        .clipShape(Capsule())
        .overlay(Capsule().stroke(Theme.riskYellow, lineWidth: 1.5))
        .shadow(color: Theme.cardShadow, radius: 8, y: 3)
        .transition(.opacity)
        .animation(.easeInOut(duration: 0.25), value: note)
    }

    private func fuelRecommendationChip(_ note: String) -> some View {
        HStack(spacing: GoldenLive.gap(8)) {
            Image(systemName: "fuelpump.exclamationmark.fill").scaledFont(size: 15, weight: .bold)
            Text(note)
                .scaledFont(size: 15, weight: .bold)
            Button("Find fuel") {
                model.collapsedPanels.remove("stops")
                Task { await model.poi.request(.gas, aheadOf: model.effectivePosition) }
            }
            .scaledFont(size: 15, weight: .heavy)
            .buttonStyle(.plain)
            .goldenPadding(.horizontal, 12)
            .goldenFrame(minHeight: 32)
            .background(Color.white)
            .foregroundStyle(.orange)
            .clipShape(Capsule())
            Button {
                model.dismissFuelRecommendation()
            } label: {
                CloseGlyph(tint: .white)
                    .opacity(0.8)
            }
            .buttonStyle(.plain)
        }
        .goldenPadding(.horizontal, 12)
        .goldenPadding(.vertical, 8)
        .background(Color.orange.opacity(0.92))
        .foregroundStyle(.white)
        .clipShape(Capsule())
        .shadow(color: Theme.cardShadow, radius: 8, y: 3)
    }

    /// Straight-line miles from the vehicle to the station the picker is
    /// showing — nil when neither is placeable.
    private var nearestStationMiles: Double? {
        guard let pos = model.effectivePosition,
            let channel = model.radio.channels.first(where: { $0.id == radioChannelID }),
            let p = TruckerRadio.position(of: channel)
        else { return nil }
        return POIRanking.meters(p.coordinate, pos) / 1609.344
    }

    /// Point the picker at the closest available station.
    ///
    /// While a station from its list is playing the picker must name the
    /// station actually on the air — auto-tune moves that as the drive
    /// crosses into the next coverage area, and a picker left on the old
    /// name would be a lie. An AM/FM stream isn't in the list (naming it
    /// left the picker blank), so then, as while nothing is playing, it
    /// simply tracks the nearest transmitter, so the default is right for
    /// wherever the vehicle IS, not for wherever it was when the card first
    /// opened.
    private func preselectNearestStation() {
        if let playing = model.radio.playingChannelID,
            model.radio.channels.contains(where: { $0.id == playing })
        {
            radioChannelID = playing
            return
        }
        if let pos = model.effectivePosition,
            let nearest = model.radio.nearestChannel(to: pos)
        {
            radioChannelID = nearest.channel.id
        } else if let nearest = model.radio.nearestChannel(stateCode: model.currentStateCode) {
            radioChannelID = nearest.id
        }
    }

    /// The driver chose a station in the picker. While a station from its
    /// list is on the air the picker names it, so the new pick is tuned at
    /// once instead of the name and the sound parting ways.
    private func pickStation(_ id: String) {
        radioChannelID = id
        guard let playing = model.radio.playingChannelID, playing != id,
            model.radio.channels.contains(where: { $0.id == playing }),
            let channel = model.radio.channels.first(where: { $0.id == id })
        else { return }
        playStation(channel)
    }

    /// Back or forward one weather relay from the one on the air, in the
    /// picker's order (wrapping), pinned as a hand pick.
    private func stepWeatherRadio(by delta: Int) {
        let channels = model.radio.channels
        guard !channels.isEmpty else { return }
        let at = channels.firstIndex { $0.id == (model.radio.playingChannelID ?? radioChannelID) } ?? 0
        playStation(channels[(at + delta + channels.count) % channels.count])
    }

    /// Play a station from the card. One chosen over the nearest transmitter
    /// is pinned, or auto-tune would move it back on the next fix.
    private func playStation(_ channel: TruckerRadio.Channel) {
        radioHabits.used(.emergency)
        radioChannelID = channel.id
        model.radio.play(
            channel,
            pinned: RadioTuning.isHandPick(
                channel.id, nearestID: model.nearestStationID))
    }

    /// Radio: everything FLOWS can play or point to, in the owner's order
    /// (2026-10-01) — AM/FM stations first, then the streaming services that
    /// work inside FLOWS (in the same row format), the police and fire
    /// scanner, the emergency weather radio, and last the guide for tuning a
    /// car's own radio. Trucker radio in trucker mode, emergency radio for
    /// everyone else — same card. (The HUD's shared card region scrolls it
    /// when the window is short.)
    private var radioCard: some View {
        // Most used type first (owner, 2026-11-14), as it stood at opening.
        let bands = RadioHabits.bandOrder(
            uses: radioHabitsAtOpen.bandUses, last: radioHabitsAtOpen.bandLast)
        return VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
            HStack {
                Label(
                    model.truckerUI ? "Trucker radio" : "Radio",
                    systemImage: "radio.fill"
                )
                .scaledFont(size: 15, weight: .bold)
                Spacer()
                // X = minimize back into the bar's radio button — playback
                // keeps going; the stop buttons in the card end it.
                Button {
                    showRadio = false
                } label: {
                    CloseGlyph().foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close the radio")
                .help("Tuck the radio card away")
            }
            // ONE list for the whole card (owner, 2026-11-14): roll past the
            // last row of one radio type and the next type comes up. The title
            // stays put above it, and the list is as tall as the room between
            // the directions window and the drive bar allows.
            ScrollWhenTight(
                maxHeight: cardRoom.map { max($0 - 96, 120) } ?? .infinity,
                showsBar: true,
                // A row cut at the foot fades out, like every other list.
                fadesFoot: true
            ) {
                // The card opens on its first type. A radio type further down
                // is built when the list is rolled to it (W13): building all
                // four at the tap held the card back for more than a second.
                LazyVStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
                    radioBandSection(bands[0])
                    ForEach(bands.dropFirst()) { band in
                        VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
                            radioBandRule
                            radioBandSection(band)
                        }
                    }
                }
                // Clear of the scroll bar down the right edge.
                .goldenPadding(.trailing, 4)
            }
        }
        .floatingCard()
        .frame(maxWidth: isCompact ? .infinity : golden.cardMax)
        .onAppear { radioHabitsAtOpen = radioHabits.stored }
    }

    /// The line between two radio types: thicker than a row's (owner,
    /// 2026-11-14).
    private var radioBandRule: some View {
        Rectangle()
            .fill(Theme.fill(0.28))
            .goldenFrame(height: 3)
            .clipShape(Capsule())
            .goldenPadding(.vertical, 2)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func radioBandSection(_ band: RadioHabits.Band) -> some View {
        switch band {
        case .amfm: amfmSection
        case .streaming: streamingSection
        case .scanner: scannerSection
        case .emergency: emergencyRadioSection
        }
    }

    /// A section's name, in the same weight everywhere on the card.
    private func radioSectionTitle(_ title: String) -> some View {
        Text(title).scaledFont(size: 14, weight: .bold)
    }

    /// One row in the card's station format: a name, a line under it, and the
    /// row's controls at the end — shared by every section so they read as
    /// one list.
    private func stationRow(
        _ name: String, detail: String?, playing: Bool = false,
        symbol: String = "play.fill",
        play: @escaping () -> Void,
        pause: @escaping () -> Void = {},
        back: (() -> Void)? = nil,
        forward: (() -> Void)? = nil
    ) -> some View {
        HStack(alignment: .center, spacing: GoldenLive.gap(6)) {
            VStack(alignment: .leading, spacing: 0) {
                Text(name)
                    .scaledFont(size: 14, weight: .semibold)
                    .lineLimit(1)
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 6)
            rowTransport(
                playing: playing, name: name, symbol: symbol,
                play: play, pause: pause, back: back, forward: forward)
        }
        // Clear of a list's scroll bar, which runs down the right edge
        // (owner, 2026-10-01: the play buttons sat under it).
        .goldenPadding(.trailing, 12)
    }

    /// A row's controls, the same in every section: a wide play button when
    /// the row isn't playing; back, pause and forward while it is — back and
    /// forward walk the section's list (owner, 2026-10-01: wider, easier to
    /// press, with back and forward either side).
    private func rowTransport(
        playing: Bool, name: String, symbol: String,
        play: @escaping () -> Void, pause: @escaping () -> Void,
        back: (() -> Void)?, forward: (() -> Void)?
    ) -> some View {
        HStack(spacing: GoldenLive.gap(6)) {
            if playing, let back {
                transportButton("backward.fill", label: "Previous", action: back)
            }
            Button(action: playing ? pause : play) {
                Image(systemName: playing ? "pause.fill" : symbol)
                    .scaledFont(size: 15, weight: .bold)
                    .goldenFrame(width: 58, height: 34)
                    .background(playing ? Theme.cta : Color.brown)
                    .foregroundStyle(playing ? Theme.onCTA : Color.white)
                    .clipShape(Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playing ? "Pause \(name)" : "Play \(name)")
            if playing, let forward {
                transportButton("forward.fill", label: "Next", action: forward)
            }
        }
    }

    private func transportButton(
        _ symbol: String, label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .scaledFont(size: 12, weight: .bold)
                .goldenFrame(width: 34, height: 34)
                .background(Theme.fill(0.08))
                .clipShape(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// One chip in a section's row of kinds, the same in every section.
    private func radioChip(
        _ title: String, symbol: String, on: Bool, label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .scaledFont(size: 12, weight: .semibold)
                .lineLimit(1)
                .goldenPadding(.horizontal, 9)
                .goldenPadding(.vertical, 5)
                .background(on ? Theme.cta : Theme.fill(0.06))
                .foregroundStyle(on ? Theme.onCTA : Color.primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// A section's search line, the same in every section: the field, a
    /// "Near me" when the section has one, and a mic.
    private func radioSearchLine(
        _ prompt: String, text: Binding<String>, focus: RadioSearch,
        nearMe: (() -> Void)?, listening: Bool,
        micLabel: String, onSubmit: @escaping () -> Void,
        onMic: @escaping () -> Void
    ) -> some View {
        // The blue mic leads, and the box has a bright outline (owner,
        // 2026-11-14): white on the dark card, dark on the light one, where a
        // white line would not show.
        let outline =
            colorScheme == .dark ? Color.white.opacity(0.92) : Color.primary.opacity(0.6)
        return HStack(spacing: GoldenLive.gap(6)) {
            Button(action: onMic) {
                Image(systemName: listening ? "waveform" : "mic.fill")
                    .scaledFont(size: 14, weight: .semibold)
                    .goldenFrame(width: 22, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.blue)
            .accessibilityLabel(listening ? "Listening" : micLabel)
            TextField(prompt, text: text)
                .textFieldStyle(.plain)
                .focused($radioSearchFocus, equals: focus)
                .scaledFont(.caption)
                .onSubmit(onSubmit)
                .goldenPadding(.horizontal, 8)
                .goldenPadding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: GoldenLive.gap(7)).fill(Theme.fill(0.06)))
                .overlay(RoundedRectangle(cornerRadius: GoldenLive.gap(7)).strokeBorder(outline, lineWidth: 1.5))
            if let nearMe {
                Button("Near me", action: nearMe)
                    .buttonStyle(.plain)
                    .scaledFont(.caption, weight: .bold)
                    .foregroundStyle(.blue)
            }
        }
    }

    /// AM/FM: the community radio-browser.info directory, searched by the
    /// state the vehicle is in (or any word). Streams are https internet
    /// relays and play through the same player as the weather radio.
    private var amfmSection: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
            radioSectionTitle("AM/FM stations")
                .onAppear {
                    guard model.radioBrowser.stations.isEmpty else { return }
                    let code = model.currentStateCode
                    Task {
                        await model.radioBrowser.searchNearby(
                            near: model.effectivePosition, stateCode: code)
                    }
                }
            // Pick a KIND and it plays. Nobody knows the call letters in a
            // town they're passing through, and picking a genre that then
            // sits there waiting for a second tap is a step for nothing —
            // so choosing one tunes its nearest station straight away and
            // loads the rest as the queue. The player arrows then walk that
            // list, wrapping from the last back to the first.
            SideFadeRow {
                HStack(spacing: GoldenLive.gap(6)) {
                    // A to Z, then the kind picked most on the left (owner,
                    // 2026-11-14).
                    ForEach(
                        RadioHabits.chipOrder(
                            BroadcastRadio.Kind.allCases, title: \.title,
                            uses: { radioHabitsAtOpen.stationKinds[$0.rawValue] ?? 0 })
                    ) { kind in
                        radioChip(
                            kind.title, symbol: kind.symbol, on: radioGenre == kind,
                            label: "Play \(kind.title) radio"
                        ) {
                            radioHabits.usedStationKind(kind.rawValue)
                            playGenre(kind)
                        }
                    }
                }
            }
            // Spoken station pick: "weather radio", "KMFA", "bluegrass".
            radioSearchLine(
                "Search by name or genre", text: $stationSearch, focus: .station,
                nearMe: {
                    stationSearch = ""
                    radioGenre = nil
                    let code = model.currentStateCode
                    Task {
                        await model.radioBrowser.searchNearby(
                            near: model.effectivePosition, stateCode: code)
                    }
                },
                listening: radioMicListening,
                micLabel: "Say a station or genre",
                onSubmit: {
                    let query = stationSearch
                    radioGenre = nil
                    Task { await model.radioBrowser.search(text: query) }
                },
                onMic: {
                    guard !radioMicListening else { return }
                    radioMicListening = true
                    VoiceReply.shared.listenForDictation { transcript in
                        radioMicListening = false
                        guard let transcript else { return }
                        stationSearch = transcript
                        model.playRadioAsk(transcript)
                    }
                })
            if let note = model.radioBrowser.status {
                Text(note).scaledFont(.caption).foregroundStyle(.secondary)
            }
            // The stations are rows of the card's one list (owner,
            // 2026-11-14): past the last of them the next radio type comes
            // up, with no second list to get stuck in.
            // The top rows show and the rest roll inside their own small
            // window (owner, 2026-11-16), so the next radio type and the
            // road stay in view.
            // Only the rows in view are built when the card opens; the rest
            // are built as they are rolled to, so the card opens at once.
            let stations = Array(model.radioBrowser.stations.prefix(30))
            let inView = min(radioTopRows, stations.count)
            ScrollWhenTight(topRows: radioTopRows) {
                VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
                    ForEach(Array(stations.prefix(inView).enumerated()), id: \.element.id) {
                        index, station in
                        amfmStationRow(station).topRow(index)
                    }
                    if stations.count > inView {
                        LazyVStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
                            ForEach(stations.dropFirst(inView), id: \.id) { station in
                                amfmStationRow(station)
                            }
                        }
                    }
                }
            }
        }
    }

    /// Rows a radio type shows before it rolls: three on a phone, more
    /// where the screen has room for the card and the road together.
    private var radioTopRows: Int { StopPicks.rowsInView(screen: golden.size) }

    /// The service the streaming chips and search play on: the picked one
    /// when it plays here, else Apple Music.
    private var streamingTarget: MusicProvider {
        let picked = model.musicProvider
        return MusicProvider.streamingInFLOWS.contains(picked)
            && picked.controllable(onMac: Self.onMac, spotifyLinked: spotify.linked)
            ? picked : .appleMusic
    }

    /// A genre or a search, played on the streaming service — the same ask
    /// Siri and the mini player's mic make.
    private func playStreaming(_ term: String) {
        let term = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        let target = streamingTarget
        radioHabits.used(.streaming)
        // Picked without a play/pause of its own — the ask
        // itself starts the music.
        if model.musicProvider != target { model.musicProvider = target }
        model.playMusicAsk(term)
    }

    /// The streaming services that play INSIDE FLOWS, laid out like AM/FM
    /// (owner, 2026-10-01): kinds to play, a search with a mic, then the
    /// services. Apple Music, and Spotify where it can be driven from here (a
    /// Mac, or an iPhone with a Spotify token); no other service lets an app
    /// control it, so the rest are not listed as if they played here.
    private var streamingSection: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
            radioSectionTitle("Streaming — \(streamingTarget.displayName)")
            #if os(iOS)
                // Apple Music was refused for FLOWS: play does nothing until it
                // is turned on, so say that and give the one tap that fixes it.
                if music.appleMusicRefused,
                    let settings = URL(string: UIApplication.openSettingsURLString)
                {
                    Text("Apple Music is turned off for FLOWS, so play can't start it.")
                        .scaledFont(.caption, weight: .semibold)
                        .fixedSize(horizontal: false, vertical: true)
                    Link(destination: settings) {
                        Text("Open Settings")
                            .scaledFont(.caption, weight: .bold)
                            .frame(maxWidth: .infinity)
                            .goldenFrame(minHeight: Theme.tapMinimum)
                            .background(Theme.cta)
                            .foregroundStyle(Theme.onCTA)
                            .clipShape(Capsule())
                    }
                }
            #endif
            SideFadeRow {
                HStack(spacing: GoldenLive.gap(6)) {
                    // Always first (owner, 2026-11-14): opens the streaming
                    // app; the playlist started there comes back as a button.
                    radioChip(
                        "Add", symbol: "plus", on: model.playlistAdd != nil,
                        label: "Add a playlist from \(streamingTarget.displayName)"
                    ) { model.beginPlaylistAdd(on: streamingTarget) }
                    ForEach(streamChips) { chip in
                        radioChip(
                            chip.title, symbol: chip.symbol,
                            on: chip.kind.map { streamGenre == $0 } ?? (streamPlaylistID == chip.id),
                            label: "Play \(chip.spoken)"
                        ) {
                            if let kind = chip.kind {
                                streamGenre = kind
                                streamPlaylistID = nil
                                model.playStreamKind(kind, on: streamingTarget)
                            } else if let list = chip.list {
                                streamGenre = nil
                                streamPlaylistID = chip.id
                                model.playCustomPlaylist(list)
                            }
                        }
                    }
                }
            }
            if let note = model.playlistAddNote {
                Text(note).scaledFont(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            radioSearchLine(
                "Search a song, artist or album", text: $streamSearch,
                focus: .streaming, nearMe: nil,
                listening: musicMicListening,
                micLabel: "Say a song, artist or album",
                onSubmit: {
                    streamGenre = nil
                    playStreaming(streamSearch)
                },
                onMic: {
                    guard !musicMicListening else { return }
                    musicMicListening = true
                    VoiceReply.shared.listenForDictation { transcript in
                        musicMicListening = false
                        guard let transcript else { return }
                        streamSearch = transcript
                        streamGenre = nil
                        playStreaming(transcript)
                    }
                })
            ForEach(MusicProvider.streamingInFLOWS, id: \.self) { provider in
                let works = provider.controllable(
                    onMac: Self.onMac,
                    spotifyLinked: spotify.linked)
                let playing = model.musicProvider == provider && music.isPlaying && works
                stationRow(
                    provider.displayName,
                    detail: works
                        ? "Plays right here in FLOWS"
                        : "Add a Spotify token (⚙ Settings → Keys for "
                            + "extra info) to play it here",
                    playing: playing,
                    symbol: works ? "play.fill" : "arrow.up.forward.app",
                    play: {
                        if model.musicProvider == provider, works {
                            radioHabits.used(.streaming)
                            MusicController.shared.playPause()
                        } else if works {
                            // The other service: it is started first, and
                            // only once it is really playing do the marks and
                            // the title move (owner, 2026-11-14). Until then
                            // the one on the air keeps its playing mark.
                            Task { await model.switchMusicProvider(to: provider) }
                        } else {
                            // It cannot play here: open its own app and
                            // leave everything on the card as it is.
                            provider.openApp()
                        }
                    },
                    pause: { MusicController.shared.playPause() },
                    back: { MusicController.shared.back() },
                    forward: { MusicController.shared.skip() })
            }
            if let note = model.musicSwitchNote {
                Text(note).scaledFont(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        // Back from the streaming app after "+ Add": keep what plays there.
        .onReceive(NotificationCenter.default.publisher(for: Self.appCameForward)) { _ in
            Task { await model.finishPlaylistAdd() }
        }
    }

    /// The system's word that FLOWS is in front again.
    private static var appCameForward: Notification.Name {
        #if os(macOS)
            NSApplication.didBecomeActiveNotification
        #else
            UIApplication.didBecomeActiveNotification
        #endif
    }

    /// One button in the streaming row: a kind of music, or one of the
    /// driver's own playlists.
    private struct StreamChip: Identifiable {
        let id: String
        let title: String
        let symbol: String
        /// What a screen reader says after "Play".
        let spoken: String
        let kind: BroadcastRadio.Kind?
        let list: RadioHabits.Playlist?
    }

    /// The streaming row after "+ Add": the same kinds as AM/FM and the
    /// driver's own playlists (a CD, the first ten letters of the name), A to
    /// Z, then the one picked most on the left (owner, 2026-11-14).
    private var streamChips: [StreamChip] {
        let service = streamingTarget.displayName
        let kinds = BroadcastRadio.Kind.allCases.map {
            StreamChip(
                id: "kind." + $0.rawValue, title: $0.title, symbol: $0.symbol,
                spoken: "\($0.title) on \(service)", kind: $0, list: nil)
        }
        let lists = radioHabits.stored.playlists.map {
            StreamChip(
                id: "list." + $0.id, title: $0.chipTitle, symbol: "opticaldisc.fill",
                spoken: "your playlist \($0.name)", kind: nil, list: $0)
        }
        let atOpen = radioHabitsAtOpen
        return RadioHabits.chipOrder(kinds + lists, title: \.title) { chip in
            if let kind = chip.kind { return atOpen.streamKinds[kind.rawValue] ?? 0 }
            return atOpen.playlists.first { $0.id == chip.list?.id }?.uses ?? 0
        }
    }

    /// Whether this is the Mac (Spotify answers to the Mac app directly).
    private static var onMac: Bool {
        #if os(macOS)
            true
        #else
            false
        #endif
    }

    /// The city 911 lists the scanner card offers, nearest first, narrowed
    /// by the search.
    private var scannerFeeds: [OpenDispatch.Feed] {
        // The Police, Fire and Medical buttons also narrow this list (owner,
        // 2026-11-14: they looked as if they did nothing). A list is kept
        // while a button for one of its call kinds is on.
        let groups = model.scannerGroups
        let all = OpenDispatch.byDistance(from: model.effectivePosition).filter { feed in
            let what = feed.what.lowercased()
            let police = what.contains("police")
            let fire = what.contains("fire")
            let medical = what.contains("medical")
            guard police || fire || medical else { return true }
            return (police && groups.contains(.police)) || (fire && groups.contains(.fire))
                || (medical && groups.contains(.medical))
        }
        let q = scannerSearch.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return all }
        return all.filter { $0.city.lowercased().contains(q) || $0.what.lowercased().contains(q) }
    }

    /// The city list being read right now, if any.
    private var scannerPlayingID: String? {
        guard model.scanner.enabled else { return nil }
        return model.openDispatch.watchedFeedID
            ?? model.openDispatch.activeFeeds.first?.id
    }

    /// Read one city's list (and switch the calls on).
    private func watchScannerFeed(_ feed: OpenDispatch.Feed) {
        radioHabits.used(.scanner)
        model.openDispatch.watchedFeedID = feed.id
        if !model.scanner.enabled { model.scanner.enabled = true }
    }

    /// Scanner: police, fire and EMS, laid out like AM/FM (owner,
    /// 2026-10-01). The chips pick which calls show on the map; the list is
    /// the cities that publish their 911 calls as free public data, nearest
    /// first — play reads one, pins its calls and says a threat near you out
    /// loud. Broadcastify's own player is offered below: its terms let no app
    /// play or transcribe its streams without a licence.
    private var scannerSection: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
            radioSectionTitle("Scanner — police, fire, EMS")
            HStack(spacing: GoldenLive.gap(6)) {
                ForEach(AppModel.ScannerGroup.allCases) { group in
                    let on = model.scannerGroups.contains(group)
                    radioChip(
                        group.rawValue, symbol: group.symbol, on: on,
                        label: on
                            ? "Hide \(group.rawValue) calls"
                            : "Show \(group.rawValue) calls"
                    ) {
                        if on { model.scannerGroups.remove(group) } else { model.scannerGroups.insert(group) }
                        if !model.scanner.enabled { model.scanner.enabled = true }
                    }
                }
            }
            radioSearchLine(
                "Search a city", text: $scannerSearch, focus: .scanner,
                nearMe: {
                    scannerSearch = ""
                    model.openDispatch.watchedFeedID = nil
                    if !model.scanner.enabled { model.scanner.enabled = true }
                },
                listening: scannerMicListening, micLabel: "Say a city",
                onSubmit: {},
                onMic: {
                    guard !scannerMicListening else { return }
                    scannerMicListening = true
                    VoiceReply.shared.listenForDictation { transcript in
                        scannerMicListening = false
                        guard let transcript else { return }
                        scannerSearch = transcript
                        if let feed = scannerFeeds.first { watchScannerFeed(feed) }
                    }
                })
            let feeds = scannerFeeds
            ScrollWhenTight(topRows: radioTopRows) {
                VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
                    ForEach(feeds) { feed in
                        let playing = scannerPlayingID == feed.id
                        let index = feeds.firstIndex { $0.id == feed.id } ?? 0
                        stationRow(
                            "\(feed.city) — \(feed.what)",
                            detail: "City 911 list, \(feed.delay)",
                            playing: playing,
                            play: { watchScannerFeed(feed) },
                            pause: {
                                model.openDispatch.watchedFeedID = nil
                                model.scanner.enabled = false
                            },
                            back: { watchScannerFeed(feeds[(index - 1 + feeds.count) % feeds.count]) },
                            forward: { watchScannerFeed(feeds[(index + 1) % feeds.count]) }
                        )
                        .topRow(index)
                    }
                }
            }
            if let status = model.openDispatch.status, model.scanner.enabled {
                Text(status).scaledFont(.caption).foregroundStyle(.secondary)
            }
            stationRow(
                "Live scanner audio near you",
                detail: "Broadcastify's own player, at the feeds closest to you",
                symbol: "arrow.up.forward.app",
                play: { openURL(ScannerLinks.broadcastifyNearMe) })
            if let code = model.currentStateCode,
                let stateURL = ScannerLinks.stateFeedsURL(stateCode: code)
            {
                stationRow(
                    "Every \(code) scanner feed",
                    detail: "Pick your county on Broadcastify",
                    symbol: "list.bullet",
                    play: { openURL(stateURL) })
            }
            stationRow(
                "Recordings (a few minutes behind)",
                detail: "OpenMHz, a volunteer archive of dispatch radio",
                symbol: "clock.arrow.circlepath",
                play: { openURL(ScannerLinks.openMHz) })
            Text(
                "Scanner listening rules differ by state — where it isn't "
                    + "allowed while driving, listen only when parked."
            )
            .scaledFont(.caption)
            .foregroundStyle(.secondary)
        }
    }

    /// Emergency radio (owner, 2026-11-14): the weather radio, then a play
    /// button for each weather relay near the driver by GPS, then the road
    /// alert channels: a play button where one streams, and the dial
    /// position to tune by hand on the car's own radio where none does.
    private var emergencyRadioSection: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(6)) {
            weatherRadioSection
            // Stations with a play button come first; the ones to tune by
            // hand on the car's own radio sit under them (owner, 2026-11-16).
            let relays = nearbyRelays
            ScrollWhenTight(topRows: radioTopRows) {
                VStack(alignment: .leading, spacing: GoldenLive.gap(6)) {
                    ForEach(Array(relays.enumerated()), id: \.element.channel.id) { index, near in
                        let playing =
                            model.radio.playingChannelID == near.channel.id && !model.radio.isPaused
                        stationRow(
                            near.channel.name,
                            detail: "Weather radio, \((near.meters / 1609.344).fixed(0)) mi away",
                            playing: playing,
                            play: { playStation(near.channel) },
                            pause: { model.radio.stop() }
                        )
                        .topRow(index)
                    }
                    onDeviceRows(from: relays.count)
                    // The station that speaks for where the driver is (D7): NOAA's
                    // own transmitter by GPS, to tune by hand on a weather-band radio.
                    ForEach(weatherDialRows, id: \.transmitter.callSign) { near in
                        let miles = (near.meters / 1609.344).fixed(0)
                        let far = near.meters > WeatherTransmitters.usualReachMeters
                        tuneByHandRow(
                            "Weather band \(near.transmitter.megahertz) MHz",
                            detail: "\(near.transmitter.site), \(near.transmitter.state) "
                                + "(\(near.transmitter.callSign)), \(miles) mi away"
                                + (far ? ". May be too far to hear." : ""))
                    }
                }
            }
        }
    }

    /// NOAA's transmitters at the driver's position, with their dial numbers.
    private var weatherDialRows: [(transmitter: WeatherTransmitters.Transmitter, meters: Double)] {
        guard let pos = model.effectivePosition else { return [] }
        return WeatherTransmitters.near(pos)
    }

    /// The weather relays nearest the driver, after the one the picker row
    /// above already shows.
    private var nearbyRelays: [(channel: TruckerRadio.Channel, meters: Double)] {
        guard let pos = model.effectivePosition else { return [] }
        return model.radio.nearestChannels(to: pos, count: 4)
            .filter { $0.channel.id != radioChannelID }
            .prefix(3).map { $0 }
    }

    /// A channel with no stream: what to tune on the car's own radio.
    private func tuneByHandRow(_ name: String, detail: String) -> some View {
        HStack(alignment: .center, spacing: GoldenLive.gap(6)) {
            VStack(alignment: .leading, spacing: 0) {
                Text(name)
                    .scaledFont(size: 14, weight: .semibold)
                    .lineLimit(1)
                Text(detail)
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 6)
            Label("Car radio", systemImage: "dial.medium")
                .scaledFont(.caption, weight: .semibold)
                .foregroundStyle(.secondary)
        }
        .goldenPadding(.trailing, 12)
        .accessibilityElement(children: .combine)
    }

    /// Whether the weather radio itself is on the air — not any station:
    /// with an AM/FM station playing, its button showed Stop too.
    private var weatherRadioPlaying: Bool {
        // Paused is not on the air: the row kept its pause button, and the
        // first press stopped a silent radio instead of starting it.
        guard !model.radio.isPaused,
            let playing = model.radio.playingChannelID
        else { return false }
        return model.radio.channels.contains { $0.id == playing }
    }

    /// NOAA Weather Radio: ONE dynamically-tuned relay — defaults to the
    /// transmitter closest to the GPS position and auto-switches as you
    /// drive (20% hysteresis). The picker stays for manual override.
    private var weatherRadioSection: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(6)) {
            radioSectionTitle("Emergency radio")
            HStack(spacing: GoldenLive.gap(8)) {
                // A Menu builds its 67 rows only when it is tapped (W13); the
                // Picker built them all when the card opened.
                Menu {
                    ForEach(model.radio.channels) { channel in
                        Button {
                            pickStation(channel.id)
                        } label: {
                            if channel.id == radioChannelID {
                                Label(channel.name, systemImage: "checkmark")
                            } else {
                                Text(channel.name)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: GoldenLive.gap(4)) {
                        Text(
                            model.radio.channels.first { $0.id == radioChannelID }?.name
                                ?? "Pick a station"
                        )
                        // The size and weight of every row name on the card;
                        // the menu's own style drew it far bigger, in blue.
                        .scaledFont(size: 14, weight: .semibold)
                        .lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down")
                            .scaledFont(size: 10, weight: .bold)
                    }
                    .foregroundStyle(.primary)
                    .goldenFrame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Station")
                // One line, and allowed to SHRINK rather than being forced
                // to its intrinsic width: fixedSize in a narrow card pushed
                // "NOAA WX IL-Dixon: KZZ55" past the edge and the label came
                // out crushed together and unreadable.
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                // The same controls as every row: back and forward step
                // through the relays while one is on the air.
                rowTransport(
                    playing: weatherRadioPlaying, name: "the weather radio",
                    symbol: "play.fill",
                    play: {
                        if let channel = model.radio.channels.first(where: { $0.id == radioChannelID })
                            ?? model.effectivePosition.flatMap({ model.radio.nearestChannel(to: $0)?.channel })
                            ?? model.radio.nearestChannel(stateCode: model.currentStateCode)
                        {
                            playStation(channel)
                        }
                    },
                    pause: { model.radio.stop() },
                    back: { stepWeatherRadio(by: -1) },
                    forward: { stepWeatherRadio(by: 1) })
            }
            .goldenPadding(.trailing, 12)
            .onAppear { preselectNearestStation() }
            .onChange(of: model.currentStateCode) { _, _ in preselectNearestStation() }
            // The two ways the right station changes mid-drive: the vehicle
            // moves nearer a different transmitter, or auto-tune has already
            // switched the one playing.
            .onChange(of: model.nearestStationID) { _, _ in preselectNearestStation() }
            .onChange(of: model.radio.playingChannelID) { _, _ in preselectNearestStation() }
            // How far off the relay actually is. NOAA runs about a thousand
            // transmitters; only ~68 of them are relayed over the internet
            // at all, so the closest one you can LISTEN to is often a long
            // way from the windshield. Saying the distance is the honest
            // thing — the alerts on a relay two states over are for two
            // states over.
            if let miles = nearestStationMiles {
                // A relay picked by hand is not "closest", and the reason a
                // far one is the best on offer does not apply to it.
                let closest =
                    model.nearestStationID == nil
                    || radioChannelID == model.nearestStationID
                Text(
                    !closest
                        ? ("This relay — \(miles.fixed(0)) mi away. It covers "
                            + "its own area, not yours.")
                        : miles < 60
                            ? "Closest relay — \(miles.fixed(0)) mi away"
                            : ("Closest relay — \(miles.fixed(0)) mi away. It covers "
                                + "its own area, not yours; your local "
                                + "transmitter isn't relayed online.")
                )
                // A note, at the size of the card's other notes.
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            // Only worth a line when it says something the title doesn't —
            // "Playing <station>" under a heading already naming the station
            // is noise.
            if let status = model.radio.status,
                !status.hasPrefix("Playing ")
            {
                Text(status).scaledFont(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// The road alert channels, under the weather radio: the cab channels
    /// that stream get a play button; the rest say what to tune by hand.
    /// `first` is this group's first row number in the section's top rows.
    private func onDeviceRows(from first: Int) -> some View {
        let streams = TruckerRadio.frequencyGuide.filter { model.radio.cabStream(for: $0.0) != nil }
        let byHand: [(String, String)] = TruckerRadio.frequencyGuide
            .filter { model.radio.cabStream(for: $0.0) == nil }
            .compactMap { channel, what in
                if model.truckerUI { return (channel, what) }
                return TruckerRadio.carBandLabel(channel).map { ($0, what) }
            }
        return Group {
            // Each cab channel gets its own row + play button. CB (27 MHz) and
            // Highway Advisory AM are LOCAL two-way/low-power broadcasts with
            // no licensed internet relays — those play buttons stay disabled
            // with the frequency to tune on the physical radio; any entry that
            // gains a stream URL (trucker_radio.json) lights up.
            // Playable stations lead; channels with no internet relay
            // collapse into one line below instead of a wall of grayed rows.
            ForEach(Array(streams.enumerated()), id: \.element.0) { index, row in
                if let stream = model.radio.cabStream(for: row.0) {
                    stationRow(
                        row.0, detail: row.1,
                        playing: model.radio.playingChannelID == stream.id
                            && !model.radio.isPaused,
                        play: {
                            radioHabits.used(.emergency)
                            model.radio.play(stream)
                        },
                        pause: { model.radio.stop() }
                    )
                    .topRow(first + index)
                }
            }
            // No law-enforcement row. There is no lawful, keyless feed to
            // offer, and a paragraph explaining WHY a thing is missing takes
            // more of the card than the thing would have — so it is simply
            // absent, the way an unavailable channel should be.
            // One row per channel (owner, 2026-11-14): what to tune by hand
            // and what it reports. Trucker mode lists every cab channel (CB
            // needs a CB set); everyone else sees only what a normal car
            // radio can tune.
            ForEach(Array(byHand.enumerated()), id: \.offset) { index, row in
                tuneByHandRow(row.0, detail: row.1).topRow(first + streams.count + index)
            }
        }
    }

    /// One AM/FM search result: name + genre words, and the same brown
    /// play/stop control as the relay rows.
    /// Choosing a genre: fetch its stations near here, then start the first
    /// one and hand the whole list to the player as the queue.
    private func playGenre(_ kind: BroadcastRadio.Kind) {
        radioGenre = kind
        stationSearch = ""
        Task {
            await model.radioBrowser.searchGenre(kind, near: model.effectivePosition)
            // A later tap on another kind wins, whichever search ends last.
            guard radioGenre == kind else { return }
            let channels = model.radioBrowser.stations.map(\.channel)
            guard !channels.isEmpty else { return }
            model.radio.playQueue(channels, label: kind.title)
        }
    }

    private func amfmStationRow(_ station: RadioBrowser.Station) -> some View {
        // Dial position first when the name carries one — "105.7 FM" is what
        // a driver would say — then the genre words.
        let detail = [station.dialLabel, station.genre.isEmpty ? nil : station.genre]
            .compactMap { $0 }.joined(separator: " · ")
        let current = model.radio.playingChannelID == station.channel.id
        return stationRow(
            station.name, detail: detail,
            playing: current && !model.radio.isPaused,
            play: {
                if current {
                    model.radio.pauseOrResume()  // back on the air
                } else {
                    radioHabits.used(.amfm)
                    // The visible list IS the queue — back and
                    // forward (and the mini player's skip) walk
                    // these stations.
                    let channels = model.radioBrowser.stations.map(\.channel)
                    let start = channels.firstIndex { $0.id == station.channel.id } ?? 0
                    model.radio.playQueue(
                        channels,
                        label: stationSearch.isEmpty ? "these stations" : stationSearch,
                        startAt: start)
                }
            },
            pause: { model.radio.pauseOrResume() },
            back: { _ = model.radio.previousStation() },
            forward: { _ = model.radio.nextStation() })
    }

    @ViewBuilder
    private func icon(for kind: POIService.Kind) -> some View {
        // The spinner is drawn over the hidden picture, so the button keeps
        // its width: the row's buttons are all as wide as the widest picture,
        // and swapping that one for a small spinner shrank every button and
        // slid the row (seen 2026-11-16 on Shelter).
        let busy = model.poi.isSearching && model.poi.activeKind == kind
        Group {
            if kind == .rest {
                BenchIcon(size: 16)  // the actual park bench
            } else {
                Image(systemName: kind.symbol)
                    .scaledFont(size: 15, weight: .semibold)
            }
        }
        .opacity(busy ? 0 : 1)
        .overlay {
            if busy {
                // The spinner only ever appears on the PRESSED button, whose
                // fill is the CTA — near-black by day and near-white by
                // night. Untinted, or tinted a fixed light gray, it vanishes
                // into one of the two.
                ProgressView().controlSize(.small).tint(Theme.onCTA)
            }
        }
    }

    /// The grade table applied: "7.2% grade in 1.4 mi".
    private func steepGradeChip(_ seg: GradeSegment) -> some View {
        let currentMile = (model.navigation.guidance?.alongMeters ?? 0) / 1609.344
        let inMiles = max(seg.startMile - currentMile, 0)
        return Label(
            String(
                "\(abs(seg.gradePercent).fixed(1))% (\(abs(seg.gradeDegrees).fixed(1))°) grade in \(inMiles.fixed(1)) mi"
            ),
            systemImage: seg.gradePercent >= 0 ? "arrow.up.right" : "arrow.down.right"
        )
        .scaledFont(size: 15, weight: .bold)
        .goldenPadding(.horizontal, 12)
        .goldenPadding(.vertical, 8)
        .background(Theme.riskYellow.opacity(0.92))
        .foregroundStyle(.black)
        .clipShape(Capsule())
        .shadow(color: Theme.cardShadow, radius: 8, y: 3)
    }

    /// Hands-free music: play/pause, skip, shuffle — mirrored as Siri App
    /// Intents ("skip track in FLOWS") so nothing needs a tap while driving.
    private var musicControls: some View {
        HStack(spacing: GoldenLive.gap(4)) {
            // The token-aware gate, like the skip button below: a linked
            // Spotify on iPhone gets back and play/pause, not "Open Spotify".
            if model.musicControllable {
                Button {
                    // Radio walks its own station queue, and starts one when
                    // there isn't one yet — the arrows are never dead.
                    if model.musicProvider == .radio {
                        model.radioStep(forward: false)
                    } else {
                        music.back()
                    }
                } label: {
                    Image(systemName: "backward.fill")
                        .goldenFrame(width: 30, height: Theme.tapMinimum)
                }
                .buttonStyle(.plain)
                .help(model.musicProvider == .radio ? "Previous station" : "Previous track")
                .accessibilityLabel(
                    model.musicProvider == .radio
                        ? "Previous station" : "Previous track")
                // Shows PAUSE while playing (press to stop), PLAY while paused.
                Button {
                    // Refused Apple Music: open Radio, whose streaming part
                    // says so and has the button to Settings.
                    if music.appleMusicRefused { showRadio = true }
                    model.playMusic()
                } label: {
                    Image(systemName: music.isPlaying ? "pause.fill" : "play.fill")
                        .goldenFrame(width: 30, height: Theme.tapMinimum)
                }
                .buttonStyle(.plain)
                .help(music.isPlaying ? "Pause" : "Play")
                .accessibilityLabel(music.isPlaying ? "Pause" : "Play")
            } else {
                // HONEST CONTROLS: this service can't be driven from inside
                // FLOWS on this platform (it needs the service's own kit and
                // key) — one clear "open the app" beats skip buttons that
                // secretly just launch it. AM/FM is the exception: FLOWS plays
                // that itself, so it says what it is rather than "open" it, and
                // it names the station once one is on.
                let onAir = model.radio.lastPlayed?.name
                let isDial = model.musicProvider == .radio
                Button {
                    model.playMusic()
                } label: {
                    Label(
                        isDial
                            ? (onAir ?? "AM/FM radio")
                            : "Open \(model.musicProvider.displayName)",
                        systemImage: isDial
                            ? "dot.radiowaves.left.and.right"
                            : "arrow.up.forward.app"
                    )
                    .scaledFont(.caption, weight: .semibold)
                    .lineLimit(1)
                    .goldenPadding(.horizontal, 8)
                    .goldenFrame(height: Theme.tapMinimum)
                }
                .buttonStyle(.plain)
                .help(
                    isDial
                        ? "Open the dial"
                        : "Playback controls live in \(model.musicProvider.displayName)")
            }
            if model.musicControllable {
                Button {
                    if model.musicProvider == .radio {
                        model.radioStep(forward: true)
                    } else {
                        music.skip()
                    }
                } label: {
                    Image(systemName: "forward.fill")
                        .goldenFrame(width: 30, height: Theme.tapMinimum)
                }
                .buttonStyle(.plain)
                .help(model.musicProvider == .radio ? "Next station" : "Next track")
                .accessibilityLabel(
                    model.musicProvider == .radio
                        ? "Next station" : "Next track")
                // Cycles shuffle → in order → loop. Live radio has no play
                // order, so the button doesn't appear for it.
                if model.musicProvider != .radio {
                    Button {
                        music.cyclePlayOrder()
                    } label: {
                        Image(systemName: music.playOrder.symbol)
                            .goldenFrame(width: 30, height: Theme.tapMinimum)
                            .foregroundStyle(music.playOrder == .ordered ? Color.primary : Color.blue)
                    }
                    .buttonStyle(.plain)
                    .help("Play order: \(music.playOrder.rawValue)")
                    .accessibilityLabel("Play order: \(music.playOrder.rawValue)")
                }
            }
        }
        .scaledFont(size: 14, weight: .semibold)
        .goldenPadding(.horizontal, 6)
        // As tall as the bar's other buttons, and the same rounded square.
        .frame(height: barButtonHeight)
        .background(Theme.fill(0.06))
        .clipShape(RoundedRectangle(cornerRadius: GoldenLive.gap(12), style: .continuous))
    }

    // MARK: formatting

    private func distanceText(_ meters: Double) -> String { TripReadouts.turnDistanceText(meters) }

    private func etaText(_ seconds: Double) -> String { TripReadouts.clockText(seconds: seconds, days: false) }
}

/// The stop list's rows: a lazy stack, with the local businesses' tiles
/// picked in a task after the first frame instead of inside `body`.
private struct PoiRows<Row: View>: View {
    let results: [POIService.RankedPOI]
    @ViewBuilder let row: (POIService.RankedPOI, LocalMarks.Mark) -> Row
    @State private var locals: [LocalMarks.Mark] = []

    var body: some View {
        // Picked across the whole list so no two share both initials and
        // colour.
        LazyVStack(spacing: GoldenLive.gap(4)) {
            if locals.count == results.count {
                ForEach(Array(results.enumerated()), id: \.element.id) { i, ranked in
                    row(ranked, locals[i])
                }
            }
        }
        .goldenFrame(minHeight: locals.count == results.count ? 0 : 80)
        .task(id: results.map(\.id)) {
            locals = LocalMarks.assign(results.map { $0.item.name ?? "" })
        }
    }
}
