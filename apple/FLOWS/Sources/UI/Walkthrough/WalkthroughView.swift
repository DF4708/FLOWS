// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import SwiftUI

/// The first-run walkthrough (O1-O5): a pixel picture on top, one question
/// card below it, Back and Next at the bottom. It replaces the old welcome
/// card. Finish saves every answer, marks the walkthrough seen and runs the
/// same completion the welcome card used (location and the vehicle link).
struct WalkthroughView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var radio = WalkthroughRadio.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var state = WalkthroughState(draft: Self.startingDraft())
    /// The keys this device does not hold yet, read once when the walkthrough
    /// opens so a key that passes its test stays on the page.
    @State private var missingKeys = LinkSetup.missingOtherServices()
    @State private var textTouched = false
    @State private var cardHeight: CGFloat = 0
    /// Back and Next as drawn (zero until measured).
    @State private var backWidth: CGFloat = 0
    @State private var forwardWidth: CGFloat = 0
    @State private var frames = SceneFrameCache()
    /// What the page still needs, shown for a moment after a press of Next.
    @State private var notice: [String] = []
    @State private var noticeTask: Task<Void, Never>?

    /// A redo starts from what the last run saved.
    private static func startingDraft() -> WalkthroughDraft {
        let saved = Onboarding.saved
        var draft = WalkthroughDraft()
        guard saved.termsAccepted else { return draft }
        draft.truckerMode = saved.truckerMode
        draft.voiceTurnByTurn = saved.voiceTurnByTurn
        switch saved.music {
        case .radio?: draft.music = .radio
        case .appleMusic?: draft.music = .appleMusic
        case .spotify?: draft.music = .spotify
        case nil: break
        }
        draft.switches = saved.switches
        draft.tripNeeds = saved.tripNeeds
        return draft
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if state.page == .welcome {
                    // The first screen is its own moving picture, with no card.
                    WalkthroughInfographic()
                        .transition(.opacity)
                } else {
                    // The picture covers the whole window, whatever its size.
                    // A 5 second loop at 24 frames a second; Reduce Motion holds frame 0.
                    TimelineView(.animation(minimumInterval: 1.0 / Self.fps, paused: reduceMotion)) { context in
                        let frame = reduceMotion ? 0 : Self.frameNumber(at: context.date)
                        let clear = clearBottom(in: geo.size) + geo.safeAreaInsets.bottom
                        if WalkthroughArt.has(scene) {
                            // The painted pictures, moved by the clock.
                            PaintedSceneView(
                                scene: scene,
                                time: reduceMotion
                                    ? 0
                                    : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
                                        + 1,
                                light: WalkthroughArt.Light(screenLight: state.draft.screenLight),
                                muted: radio.isMuted, playing: radio.isPlaying, clearBottom: clear,
                                clearMiddle: cardWidth(in: geo.size.width),
                                garage: garageShow,
                                clock: Self.hands(at: context.date))
                        } else {
                            PixelSceneView(
                                picture: frames.picture(scene, Self.sceneSeed, picks, frame: frame),
                                clearBottom: clear)
                        }
                    }
                    .ignoresSafeArea()
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        card(
                            controlsOverlap: controlsOverlap(geo.size.width),
                            cap: cap(in: geo.size),
                            width: cardWidth(in: geo.size.width)
                        )
                        .goldenPadding(.bottom, 4)
                        .onGeometryChange(for: CGFloat.self) {
                            $0.size.height
                        } action: {
                            if abs(cardHeight - $0) > 0.5 { cardHeight = $0 }
                        }
                    }
                }
                if !notice.isEmpty { noticeView }
                WalkthroughControls(
                    isFirst: state.isFirstStep, isLast: state.isLastStep,
                    canAdvance: state.canAdvance,
                    radioAvailable: WalkthroughRadio.station(region: nil) != nil,
                    muted: radio.isMuted,
                    onBack: { move { _ = state.back() } },
                    onForward: forward,
                    onMute: { radio.setMuted(!radio.isMuted) },
                    onButtonWidth: { back, width in
                        if back { backWidth = width } else { forwardWidth = width }
                    })
            }
            .onChange(of: geo.size, initial: true) { _, size in fitSettings(size) }
            .onChange(of: cornerRoom) { fitSettings(geo.size) }
        }
        .onAppear {
            state.ask(keys: !missingKeys.isEmpty)
            // A redo shows the screen settings as they are now, so Finish
            // keeps them unless the driver changes a row.
            if Onboarding.saved.termsAccepted {
                state.draft.show3D = model.show3DMap
                state.draft.policeFire = model.scanner.enabled
                state.draft.screenLight = model.appearanceOverride
            }
            if let station = WalkthroughRadio.station(region: nil), radio.current == nil {
                radio.start(station)
            }
        }
        .onDisappear {
            noticeTask?.cancel()
            radio.fadeOut()
        }
    }

    // MARK: - Picture

    /// The seed for every scene (one fixed picture per page and pick).
    private static let sceneSeed = 7

    /// The card's own top padding and bottom gap, and a little air.
    /// The garage keeps ONE framing on every vehicle step: it always clears the
    /// tallest the card may be, not the step's own height.
    private func clearBottom(in size: CGSize) -> CGFloat {
        if state.page == .vehicle { return cap(in: size) + 4 + 10 }
        return cardHeight > 0 ? cardHeight + 4 + 10 : 0
    }

    /// The most of the window the card may take; past it the card scrolls, so
    /// the scene (and the car) always shows above it.
    private static let cardShare: CGFloat = 0.45

    /// The garage card is capped lower: the picture can only lift the car about
    /// a third of the window clear of the bottom, so a taller card would cover
    /// the wheels. Every garage step shares this one cap and scrolls past it.
    private var capShare: CGFloat {
        state.page == .vehicle ? Self.garageCardShare : Self.cardShare
    }
    private static let garageCardShare: CGFloat = 0.28

    /// The tallest the card may be. In a narrow window Back and Next take the
    /// card's foot, so the garage card gets that much more: its questions keep
    /// the same room on a phone as in a wide window.
    private func cap(in size: CGSize) -> CGFloat {
        let share = size.height * capShare
        guard state.page == .vehicle else { return share }
        if controlsOverlap(size.width) { return share + Self.overlapExtra }
        return max(share, Self.garageCardFloor)
    }

    /// The least the garage card may be capped at: a title, its one line and
    /// one control. Only a phone on its side is short enough to need it; the
    /// picture there is cropped top and bottom, so it has the room to lift.
    private static let garageCardFloor: CGFloat = 146

    private var scene: PixelScenes.Scene {
        switch state.page {
        case .welcome, .coast: .cliffRoad
        case .settings: .beach
        case .vehicle: .garage
        case .personal: .cottage
        }
    }

    /// The garage picks from the draft, so changing one redraws the garage.
    private var picks: PixelScenes.Picks {
        guard state.page == .vehicle else { return PixelScenes.Picks() }
        let draft = state.draft
        var picks = PixelScenes.Picks()
        // The traveler's own picture, else the one the make and model say.
        if draft.vehicleShapeRaw != nil || !draft.model.isEmpty {
            picks.shape = VehicleShape.allCases.firstIndex(of: draft.shownShape)
        }
        picks.colour = draft.vehicleColourRaw.map { Int(Self.paint($0)) }
        picks.fuel = FuelType(rawValue: draft.fuelType).flatMap { FuelType.allCases.firstIndex(of: $0) }
        if draft.tireSensorBluetooth { picks.extras |= PixelScenes.Picks.tireSensor }
        return picks
    }

    /// What the painted garage shows: the picked vehicle, the height bar from
    /// the height question on, and the jacks on the steepest-road question.
    private var garageShow: GarageShow {
        guard state.page == .vehicle else { return GarageShow() }
        var show = GarageShow()
        if let made = frames.layer(Self.sceneSeed, picks) {
            show.layer = made.layer
            show.image = made.image
        }
        let gauges = GarageGauges(draft: state.draft, model: model)
        if let step = state.vehicleStep, step.rawValue >= VehicleStep.height.rawValue {
            show.bar = (gauges.height, gauges.knownHeight?.feet, gauges.heightTone)
        }
        if state.vehicleStep == .steepness { show.lift = (gauges.grade, gauges.gradeTone) }
        return show
    }

    /// The hands of a wall clock at a moment.
    private static func hands(at date: Date) -> (hour: Double, minute: Double) {
        let parts = Calendar.current.dateComponents([.hour, .minute, .second], from: date)
        let minute = Double(parts.minute ?? 0) + Double(parts.second ?? 0) / 60
        return (Double((parts.hour ?? 0) % 12) + minute / 60, minute)
    }

    private struct SceneKey: Equatable {
        let scene: PixelScenes.Scene
        let picks: PixelScenes.Picks
    }

    private static let fps = 24.0
    /// Frames in the loop (Rust's FRAMES).
    private static let frameCount = PixelScenes.loopFrames

    /// The loop frame for a moment: 24 a second, round and round the loop.
    private static func frameNumber(at date: Date) -> Int {
        Int(date.timeIntervalSinceReferenceDate * fps) % frameCount
    }

    /// The garage car's body colour for each map colour name.
    private static func paint(_ name: String) -> UInt32 {
        switch name {
        case "red": 0xC8302B
        case "green": 0x2E9E4A
        case "orange": 0xE8832A
        case "purple": 0x7B4BB8
        case "yellow": 0xE8C32A
        case "gray": 0x8C9399
        case "black": 0x2A2A30
        default: 0x3B6FD0
        }
    }

    // MARK: - Question card

    /// How solid the question card is (the rest lets the picture through).
    private static let cardOpacity: Double = 0.55

    /// The card's widest, and the room Back and Next take in a window corner:
    /// the wider button as drawn (its text grows with the text size), its
    /// 16 pt margin and a little air. When the window is narrower than the
    /// card plus both corners the buttons lie over the card's foot.
    private static let cardWidth: CGFloat = 520
    /// The card gives up width down to this before the buttons lie over its
    /// foot (a phone on its side, where Finish is a little wider than Next).
    private static let cardNarrowest: CGFloat = 480
    private func cardWidth(in width: CGFloat) -> CGFloat {
        let free = width - 2 * cornerRoom
        return free >= Self.cardNarrowest ? min(Self.cardWidth, free) : Self.cardWidth
    }
    private var cornerRoom: CGFloat {
        let widest = max(backWidth, forwardWidth)
        return widest > 0 ? widest + 16 + 8 : 150
    }

    /// Back and Next inside the card's foot (the button and its margin), and
    /// the air between them and the questions.
    private static let controlsFoot: CGFloat = Theme.tapMinimum + 12
    private static let controlsAir: CGFloat = 8
    /// How much taller a card is where the buttons lie over its foot.
    private static let overlapExtra: CGFloat = controlsFoot + controlsAir - 16

    private func card(controlsOverlap: Bool, cap: CGFloat, width: CGFloat) -> some View {
        // The buttons' room is kept below the scrolling part, so no question
        // ever slides under Back and Next.
        let foot = controlsOverlap ? Self.controlsFoot : 0
        return VStack(spacing: 0) {
            ScrollWhenTight(maxHeight: cap - foot, fadesFoot: true) {
                stepView
                    .id(state.position)
                    // The old page leaves at once and the new one fades in: no
                    // two pages of text are ever drawn over each other.
                    .transition(AsymmetricTransition(insertion: .opacity, removal: .identity))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .goldenPadding([.horizontal, .top], 16)
                    .padding(.bottom, controlsOverlap ? Self.controlsAir : 16)
            }
            if controlsOverlap { Color.clear.frame(height: foot) }
        }
        .frame(maxWidth: width)
        // See-through: the picture shows behind the card, the text stays readable.
        .background(Theme.cardBackground.opacity(Self.cardOpacity))
        .clipShape(RoundedRectangle(cornerRadius: GoldenLive.gap(16), style: .continuous))
        .goldenPadding(.horizontal, 12)
        .goldenPadding(.top, 8)
    }

    @ViewBuilder private var stepView: some View {
        switch state.page {
        case .welcome: EmptyView()
        case .coast: WalkthroughCoastPage(draft: $state.draft)
        case .settings: WalkthroughSettingsPage(draft: $state.draft, rows: state.settingsRows)
        case .vehicle:
            if let step = state.vehicleStep {
                WalkthroughVehiclePage(step: step, draft: $state.draft)
            }
        case .personal:
            if let step = state.personalStep {
                WalkthroughPersonalPage(
                    step: step, draft: $state.draft, textTouched: $textTouched,
                    missingKeys: missingKeys)
            }
        }
    }

    private func move(_ change: () -> Void) {
        if reduceMotion {
            change()
        } else {
            withAnimation(.easeInOut(duration: 0.3)) { change() }
        }
    }

    private func forward() {
        var outcome = WalkthroughState.Outcome.blocked
        move { outcome = state.forward() }
        if outcome == .finished { finish() }
        if outcome == .blocked { say(state.missing) } else { say([]) }
    }

    // MARK: - Fit and the "still needed" note

    private func controlsOverlap(_ width: CGFloat) -> Bool {
        width < Self.cardNarrowest + 2 * cornerRoom
    }

    /// How many setting rows the question window holds without scrolling:
    /// its tallest, less its padding, its title and (where Back and Next lie
    /// over its foot) their room.
    private func fitSettings(_ size: CGSize) {
        var room = size.height * Self.cardShare - 32 - 34
        if controlsOverlap(size.width) { room -= Self.overlapExtra }
        let row = WalkthroughQuestionRow<EmptyView>.height + WalkthroughQuestionRow<EmptyView>.gap
        state.fit(settingsRows: WalkthroughSettingsPage.rowCount, perSet: Int(room / row))
    }

    /// Shows what the page still needs for a few seconds (owner, 2026-11-14).
    private func say(_ lines: [String]) {
        noticeTask?.cancel()
        if reduceMotion { notice = lines } else { withAnimation(.easeInOut(duration: 0.2)) { notice = lines } }
        guard !lines.isEmpty else { return }
        AccessibilityNotification.Announcement(lines.joined(separator: " ")).post()
        noticeTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled else { return }
            if reduceMotion { notice = [] } else { withAnimation(.easeInOut(duration: 0.3)) { notice = [] } }
        }
    }

    /// The note, centred at the top like every pop-up (owner, 2026-11-16).
    private var noticeView: some View {
        VStack {
            HStack {
                VStack(alignment: .leading, spacing: GoldenLive.gap(4)) {
                    ForEach(notice, id: \.self) { line in
                        Label(line, systemImage: "hand.point.up.left.fill")
                            .walkthroughOptionFont()
                    }
                }
                .foregroundStyle(Theme.onCTA)
                .goldenPadding(.horizontal, 14)
                .goldenPadding(.vertical, 10)
                .background(Theme.cta, in: RoundedRectangle(cornerRadius: GoldenLive.gap(12), style: .continuous))
                .shadow(color: .black.opacity(0.3), radius: 6, y: 2)
                .goldenFrame(maxWidth: 360)
            }
            .frame(maxWidth: .infinity)
            Spacer()
        }
        .goldenPadding(.horizontal, 16)
        .goldenPadding(.top, 16)
        .transition(.opacity)
        .allowsHitTesting(false)
    }

    // MARK: - Finish

    private func finish() {
        let draft = state.draft
        var answers = OnboardingAnswers()
        answers.termsAccepted = draft.terms == true
        answers.truckerMode = draft.truckerMode
        answers.voiceTurnByTurn = draft.voiceTurnByTurn
        switch draft.music {
        case .radio?: answers.music = .radio
        case .appleMusic?: answers.music = .appleMusic
        case .spotify?: answers.music = .spotify
        case .none?, nil: answers.music = nil
        }
        for row in SettingsSwitchRow.all {
            answers.switches[row.key] = draft.switches[row.key] ?? true
        }
        answers.make = draft.make
        answers.model = draft.model
        answers.fuelType = draft.fuelType
        answers.vehicleShapeRaw = draft.vehicleShapeRaw
        answers.vehicleColourRaw = draft.vehicleColourRaw
        answers.limits = draft.limits
        answers.tireSensorBluetooth = draft.tireSensorBluetooth
        answers.vehicleZoom = draft.vehicleZoom
        answers.tripNeeds = draft.tripNeeds
        answers.emergencyContact = draft.emergencyContact
        answers.textScale = draft.textScale
        answers.favourites = draft.favourites.map {
            FavouritePlace(
                name: $0.name, symbolRaw: $0.symbolRaw, latitude: $0.latitude,
                longitude: $0.longitude, address: $0.address)
        }
        Onboarding.apply(answers)
        let phone = draft.emergencyPhone.trimmingCharacters(in: .whitespacesAndNewlines)
        if !phone.isEmpty { model.emergencyContactPhone = phone }
        let address = draft.emergencyAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        if !address.isEmpty { model.emergencyContactAddress = address }
        applyVehicle(draft)
        model.show3DMap = draft.show3D
        model.scanner.enabled = draft.policeFire
        model.appearanceOverride = draft.screenLight
        if textTouched { model.textSizeIndex = Int(draft.textScale) }
        radio.fadeOut()
        Onboarding.markSeen()
        if !model.onboarded { model.completeOnboarding() }
        if draft.takeTutorial { Tutorial.shared.start() }
        // H4: the scenes were used, so the delivered copy is removed once the
        // last one has faded out. A device build only; the Mac keeps its copy.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            guard Onboarding.seen, IntroContent.remove(.walkthrough) > 0 else { return }
            WalkthroughArt.forget()
        }
    }

    /// What `Onboarding.apply` leaves to the screen: the vehicle's own
    /// details, how the map zooms and whether Bluetooth listens.
    private func applyVehicle(_ draft: WalkthroughDraft) {
        if let spec = VehicleSpecs.spec(make: draft.make, model: draft.model) {
            let fuel = FuelType(rawValue: draft.fuelType) ?? spec.fuelType
            var profile = VehicleProfile(
                make: spec.make, model: spec.model, year: nil, fuelType: fuel,
                tankCapacityUnits: spec.tankUnits,
                ratedMilesPerUnit: (spec.combinedMPU * 10).rounded() / 10)
            profile.cityMilesPerUnit = spec.cityMPU
            profile.highwayMilesPerUnit = spec.highwayMPU
            profile.gvwrLbs = spec.gvwrLbs
            profile.towCapacityLbs = spec.towCapacityLbs
            profile.gcwrLbs = spec.gcwrLbs
            model.vehicle.profile = profile
            model.poi.fuelType = fuel
            model.vehicleHeightFeet = (spec.heightFeet * 4).rounded() / 4
        }
        if let raw = draft.vehicleShapeRaw, let shape = VehicleShape(rawValue: raw) {
            model.vehicleShapeOverride = shape  // the box size reads the shape
        }
        if model.vehicleShape == .box {
            // The size the height step showed, moved or not.
            model.boxTruckLengthFeet =
                draft.limits["box"]
                ?? (model.boxTruckLengthFeet > 0 ? model.boxTruckLengthFeet : WalkthroughVehiclePage.usualBoxFeet)
            if let box = model.boxTruckSize { model.vehicleHeightFeet = box.clearanceFeet }
        }
        if let trailer = draft.limits["trailer"] { model.trailerHeightFeet = trailer }
        if let height = draft.limits["height"] { model.vehicleHeightFeet = (height * 4).rounded() / 4 }
        if let grade = draft.limits["grade"] { model.maxGradeDegrees = grade }
        if let raw = draft.vehicleShapeRaw, let shape = VehicleShape(rawValue: raw) {
            model.vehicleShapeOverride = shape
        }
        if let colour = draft.vehicleColourRaw { model.vehicleColorName = colour }
        UserDefaults.standard.set(draft.tireSensorBluetooth, forKey: "flows.vehicleLinkScanning")
        model.vehicleLink.scanning = draft.tireSensorBluetooth
        model.cameraZoomMode = draft.vehicleZoom ? .manual : .auto
    }
}

