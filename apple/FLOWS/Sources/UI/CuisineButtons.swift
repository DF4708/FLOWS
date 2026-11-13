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

/// Food: a search box over the food along the road.
/// Empty, the cuisine buttons show; with words, only the matching places do.
struct FoodSearchBlock: View {
    @EnvironmentObject private var model: AppModel
    let route: PlannedRoute
    /// Meal timing is on: what is found sorts under Breakfast, Lunch and Dinner.
    var mealTimed = false
    @State private var text = ""
    /// The words last sent to look along the road.
    @State private var asked = ""
    @State private var listening = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                TextField("Search food on this road", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .scaledFont(.caption)
                    .onSubmit { asked = text.trimmingCharacters(in: .whitespaces) }
                    .onChange(of: text) { _, new in
                        if new.trimmingCharacters(in: .whitespaces).isEmpty { asked = "" }
                    }
                #if os(iOS)
                    Button {
                        guard !listening else { return }
                        listening = true
                        VoiceReply.shared.listenForDictation { transcript in
                            listening = false
                            guard let transcript, !transcript.isEmpty else { return }
                            text = transcript
                            asked = transcript.trimmingCharacters(in: .whitespaces)
                        }
                    } label: {
                        Image(systemName: listening ? "mic.fill" : "mic")
                            .foregroundStyle(listening ? Theme.cta : Color.secondary)
                            .frame(minWidth: 32, minHeight: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Say what to eat")
                #endif
            }
            if asked.isEmpty {
                CuisineButtons { category in
                    text = category.rawValue
                    asked = category.rawValue
                }
            }
            // Nothing is looked up until a cuisine is picked or a name is typed.
            if !asked.isEmpty {
                if mealTimed {
                    MealListsView(route: route, search: asked)
                } else {
                    PlaceListView(kind: .food, route: route, search: asked)
                }
            }
        }
    }
}
