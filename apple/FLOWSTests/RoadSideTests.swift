// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import XCTest

/// D-H and D-O: federal rest areas for both directions of a divided road were
/// all listed; the far side cannot be reached. D-J: stops are kept in the
/// order they lie on the road.
final class RoadSideTests: XCTestCase {

    func testWaysAreReadFromTheFederalText() {
        XCTAssertEqual(RoadSide.ways("I-94W"), ["W"])
        XCTAssertEqual(RoadSide.ways("I-10 EB"), ["E"])
        XCTAssertEqual(RoadSide.ways("I-39S/I-90/I-94"), ["S"])
        XCTAssertEqual(RoadSide.ways("I-94E/I-94W"), ["E", "W"])
        XCTAssertEqual(RoadSide.ways("I-90"), [])
        XCTAssertEqual(RoadSide.ways(""), [])
    }

    /// Going west on I-94 (bearing 270): #13 (I-94E) is the far side,
    /// #14 (I-94W) is ours; a row with no way is kept; a both-ways row is kept.
    func testGoingWestOnI94() {
        XCTAssertEqual(RoadSide.classify(route: "I-94E", bearing: 268), .opposite)
        XCTAssertEqual(RoadSide.classify(route: "I-94W", bearing: 268), .same)
        XCTAssertEqual(RoadSide.classify(route: "I-94", bearing: 268), .same)
        XCTAssertEqual(RoadSide.classify(route: "I-94E/I-94W", bearing: 268), .same)
    }

    /// Going north on I-39 (bearing 2): #12 (I-39N) is ours. #11
    /// (I-39S/I-90/I-94) names only S: the far side.
    func testGoingNorthOnI39() {
        XCTAssertEqual(RoadSide.classify(route: "I-39N", bearing: 2), .same)
        XCTAssertEqual(RoadSide.classify(route: "I-39S/I-90/I-94", bearing: 2), .opposite)
    }

    /// A road crossing the named way sideways cannot settle it: marked, not dropped.
    func testCrossRoadIsUnclear() {
        XCTAssertEqual(RoadSide.classify(route: "I-39S/I-90/I-94", bearing: 270), .unclear)
        XCTAssertEqual(RoadSide.classify(route: "I-94W", bearing: .nan), .unclear)
    }

    /// Every compass heading, seeded: the way a row names is either ours,
    /// the other side, or unclear, and opposite ways never both pass.
    func testOppositeWaysNeverBothSame() {
        var state: UInt64 = 0xD1_0E
        for _ in 0..<500 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let bearing = Double(state >> 11) / Double(1 << 53) * 360
            for (a, b) in [("I-94E", "I-94W"), ("I-39N", "I-39S")] {
                let pair = [
                    RoadSide.classify(route: a, bearing: bearing),
                    RoadSide.classify(route: b, bearing: bearing),
                ]
                XCTAssertFalse(pair == [.same, .same], "bearing \(bearing)")
            }
        }
    }

    func testStopsFallWhereTheyLieOnTheRoad() {
        XCTAssertEqual(StopOrder.insertIndex(existing: [], miles: 50), 0)
        XCTAssertEqual(StopOrder.insertIndex(existing: [40, 120], miles: 80), 1)
        XCTAssertEqual(StopOrder.insertIndex(existing: [40, 120], miles: 10), 0)
        XCTAssertEqual(StopOrder.insertIndex(existing: [40, 120], miles: 300), 2)
        // Same mile: after the one already added.
        XCTAssertEqual(StopOrder.insertIndex(existing: [40, 120], miles: 40), 1)
        // Not on the road at all: at the end.
        XCTAssertEqual(StopOrder.insertIndex(existing: [40], miles: .infinity), 1)
    }
}
