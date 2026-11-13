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
    @State private var textTouched = false
    @State private var cardHeight: CGFloat = 0
    @State private var frames = SceneFrameCache()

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
                // The picture covers the whole window, whatever its size.
                // A 5 second loop at 6 frames a second; Reduce Motion holds frame 0.
                TimelineView(.animation(minimumInterval: 1.0 / Self.fps, paused: reduceMotion)) { context in
                    let frame = reduceMotion ? 0 : Self.frameNumber(at: context.date)
                    PixelSceneView(
                        picture: frames.picture(scene, Self.sceneSeed, picks, frame: frame),
                        clearBottom: clearBottom(in: geo.size.height))
                }
                .ignoresSafeArea()
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    card(
                        controlsOverlap: geo.size.width < Self.cardWidth + 2 * Self.cornerRoom,
                        cap: geo.size.height * capShare
                    )
                    .padding(.bottom, 4)
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.height
                    } action: {
                        cardHeight = $0
                    }
                }
                WalkthroughControls(
                    isFirst: state.isFirstStep, isLast: state.isLastStep,
                    canAdvance: state.canAdvance,
                    radioAvailable: WalkthroughRadio.station(region: nil) != nil,
                    muted: radio.isMuted,
                    onBack: { move { _ = state.back() } },
                    onForward: forward,
                    onMute: { radio.setMuted(!radio.isMuted) })
            }
        }
        .onAppear {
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
        .onDisappear { radio.stop() }
    }

    // MARK: - Picture

    /// The seed for every scene (one fixed picture per page and pick).
    private static let sceneSeed = 7

    /// The card's own top padding and bottom gap, and a little air.
    /// The garage keeps ONE framing on every vehicle step: it always clears the
    /// tallest the card may be, not the step's own height.
    private func clearBottom(in height: CGFloat) -> CGFloat {
        if state.page == .vehicle { return height * Self.garageCardShare + 4 + 10 }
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

    private var scene: PixelScenes.Scene {
        switch state.page {
        case .welcome: .cliffRoad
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
        picks.shape = draft.vehicleShapeRaw.flatMap { raw in
            VehicleShape.allCases.firstIndex { $0.rawValue == raw }
        }
        picks.colour = draft.vehicleColourRaw.map { Int(Self.paint($0)) }
        picks.fuel = FuelType(rawValue: draft.fuelType).flatMap { FuelType.allCases.firstIndex(of: $0) }
        if draft.tireSensorBluetooth { picks.extras |= PixelScenes.Picks.tireSensor }
        return picks
    }

    private struct SceneKey: Equatable {
        let scene: PixelScenes.Scene
        let picks: PixelScenes.Picks
    }

    private static let fps = 6.0
    /// Frames in the loop (Rust's FRAMES).
    private static let frameCount = PixelScenes.loopFrames

    /// The loop frame for a moment: 6 a second, round and round the 30 frames.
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
    private static let cardOpacity: Double = 0.72

    /// The card's widest, and the room Back and Next take in a window corner
    /// (button, its 16 pt margin and a little air). When the window is narrower
    /// than the card plus both corners the buttons lie over the card's foot.
    private static let cardWidth: CGFloat = 520
    private static let cornerRoom: CGFloat = 150

    private func card(controlsOverlap: Bool, cap: CGFloat) -> some View {
        ScrollWhenTight(maxHeight: cap) {
            VStack(alignment: .leading, spacing: 12) {
                stepView
                    .id(state.position)
                    // The old page leaves at once and the new one fades in: no
                    // two pages of text are ever drawn over each other.
                    .transition(AsymmetricTransition(insertion: .opacity, removal: .identity))
                // Room for Back and Next only where they lie over the card.
                if controlsOverlap { Color.clear.frame(height: Theme.tapMinimum + 24) }
            }
            .padding(16)
        }
        .frame(maxWidth: Self.cardWidth)
        // See-through: the picture shows behind the card, the text stays readable.
        .background(Theme.cardBackground.opacity(Self.cardOpacity))
        // A blur under the tint: busy art (quilt, shelves) stays visible but
        // its fine detail does not fight the text.
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    @ViewBuilder private var stepView: some View {
        switch state.page {
        case .welcome: WalkthroughWelcomePage()
        case .settings: WalkthroughSettingsPage(draft: $state.draft)
        case .vehicle:
            if let step = state.vehicleStep {
                WalkthroughVehiclePage(step: step, draft: $state.draft)
            }
        case .personal:
            if let step = state.personalStep {
                WalkthroughPersonalPage(
                    step: step, draft: $state.draft, textTouched: $textTouched)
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
                longitude: $0.longitude)
        }
        Onboarding.apply(answers)
        applyVehicle(draft)
        model.show3DMap = draft.show3D
        model.scanner.enabled = draft.policeFire
        model.appearanceOverride = draft.screenLight
        if textTouched { model.textSizeIndex = Int(draft.textScale) }
        radio.stop()
        Onboarding.markSeen()
        if !model.onboarded { model.completeOnboarding() }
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

/// The frames of the scene on show, kept so each is drawn once: a page change
/// or a new pick starts a fresh set.
@MainActor
final class SceneFrameCache {
    private struct Key: Equatable {
        let scene: PixelScenes.Scene
        let seed: Int
        let picks: PixelScenes.Picks
    }
    private var key: Key?
    private var pictures: [Int: PixelScenes.Picture] = [:]

    func picture(
        _ scene: PixelScenes.Scene, _ seed: Int, _ picks: PixelScenes.Picks, frame: Int
    ) -> PixelScenes.Picture? {
        let wanted = Key(scene: scene, seed: seed, picks: picks)
        if key != wanted {
            key = wanted
            pictures = [:]
        }
        if let found = pictures[frame] { return found }
        let drawn = PixelScenes.render(scene, seed: seed, picks: picks, frame: frame)
        pictures[frame] = drawn
        return drawn
    }
}
