// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import CoreLocation
import MapKit
import XCTest

/// Drawing the vehicle: sliding between fixes, which way it faces, and what
/// shape it is.
final class VehicleTrackTests: XCTestCase {
    private let here = CLLocationCoordinate2D(latitude: 43.07, longitude: -89.40)

    private func north(_ meters: Double) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(
            latitude: here.latitude + meters / 111_320,
            longitude: here.longitude)
    }

    // MARK: sliding, not hopping

    func testOrdinaryTravelBetweenFixesSlides() {
        // A second at highway speed is about 30 m — that's travel, and the
        // marker should move smoothly across it.
        XCTAssertTrue(VehicleTrack.shouldAnimate(from: here, to: north(30)))
    }

    func testAGPSCorrectionSnapsInsteadOfDrivingThroughBuildings() {
        // Leaving a tunnel the fix can jump hundreds of metres. Animating
        // that draws the car crossing blocks it never drove.
        XCTAssertFalse(VehicleTrack.shouldAnimate(from: here, to: north(400)))
    }

    func testTheSlideLastsAboutAsLongAsTheGapBetweenFixes() {
        XCTAssertEqual(VehicleTrack.slideSeconds(gap: 1.0), 1.0, accuracy: 0.001)
    }

    func testABurstOfFixesDoesNotAnimateInAFlicker() {
        XCTAssertEqual(VehicleTrack.slideSeconds(gap: 0.01), VehicleTrack.minSlide)
    }

    func testALongGapDoesNotLeaveTheMarkerCrawling() {
        XCTAssertEqual(VehicleTrack.slideSeconds(gap: 60), VehicleTrack.maxSlide)
    }

    // MARK: which way it points

    func testAParkedVehicleHoldsItsLastDirectionRatherThanSpinning() {
        // GPS course is noise at a standstill. A car waiting at a light must
        // not rotate on the spot.
        XCTAssertEqual(
            VehicleTrack.heading(
                courseDegrees: 271, speedMps: 0.1,
                previous: 90), 90)
        XCTAssertNil(
            VehicleTrack.heading(
                courseDegrees: -1, speedMps: 0,
                previous: nil))
    }

    func testAStopJustAfterATurnFinishesTheTurn() {
        // The marker eases a little each fix. Stopped part way through a
        // turn it settles on the course the following camera holds, so the
        // side view does not stay up at the light.
        XCTAssertEqual(
            VehicleTrack.heading(
                courseDegrees: -1, speedMps: 0,
                previous: 40, heldCourse: 90), 90)
        // No heading yet: still never a guess.
        XCTAssertNil(
            VehicleTrack.heading(
                courseDegrees: -1, speedMps: 0,
                previous: nil, heldCourse: 90))
        // Moving: the reported course, whatever the camera holds.
        XCTAssertEqual(
            VehicleTrack.heading(
                courseDegrees: 180, speedMps: 20,
                previous: 40, heldCourse: 90), 180)
    }

    func testAMovingVehicleUsesTheReportedCourse() {
        XCTAssertEqual(
            VehicleTrack.heading(
                courseDegrees: 180, speedMps: 20,
                previous: 90), 180)
    }

    func testAFixWithNoCourseKeepsTheLastKnownDirection() {
        XCTAssertEqual(
            VehicleTrack.heading(
                courseDegrees: -1, speedMps: 20,
                previous: 45), 45)
    }

    func testTurningAcrossNorthTakesTheShortWayRound() {
        // 350° to 10° is a 20° turn, not a 340° spin.
        let eased = VehicleTrack.easedHeading(from: 350, to: 10, fraction: 0.5)
        XCTAssertEqual(eased, 0, accuracy: 0.001)
    }

    func testEasingStaysInsideACompassCircle() {
        for target in stride(from: 0.0, to: 360.0, by: 37) {
            let h = VehicleTrack.easedHeading(from: 12, to: target, fraction: 1)
            XCTAssertGreaterThanOrEqual(h, 0)
            XCTAssertLessThan(h, 360)
        }
    }

    // MARK: which drawing to use

    func testLookingStraightDownShowsTheRoof() {
        XCTAssertEqual(
            VehicleAspect.forCamera(
                pitchDegrees: 0,
                relativeBearing: 0), .top)
    }

    func testFollowingBehindShowsTheBack() {
        XCTAssertEqual(
            VehicleAspect.forCamera(
                pitchDegrees: 60,
                relativeBearing: 0), .rear)
    }

    func testACameraFacingTheCarShowsItsFront() {
        XCTAssertEqual(
            VehicleAspect.forCamera(
                pitchDegrees: 60,
                relativeBearing: 180), .front)
    }

    func testACameraOffToTheSideShowsTheSide() {
        XCTAssertEqual(
            VehicleAspect.forCamera(
                pitchDegrees: 60,
                relativeBearing: 90), .side)
    }

    /// The whole drawing over every camera angle and turn (owner,
    /// 2026-11-16): the roof when flat, the back leaning into a turn while
    /// the camera follows, then the side pointing the way the vehicle really
    /// heads on the screen (owner, 2026-11-20: the cab faced backwards).
    func testTheDrawingEasesFromTheBackIntoATurn() {
        for tenth in -1800...1800 {
            let delta = Double(tenth) / 10
            let flat = VehicleAspect.drawing(
                pitchDegrees: 0, relativeBearing: delta, following: true)
            XCTAssertEqual(flat.aspect, .top)
            XCTAssertEqual(flat.turnDegrees, -delta, accuracy: 1e-9)

            let chase = VehicleAspect.drawing(
                pitchDegrees: 60, relativeBearing: delta, following: true)
            if abs(delta) >= VehicleAspect.turnViewDegrees {
                XCTAssertEqual(chase.aspect, .side)
                XCTAssertEqual(
                    chase.pointsRight, delta < 0,
                    "the vehicle turned right of the camera points right")
                XCTAssertEqual(chase.turnDegrees, 0)
            } else {
                XCTAssertEqual(chase.aspect, .rear)
                XCTAssertLessThanOrEqual(abs(chase.turnDegrees), VehicleAspect.maxLeanDegrees)
                XCTAssertEqual(chase.turnDegrees.sign, (-delta).sign, "it leans into the turn")
            }

            let free = VehicleAspect.drawing(
                pitchDegrees: 60, relativeBearing: delta, following: false)
            XCTAssertEqual(
                free.aspect,
                VehicleAspect.forCamera(pitchDegrees: 60, relativeBearing: delta))
            if free.aspect == .side {
                XCTAssertEqual(free.pointsRight, delta < 0, "it heads to the camera's right")
            }
        }
        // A whole turn round is the same view, and a bad reading is the roof.
        XCTAssertEqual(
            VehicleAspect.drawing(pitchDegrees: 60, relativeBearing: 370, following: true),
            VehicleAspect.drawing(pitchDegrees: 60, relativeBearing: 10, following: true))
        XCTAssertEqual(
            VehicleAspect.drawing(pitchDegrees: 60, relativeBearing: .nan, following: true).aspect,
            .top)
    }

    func testSideArtIsTurnedToTheWayItShouldPoint() {
        XCTAssertEqual(VehicleShape.car.sideArtPointsRight(.side), false)
        XCTAssertNil(VehicleShape.car.sideArtPointsRight(.rear))
        XCTAssertEqual(VehicleShape.semi.sideArtPointsRight(.rear), true)
        XCTAssertEqual(VehicleShape.pickup.sideArtPointsRight(.top), false)
        XCTAssertNil(VehicleShape.bus.sideArtPointsRight(.side))

        // A car in a right turn: its left-pointing side art is flipped.
        let right = VehicleDrawing(aspect: .side, pointsRight: true, turnDegrees: 0)
        let left = VehicleDrawing(aspect: .side, pointsRight: false, turnDegrees: 0)
        XCTAssertTrue(VehicleShape.car.art(right).mirrored)
        XCTAssertFalse(VehicleShape.car.art(left).mirrored)
        XCTAssertFalse(VehicleShape.semi.art(right).mirrored)
        XCTAssertTrue(VehicleShape.semi.art(left).mirrored)
        // A back view leans into the turn and never flips on a small wobble
        // either way: the car's symbol and the hand-drawn truck and bus views
        // (owner's video notes, 9d32061) alike.
        for lean in [-10.0, 10.0] {
            let back = VehicleDrawing(aspect: .rear, pointsRight: lean > 0, turnDegrees: lean)
            XCTAssertEqual(VehicleShape.car.art(back).turnDegrees, lean)
            XCTAssertEqual(VehicleShape.semi.art(back).turnDegrees, lean)
            XCTAssertFalse(VehicleShape.semi.art(back).mirrored)
            XCTAssertEqual(VehicleShape.bus.art(back).turnDegrees, lean)
            XCTAssertFalse(VehicleShape.bus.art(back).mirrored)
        }
        // Flat on the map the roof turns to the heading, never flipped: the
        // drawn truck has a real top view, so it points its nose the way it
        // goes.
        let west = VehicleDrawing(aspect: .top, pointsRight: false, turnDegrees: -90)
        XCTAssertEqual(VehicleShape.car.art(west).turnDegrees, -90)
        XCTAssertFalse(VehicleShape.semi.art(west).mirrored)
        XCTAssertEqual(VehicleShape.semi.art(west).turnDegrees, -90)
    }

    // MARK: what shape it is

    func testAnEighteenWheelerIsNotDrawnAsAHatchback() {
        XCTAssertEqual(
            VehicleShape.matching(
                make: "Freightliner", model: "Cascadia",
                gvwrLbs: 80_000, isTrucker: true), .semi)
    }

    func testWeightDecidesBeforeTheNameDoes() {
        // A box truck badged with a car-sounding model is still a box truck.
        XCTAssertEqual(
            VehicleShape.matching(
                make: "Isuzu", model: "Elf",
                gvwrLbs: 14_000, isTrucker: false), .box)
    }

    func testCommonBodiesAreRecognizedByName() {
        let cases: [(String, String, VehicleShape)] = [
            ("Ford", "F-150", .pickup),
            ("Honda", "Odyssey", .van),
            ("Toyota", "4Runner", .suv),
            ("Honda", "Civic", .car),
        ]
        for (make, model, want) in cases {
            XCTAssertEqual(
                VehicleShape.matching(
                    make: make, model: model,
                    gvwrLbs: nil, isTrucker: false),
                want, "\(make) \(model)")
        }
    }

    func testWithNoVehicleOnFileTruckerModeStillGetsATruck() {
        XCTAssertEqual(
            VehicleShape.matching(
                make: nil, model: nil,
                gvwrLbs: nil, isTrucker: true), .semi)
        XCTAssertEqual(
            VehicleShape.matching(
                make: nil, model: nil,
                gvwrLbs: nil, isTrucker: false), .car)
    }

    func testEveryShapeHasADrawingForEveryAngle() {
        // A name that isn't a real SF Symbol renders as an empty box on the
        // map, so every combination must at least be non-empty here — the
        // names themselves were checked against the installed symbol set.
        for shape in VehicleShape.allCases {
            for aspect in VehicleAspect.allCases {
                XCTAssertFalse(
                    shape.symbol(aspect).isEmpty,
                    "\(shape.rawValue)/\(aspect.rawValue)")
            }
            XCTAssertFalse(shape.title.isEmpty)
        }
    }

    // MARK: keeping the vehicle in the part of the map you can see

    func testTheAimPointShiftsWhenChromeCoversTheTop() {
        // Chrome on top means the open band is lower, so the camera must aim
        // ahead of the vehicle to push it down into view.
        let shifted = CameraZoom.chaseCenter(
            vehicle: here, headingDegrees: 0,
            distanceMeters: 1_000,
            topCover: 0.3, bottomCover: 0.1)
        XCTAssertGreaterThan(shifted.latitude, here.latitude)
    }

    func testAnUncoveredMapAimsStraightAtTheVehicle() {
        let same = CameraZoom.chaseCenter(
            vehicle: here, headingDegrees: 90,
            distanceMeters: 1_000,
            topCover: 0.2, bottomCover: 0.2)
        XCTAssertEqual(same.latitude, here.latitude, accuracy: 1e-9)
        XCTAssertEqual(same.longitude, here.longitude, accuracy: 1e-9)
    }

    func testTheShiftFollowsTheHeading() {
        // Heading east, the aim point moves east — not north.
        let east = CameraZoom.chaseCenter(
            vehicle: here, headingDegrees: 90,
            distanceMeters: 1_000,
            topCover: 0.3, bottomCover: 0.1)
        XCTAssertGreaterThan(east.longitude, here.longitude)
        XCTAssertEqual(east.latitude, here.latitude, accuracy: 1e-6)
    }

    // MARK: the null-island jump

    func testAnEmptyRouteRectIsRefusedRatherThanFramingTheAtlantic() {
        // MKPolyline with no points has a NULL bounding rect, and a null
        // rect reads as 0,0 — off West Africa. That was the "why is it
        // showing me Africa and Europe" jump.
        XCTAssertNil(CameraZoom.usableRect(.null))
        XCTAssertNil(CameraZoom.usableRect(MKMapRect(x: 0, y: 0, width: 0, height: 0)))
    }

    func testARealRouteRectIsAccepted() {
        let rect = MKMapRect(x: 1_000, y: 2_000, width: 5_000, height: 4_000)
        let kept = CameraZoom.usableRect(rect)
        XCTAssertNotNil(kept)
        XCTAssertEqual(kept?.origin.x, rect.origin.x)
        XCTAssertEqual(kept?.size.width, rect.size.width)
    }
}

