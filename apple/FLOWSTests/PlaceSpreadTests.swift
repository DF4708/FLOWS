// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import XCTest

/// D-G: a long trip's place list used to keep the first 40 rows by miles
/// along, so Milwaukee to Superior (391 mi) showed nothing past mile 165.
final class PlaceSpreadTests: XCTestCase {

    /// A seeded, repeatable 391-mile route with places scattered along it:
    /// 1,200 of them, most clustered in the first 60 miles (a big city at
    /// the start), the rest spread out to the end.
    private func scatter() -> (along: [Double], off: [Double]) {
        var state: UInt64 = 0x5EED_0391
        func next() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 11) / Double(1 << 53)
        }
        var rows: [(Double, Double)] = []
        for i in 0..<1200 {
            let along = i < 600 ? next() * 60 : next() * 391
            rows.append((along, next() * 5))
        }
        rows.sort { $0.0 < $1.0 }
        return (rows.map(\.0), rows.map(\.1))
    }

    func testPlacesAppearFromStartToEndOfALongRoute() {
        let (along, off) = scatter()
        let kept = PlaceSpread.keep(along: along, off: off)
        XCTAssertFalse(kept.isEmpty)
        // Every 40-mile stretch of the 391 miles keeps rows.
        for stretch in 0..<10 {
            let inStretch = kept.filter {
                Int(along[$0] / PlaceSpread.stretchMiles) == stretch
            }
            XCTAssertFalse(inStretch.isEmpty, "no row in stretch \(stretch)")
            XCTAssertLessThanOrEqual(inStretch.count, PlaceSpread.perStretch)
        }
        // The far end is reached, not cut at mile 165.
        XCTAssertGreaterThan(kept.map { along[$0] }.max() ?? 0, 380)
        // Ascending, so the list still reads in driving order.
        XCTAssertEqual(kept, kept.sorted())
    }

    func testEachStretchKeepsItsNearestToTheRoad() {
        let along = [1.0, 2.0, 3.0, 45.0, 46.0]
        let off = [4.0, 0.5, 2.0, 3.0, 1.0]
        XCTAssertEqual(PlaceSpread.keep(along: along, off: off, perStretch: 2), [1, 2, 3, 4])
    }

    func testAShortRouteLosesNothing() {
        let along = [0.5, 3.0, 9.0]
        XCTAssertEqual(PlaceSpread.keep(along: along, off: [1, 1, 1]), [0, 1, 2])
    }

    func testMismatchedOrNonFiniteInputKeepsNothingWrong() {
        XCTAssertEqual(PlaceSpread.keep(along: [1], off: []), [])
        XCTAssertEqual(PlaceSpread.keep(along: [.nan, 5], off: [1, 1]), [1])
    }
}
