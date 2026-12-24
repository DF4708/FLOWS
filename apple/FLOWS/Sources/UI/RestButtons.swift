// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import SwiftUI

/// Rest stops: two buttons, Visitor Centers and Campgrounds, over the rest
/// stops along the road (owner, 2026-11-17). With neither pressed the rest
/// stops show as before: a plain highway rest area is not a visitor center.
/// Pressing one shows that kind alone and lights the button; pressing it
/// again goes back.
struct RestSearchBlock: View {
    @EnvironmentObject private var stage: PlannerStageModel
    let route: PlannedRoute

    static let picks: [PlaceKind] = [.visitorCenters, .campgrounds]

    static func word(_ kind: PlaceKind) -> String {
        kind == .campgrounds ? "Campgrounds" : "Visitor Centers"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
            // Both buttons stay in view; the pressed one is lit. Pressing it
            // again goes back to the rest stops, pressing the other switches.
            // (A name-and-X row here repeated the list's own title.)
            HStack(spacing: GoldenLive.gap(6)) {
                ForEach(Self.picks, id: \.self) { kind in
                    let lit = stage.restPick == kind
                    Button {
                        stage.restPick = lit ? nil : kind
                    } label: {
                        HStack(spacing: GoldenLive.gap(4)) {
                            Image(systemName: PlaceListView.headerSymbol(kind))
                                .accessibilityHidden(true)
                            Text(Self.word(kind))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .scaledFont(size: 13, weight: .semibold)
                        .foregroundStyle(lit ? Theme.cta : Color.primary)
                        .goldenFrame(maxWidth: .infinity, minHeight: 34)
                        .background(Capsule().fill(Theme.fill(lit ? 0.14 : 0.05)))
                        .overlay(
                            Capsule().stroke(
                                lit ? Theme.cta : Theme.fill(0.12), lineWidth: lit ? 1.5 : 1)
                        )
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(lit ? .isSelected : [])
                    .accessibilityHint(lit ? "Press again for the rest stops" : "")
                }
            }
            PlaceListView(kind: stage.restPick ?? .rest, route: route)
                .id(stage.restPick)
        }
    }
}