/// Framing a route clear of whichever edge the chrome covers.
final class PanelFramingTests: XCTestCase {
    /// A route rect somewhere with room around it.
    private let route = MKMapRect(
        x: 40_000_000, y: 90_000_000,
        width: 400_000, height: 200_000)

    private func framed(_ edge: CameraZoom.PanelEdge) -> MKMapRect {
        CameraZoom.framedRect(
            route, panelEdge: edge,
            windowAspect: 2.0, panelFraction: 0.4)
    }

    func testABottomPanelLiftsTheRouteUpTheScreen() {
        // MKMapRect y runs SOUTHWARD, so aiming further south puts the route
        // higher on screen — clear of cards sitting at the thumb end.
        // Measured at the CENTRE: the union with the route deliberately
        // clamps the origin so the whole line stays framed.
        XCTAssertGreaterThan(framed(.bottom).midY, route.midY)
    }

    func testATopPanelPushesTheRouteDownTheScreen() {
        XCTAssertLessThan(framed(.top).midY, route.midY)
    }

    func testTheTwoVerticalEdgesShiftOppositeWays() {
        XCTAssertGreaterThan(framed(.bottom).midY, framed(.top).midY)
    }

    func testASidePanelShiftsSidewaysNotVertically() {
        let side = framed(.leading)
        XCTAssertLessThan(side.midX, route.midX)
        XCTAssertEqual(side.midY, route.midY, accuracy: 1)
    }

