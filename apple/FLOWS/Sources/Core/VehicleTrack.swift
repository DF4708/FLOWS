// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import CoreLocation
import Foundation

/// How to DRAW the vehicle between GPS fixes.
///
/// Fixes land about once a second, so a marker pinned straight to them
/// hops — an accurate position teleporting 20 m every tick, which reads as
/// a stutter even though the data is fine. The marker instead SLIDES from
/// the last fix to the new one over roughly the gap between them.
///
/// Sliding between two known points, rather than dead-reckoning past the
/// newest one, is the deliberate choice. Running ahead of the data draws a
/// car sailing through an intersection it is actually stopping at — the
/// "next ping includes turns which could cause a full stop" case. The
/// marker trails by about one fix instead, and never invents a metre of
/// travel that didn't happen.
///
/// Pure math, pinned by FLOWSTests.
enum VehicleTrack {
    /// Below this the vehicle is stopped: GPS course is noise at a
    /// standstill, and a parked car must not drift or spin.
    static let stoppedMps: Double = 0.6
    /// A jump further than this is the GPS correcting itself — usually on
    /// leaving a tunnel or a street canyon. Sliding across it would draw the
    /// vehicle driving through buildings, so the marker snaps instead.
    static let teleportMeters: Double = 120
    /// Slide time is the real gap between fixes, held inside sane bounds: a
    /// burst of fixes shouldn't animate in 10 ms, and a long gap shouldn't
    /// leave the marker crawling for half a minute.
    static let minSlide: TimeInterval = 0.25
    static let maxSlide: TimeInterval = 2.5
    /// How much of the way to the new course each fix turns the marker, and
    /// the following camera. The vehicle turns first and the camera swings
    /// round after it, so a turn shows the side of the vehicle until the
    /// camera is behind it again (owner, 2026-11-20).
    static let markerCatchUp: Double = 0.75
    static let cameraCatchUp: Double = 0.35

    /// Should the marker SLIDE to this fix, or jump straight to it?
    static func shouldAnimate(
        from: CLLocationCoordinate2D,
        to: CLLocationCoordinate2D
    ) -> Bool {
        POIRanking.meters(from, to) <= teleportMeters
    }

    /// How long the slide should take, from the gap between the two fixes.
    static func slideSeconds(gap: TimeInterval) -> TimeInterval {
        min(max(gap, minSlide), maxSlide)
    }

    /// The direction to point the marker: the reported course while moving,
    /// the last known one while stopped. Never a guess. `heldCourse` is the
    /// last course the following camera took; a stopped marker that already
    /// has a heading settles on it, so a turn cut short by a stop finishes.
    static func heading(
        courseDegrees: Double, speedMps: Double,
        previous: Double?, heldCourse: Double? = nil
    ) -> Double? {
        guard speedMps > stoppedMps, courseDegrees >= 0 else {
            if previous != nil, let heldCourse, heldCourse.isFinite { return heldCourse }
            return previous
        }
        return courseDegrees
    }

    /// Ease a heading toward a new one the short way round, so a marker
    /// crossing north turns 10° rather than spinning 350°.
    static func easedHeading(
        from current: Double, to target: Double,
        fraction: Double
    ) -> Double {
        var delta = (target - current).truncatingRemainder(dividingBy: 360)
        if delta > 180 { delta -= 360 }
        if delta < -180 { delta += 360 }
        let next = current + delta * min(max(fraction, 0), 1)
        return (next.truncatingRemainder(dividingBy: 360) + 360)
            .truncatingRemainder(dividingBy: 360)
    }
}

/// Which way the vehicle art faces, given where the camera is looking from.
///
/// The marker is not a 3D model — it is a set of flat drawings, one per
/// viewing angle, swapped as the camera pitches and turns. Flat on the map
/// you are looking straight down, so the top view is right; pitched forward
/// behind the car you see its back; a camera swung round to face the car
/// shows its front.
enum VehicleAspect: String, CaseIterable {
    case top, rear, front, side

    /// Pick the aspect from the camera's pitch and how far its heading
    /// differs from the vehicle's.
    ///
    /// `relativeBearing` is the camera heading minus the vehicle heading.
    static func forCamera(
        pitchDegrees: Double,
        relativeBearing: Double
    ) -> VehicleAspect {
        // Looking nearly straight down: the roof, whatever the bearing.
        if pitchDegrees < 25 { return .top }
        var delta = relativeBearing.truncatingRemainder(dividingBy: 360)
        if delta > 180 { delta -= 360 }
        if delta < -180 { delta += 360 }
        let a = abs(delta)
        if a <= 45 { return .rear }  // camera behind, following
        if a >= 135 { return .front }  // camera ahead, facing the car
        return .side
    }

    /// While the camera follows, a turn this sharp shows the side of the
    /// vehicle. A real turn changes course 20 to 30 degrees a second, so the
    /// free-camera 45 would never be reached.
    static let turnViewDegrees: Double = 18
    /// The most the back or front art leans into a turn.
    static let maxLeanDegrees: Double = 16

