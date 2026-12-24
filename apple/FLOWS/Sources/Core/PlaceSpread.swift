// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import Foundation

/// How a long list of places is thinned without losing any part of the road
/// (E1). Keeping "the first 40 by miles along" left everything past the
/// first stretch off a 391-mile trip; here every stretch of road keeps its
/// own share, the ones nearest the road first.
enum PlaceSpread {
    /// Miles of road one share covers.
    static let stretchMiles = 40.0
    /// Rows each stretch keeps.
    static let perStretch = 8

    /// The indexes to keep, ascending. `along` and `off` are the miles along
    /// the route and the miles off it of each place; the two arrays match.
    static func keep(
        along: [Double], off: [Double],
        stretchMiles: Double = PlaceSpread.stretchMiles,
        perStretch: Int = PlaceSpread.perStretch
    ) -> [Int] {
        guard along.count == off.count, stretchMiles > 0, perStretch > 0 else { return [] }
        var byStretch: [Int: [Int]] = [:]
        for i in along.indices where along[i].isFinite && off[i].isFinite {
            byStretch[Int((max(along[i], 0) / stretchMiles).rounded(.down)), default: []].append(i)
        }
        var kept: [Int] = []
        for (_, members) in byStretch {
            let nearest = members.sorted {
                off[$0] != off[$1] ? off[$0] < off[$1] : $0 < $1
            }
            kept.append(contentsOf: nearest.prefix(perStretch))
        }
        return kept.sorted()
    }
}