/// The frame on show, kept so a redraw between two frames (the card growing,
/// the window resizing) does not ask Rust again. Rust draws a frame in a few
/// milliseconds, so the loop's other frames are not kept.
@MainActor
final class SceneFrameCache {
    private struct Key: Equatable {
        let scene: PixelScenes.Scene
        let seed: Int
        let picks: PixelScenes.Picks
        let frame: Int
    }
    private var key: Key?
    private var last: PixelScenes.Picture?
    private var layerPicks: PixelScenes.Picks?
    private var lastLayer: (layer: PixelScenes.VehicleLayer, image: CGImage)?

    /// The picked vehicle alone, for the painted garage; made once per pick.
    func layer(_ seed: Int, _ picks: PixelScenes.Picks) -> (layer: PixelScenes.VehicleLayer, image: CGImage)? {
        if layerPicks == picks { return lastLayer }
        layerPicks = picks
        lastLayer = PixelScenes.vehicleLayer(seed: seed, picks: picks).flatMap { layer in
            PixelSceneView.image(layer.pixels, seeThrough: true).map { (layer, $0) }
        }
        return lastLayer
    }

    func picture(
        _ scene: PixelScenes.Scene, _ seed: Int, _ picks: PixelScenes.Picks, frame: Int
    ) -> PixelScenes.Picture? {
        let wanted = Key(scene: scene, seed: seed, picks: picks, frame: frame)
        if key == wanted, let last { return last }
        let drawn = PixelScenes.render(scene, seed: seed, picks: picks, frame: frame)
        key = wanted
        last = drawn
        return drawn
    }
}