    /// The whole drawing for one moment: which art, which way side art
    /// points on the screen, and how far the art turns (owner, 2026-11-16:
    /// top, back, left and right views, and a back view that eases into a
    /// left or right turn).
    ///
    /// `relativeBearing` is the camera heading minus the marker's own eased
    /// heading, and the drawing is what the camera really sees: a negative
    /// difference means the vehicle heads to the right of the screen. While
    /// the chase owns the camera (`following`) the vehicle turns first and the
    /// camera swings round after it, so a turn shows the side pointing the way
    /// of travel until the camera is behind again (owner, 2026-11-20: the old
    /// rule had the camera lead and drew the cab facing backwards in a turn).
    /// Following only lowers the angle the side view needs.
    static func drawing(
        pitchDegrees: Double,
        relativeBearing: Double,
        following: Bool
    ) -> VehicleDrawing {
        var delta = relativeBearing.truncatingRemainder(dividingBy: 360)
        if delta > 180 { delta -= 360 }
        if delta < -180 { delta += 360 }
        guard delta.isFinite, pitchDegrees.isFinite else {
            return VehicleDrawing(aspect: .top, pointsRight: false, turnDegrees: 0)
        }
        // Flat on the map: the roof, turned to the way the vehicle heads.
        if pitchDegrees < 25 {
            return VehicleDrawing(aspect: .top, pointsRight: false, turnDegrees: -delta)
        }
        let a = abs(delta)
        if following {
            if a >= turnViewDegrees {
                return VehicleDrawing(aspect: .side, pointsRight: delta < 0, turnDegrees: 0)
            }
            // Easing in: the back view leans the way the turn goes.
            let lean = -delta / turnViewDegrees * maxLeanDegrees
            return VehicleDrawing(aspect: .rear, pointsRight: delta < 0, turnDegrees: lean)
        }
        switch forCamera(pitchDegrees: pitchDegrees, relativeBearing: delta) {
        case .side:
            return VehicleDrawing(aspect: .side, pointsRight: delta < 0, turnDegrees: 0)
        case .front:
            return VehicleDrawing(aspect: .front, pointsRight: delta < 0, turnDegrees: 0)
        case .rear, .top:
            let lean = -delta / 45 * maxLeanDegrees
            return VehicleDrawing(aspect: .rear, pointsRight: delta < 0, turnDegrees: lean)
        }
    }
}

/// One moment of the vehicle marker.
struct VehicleDrawing: Equatable {
    var aspect: VehicleAspect
    /// Side art points to the right of the screen (else to the left).
    var pointsRight: Bool
    /// Degrees the art turns on the screen, clockwise.
    var turnDegrees: Double
}

/// What the vehicle marker looks like: a body shape and a colour.
///
/// The shape defaults to whatever the driver's own vehicle is — an 18
/// wheeler should not be drawn as a hatchback — and either can be changed
/// in Settings. Both are plain enums so the choice persists as a word
/// rather than an index that shifts when the list grows.
enum VehicleShape: String, CaseIterable, Identifiable, Codable {
    case car, suv, pickup, van, box, semi, motorcycle, bus

    var id: String { rawValue }

    /// Plain words, fifth-grade vocabulary.
    var title: String {
        switch self {
        case .car: return "Car"
        case .suv: return "SUV"
        case .pickup: return "Pickup"
        case .van: return "Van"
        case .box: return "Box truck"
        case .semi: return "18 wheeler"
        case .motorcycle: return "Motorcycle"
        case .bus: return "Bus"
        }
    }

    /// The drawing for one viewing angle.
    ///
    /// Flat SF Symbols swapped as the camera moves — looking down you see
    /// the roof, following behind you see the back. That is what makes a 2D
    /// marker read as having a direction without being a 3D model.
    ///
    /// Every name here was checked against the installed symbol set: SF
    /// ships no van at any angle, so a van borrows the box truck's shape,
    /// and only the car family has a full set of four views. Naming a symbol
    /// that doesn't exist draws an empty box on the map.
    /// Does this drawing show the vehicle from the side, and if so does the
    /// art as shipped point right? Cars, SUVs and pickups point left; the
    /// box truck and the motorcycle point right; a bus is drawn from the
    /// front at every angle. Checked against the installed symbols.
    func sideArtPointsRight(_ aspect: VehicleAspect) -> Bool? {
        switch self {
        case .bus: return nil
        case .motorcycle, .semi, .box, .van: return true
        case .pickup: return false
        case .car, .suv: return aspect == .side ? false : nil
        }
    }

