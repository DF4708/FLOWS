// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import SwiftUI

/// The kinds of food as flag buttons (P10). The driving screen's food card
/// and the Trip Options food block both draw them from here.
struct CuisineButtons: View {
    let onPick: (FoodCategory) -> Void

    var body: some View {
        // Even rows, never one button alone on the last; a cuisine with a
        // country wears its flag, the others a small drawn picture of the
        // food. The word sits on a dark pill so it reads over either.
        BalancedRowsLayout(minItemWidth: 96, spacing: 6) {
            ForEach(FoodCategory.allCases) { category in
                Button {
                    onPick(category)
                } label: {
                    Text(category.rawValue)
                        .scaledFont(size: 13, weight: .semibold)
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.black.opacity(0.6)))
                        .foregroundStyle(Color.white)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background(CuisineFlag(category: category))
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(Theme.fill(0.12), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Food with Meal timing off: a search box over the food along the road.
/// Empty, the cuisine buttons show; with words, only the matching places do.
struct FoodSearchBlock: View {
    @EnvironmentObject private var model: AppModel
    let route: PlannedRoute
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Search food on this road", text: $text)
                .textFieldStyle(.roundedBorder)
                .scaledFont(.caption)
            if text.trimmingCharacters(in: .whitespaces).isEmpty {
                CuisineButtons { category in
                    Task { await model.poi.chooseFood(category, aheadOf: model.effectivePosition) }
                }
            }
            PlaceListView(kind: .food, route: route, filter: text)
        }
    }
}
