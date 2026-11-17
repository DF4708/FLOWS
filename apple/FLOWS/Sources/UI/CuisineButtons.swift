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
        BalancedRowsLayout(minItemWidth: 96, spacing: GoldenLive.gap(6)) {
            ForEach(FoodCategory.allCases) { category in
                Button {
                    onPick(category)
                } label: {
                    Text(category.rawValue)
                        .scaledFont(size: 13, weight: .semibold)
                        .lineLimit(1)
                        .goldenPadding(.horizontal, 8)
                        .goldenPadding(.vertical, 2)
                        .background(Capsule().fill(Color.black.opacity(0.6)))
                        .foregroundStyle(Color.white)
                        .goldenFrame(maxWidth: .infinity, minHeight: 34)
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
    @EnvironmentObject private var stage: PlannerStageModel
    let route: PlannedRoute
    /// Meal timing is on: what is found sorts under Breakfast, Lunch and Dinner.
    var mealTimed = false
    @State private var text = ""
    /// The words last sent to look along the road.
    @State private var asked = ""
    @State private var listening = false

    var body: some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(8)) {
            // A cuisine button was pressed: the search box is not needed
            // (owner, 2026-11-16). The pick shows with an X back to the buttons.
            if FoodCategory(rawValue: asked) != nil {
                HStack(spacing: GoldenLive.gap(6)) {
                    Text(asked)
                        .scaledFont(size: 14, weight: .bold)
                    Spacer(minLength: 4)
                    Button {
                        text = ""
                        asked = ""
                    } label: {
                        CloseGlyph(tint: .primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Pick another kind of food")
                }
            } else {
                HStack(spacing: GoldenLive.gap(6)) {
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
                                .goldenFrame(minWidth: 32, minHeight: 32)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Say what to eat")
                    #endif
                }
            }
            if asked.isEmpty {
                CuisineButtons { category in
                    text = category.rawValue
                    asked = category.rawValue
                }
            }
            // Nothing is looked up until a cuisine is picked or a name is typed.
            if !asked.isEmpty {
                if mealTimed, !stage.ovals.isEmpty {
                    MealListsView(route: route, search: asked)
                } else {
                    // A short trip passes no meal time: three empty meals
                    // hid every place that was asked for (seen with Pizza
                    // on an 80 minute trip). The plain list shows instead.
                    if mealTimed {
                        Text("No meal time is on this trip. Here is every match on this road.")
                            .scaledFont(.caption2).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    PlaceListView(kind: .food, route: route, search: asked)
                }
            }
        }
        // The card tucks into its icon when left alone for ten seconds and
        // this view goes with it. What was asked is kept beside the lit
        // button, so the list is there again when the card comes back
        // (seen lost on the phone, 2026-11-16).
        .onAppear {
            if asked.isEmpty, !stage.foodSearch.isEmpty {
                text = stage.foodSearch
                asked = stage.foodSearch
            }
        }
        .onChange(of: asked) { _, new in stage.foodSearch = new }
    }
}