    func testTheWHOLERouteSurvivesEveryShift() {
        // Whatever the shift does, selecting a card must still show the
        // entire route — that is what the union is for.
        for edge in [CameraZoom.PanelEdge.top, .bottom, .leading] {
            let f = framed(edge)
            XCTAssertLessThanOrEqual(f.minX, route.minX, "\(edge) clipped the west end")
            XCTAssertGreaterThanOrEqual(f.maxX, route.maxX, "\(edge) clipped the east end")
            XCTAssertLessThanOrEqual(f.minY, route.minY, "\(edge) clipped the north end")
            XCTAssertGreaterThanOrEqual(f.maxY, route.maxY, "\(edge) clipped the south end")
        }
    }

    func testNoPanelMeansNoShift() {
        let unshifted = CameraZoom.framedRect(
            route, panelEdge: .bottom,
            windowAspect: 2.0, panelFraction: 0)
        XCTAssertEqual(unshifted.midY, route.midY, accuracy: 1)
    }
}

/// Chrome that has to share the bottom of the screen without colliding.
final class ChromeFitTests: XCTestCase {

    private func scale(_ w: CGFloat, _ h: CGFloat) -> GoldenScale {
        GoldenScale(size: CGSize(width: w, height: h))
    }

    func testTheMapKeyNeverReachesUnderACentredPanel() {
        // The reported overlap: an 11-inch iPad in portrait draws the key
        // bottom-left and the planner bottom-centre, and the key's natural
        // width was wider than the gap between them.
        for (w, h) in [(834.0, 1210.0), (1024.0, 1366.0), (768.0, 1024.0)] {
            let g = scale(w, h)
            let panelLeftEdge = (w - g.sidePanel) / 2
            let keyRightEdge = g.pad + g.legendOuterWidth
            XCTAssertLessThanOrEqual(
                keyRightEdge, panelLeftEdge,
                "key overlaps the panel at \(w)×\(h)")
        }
    }

    func testAWideWindowGivesTheKeyAComfortableWidth() {
        // It is capped to the gutter on every real window size — the point
        // is that a big window leaves a comfortably readable key, not that
        // the cap never bites.
        let g = scale(1600, 1000)
        XCTAssertTrue(g.legendFits)
        XCTAssertGreaterThan(g.legendDrawWidth, 300)
    }

    func testTheKeyWidensWithTheWindow() {
        XCTAssertGreaterThan(
            scale(1600, 1000).legendDrawWidth,
            scale(900, 700).legendDrawWidth)
    }

    func testAGutterTooNarrowToReadHidesTheKeyEntirely() {
        // Squeezing the key into a sliver is worse than not showing it.
        let g = scale(500, 900)
        XCTAssertFalse(g.legendFits)
    }

    func testTheGutterIsNeverNegative() {
        for w in stride(from: 200.0, through: 1600.0, by: 100) {
            XCTAssertGreaterThanOrEqual(scale(w, 900).leftGutter, 0, "at \(w)")
        }
    }
}