    /// The art to draw for one moment: the symbol, whether it is flipped
    /// left to right, and how far it turns.
    ///
    /// A shape with a view per angle turns and leans as the drawing says. A
    /// shape with side art only (a truck, a pickup, a motorcycle) stays
    /// upright on its wheels: it is flipped to point the way of a turn, and
    /// to point left when it clearly heads left on a flat map, and it never
    /// turns onto its tail.
    func art(_ drawing: VehicleDrawing) -> (symbol: String, mirrored: Bool, turnDegrees: Double) {
        // Hand-drawn art has a real view for every angle: it is never flipped
        // onto its tail. The back and top views turn with the drawing (the top
        // one so its nose points the way of travel); the side view is flipped
        // to point the way of the turn; the front view stays square.
        if hasCustomArt {
            let name = artName(drawing.aspect)
            switch drawing.aspect {
            case .side: return (name, !drawing.pointsRight, 0)
            case .front: return (name, false, 0)
            case .rear, .top: return (name, false, drawing.turnDegrees)
            }
        }
        let name = symbol(drawing.aspect)
        guard let artRight = sideArtPointsRight(drawing.aspect) else {
            // The bus is the same from every angle; the rest have real views.
            return (name, false, self == .bus ? 0 : drawing.turnDegrees)
        }
        let wantRight: Bool
        switch drawing.aspect {
        case .side: wantRight = drawing.pointsRight
        case .top:
            wantRight =
                drawing.turnDegrees < -25 ? false : drawing.turnDegrees > 25 ? true : artRight
        case .rear, .front: wantRight = artRight
        }
        return (name, wantRight != artRight, 0)
    }

    /// Shapes with no real views in the symbol set, drawn by hand instead
    /// (UI/Walkthrough/VehicleArt.swift): every one but the car and the SUV.
    var hasCustomArt: Bool {
        switch self {
        case .car, .suv: return false
        default: return true
        }
    }

    /// The name the map marker draws: a hand-drawn view's name, or the SF
    /// Symbol for the car family. `symbol(_:)` stays the SF name for places
    /// that can only show a symbol.
    func artName(_ aspect: VehicleAspect) -> String {
        hasCustomArt ? "flows.\(rawValue).\(aspect.rawValue)" : symbol(aspect)
    }

    func symbol(_ aspect: VehicleAspect) -> String {
        switch self {
        case .motorcycle: return "motorcycle.fill"
        case .bus: return "bus.fill"
        case .semi, .box, .van: return "truck.box.fill"
        case .pickup: return "truck.pickup.side.fill"
        case .suv:
            switch aspect {
            case .top: return "car.top.door.front.left.open.fill"
            case .rear: return "car.rear.fill"
            case .front: return "car.front.waves.up.fill"
            case .side: return "suv.side.fill"
            }
        case .car:
            switch aspect {
            case .top: return "car.top.door.front.left.open.fill"
            case .rear: return "car.rear.fill"
            case .front: return "car.front.waves.up.fill"
            case .side: return "car.side.fill"
            }
        }
    }

    /// The shape that matches the vehicle on file, so a driver who already
    /// entered their truck doesn't have to pick a truck here too.
    ///
    /// The name decides first: the common US body names are matched
    /// directly, so a heavy pickup stays a pickup and a box truck is one
    /// whatever it weighs. A name that says nothing falls to the weight:
    /// past 26,000 lb GVWR it is a rig that needs a CDL, past 10,000 lb it
    /// is something box-shaped. Anything else with a name stays a car.
    static func matching(
        make: String?, model: String?,
        gvwrLbs: Double?, isTrucker: Bool
    ) -> VehicleShape {
        let name = "\(make ?? "") \(model ?? "")".lowercased()
        func has(_ words: [String]) -> Bool { words.contains { name.contains($0) } }
        if has(["motorcycle", "harley", "ducati", "kawasaki ninja"]) { return .motorcycle }
        if has(["bus", "coach"]) { return .bus }
        // The name says more than the weight: a heavy pickup is a pickup,
        // and a box truck is one whatever it weighs (owner, 2026-11-14).
        if has(["(semi)", "semi truck"]) { return .semi }
        if has(["box truck", "straight truck", "cutaway"]) { return .box }
        if has([
            "silverado", "f-150", "f150", "f-250", "f-350", "ram 1500",
            "ram 2500", "sierra", "tacoma", "tundra", "colorado", "ranger",
            "ridgeline", "frontier", "titan", "canyon", "pickup",
        ]) {
            return .pickup
        }
        if has([
            "odyssey", "sienna", "pacifica", "transit", "sprinter",
            "promaster", "carnival", "metris", "express van", "cargo van",
        ]) {
            return .van
        }
        if has([
            "explorer", "tahoe", "suburban", "highlander", "rav4",
            "cr-v", "crv", "pilot", "4runner", "wrangler", "bronco",
            "escape", "equinox", "rogue", "outback", "telluride",
            "palisade", "expedition", "durango", "grand cherokee",
            "model y", "model x", "suv",
        ]) {
            return .suv
        }
        if let gvwr = gvwrLbs {
            if gvwr >= 26_000 { return .semi }
            if gvwr >= 10_000 { return .box }
        }
        if !name.trimmingCharacters(in: .whitespaces).isEmpty { return .car }
        return isTrucker ? .semi : .car
    }
}
