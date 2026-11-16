// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import SwiftUI

/// One Settings switch: its saved key, its words and where the live value
/// sits on the model. Settings and the walkthrough both draw their list from
/// this one table, so the two never disagree.
@MainActor
struct SettingsSwitchRow: Identifiable {
    let key: String
    let path: ReferenceWritableKeyPath<AppModel, Bool>
    let title: (_ trucker: Bool) -> String
    nonisolated var id: String { key }

    static let all: [SettingsSwitchRow] = [
        SettingsSwitchRow(key: "flows.notifyImminent", path: \.notifyImminent) { _ in
            "Storm and emergency warnings just ahead"
        },
        SettingsSwitchRow(key: "flows.notifyEscalation", path: \.notifyEscalation) { _ in
            "Warn me when my route gets riskier"
        },
        SettingsSwitchRow(key: "flows.voiceAlerts", path: \.voiceAlerts) { _ in
            "Speak alerts and faster-route offers out loud (answer with a plain yes or no)"
        },
        SettingsSwitchRow(key: "flows.notifyFuel", path: \.notifyFuel) { _ in
            "Remind me when to get fuel"
        },
        SettingsSwitchRow(key: "flows.crashDetection", path: \.crashDetectionEnabled) { _ in
            "Ask if I'm OK after a crash (iPhone)"
        },
        SettingsSwitchRow(key: "flows.radioAutoSwitch", path: \.radioAutoSwitch) { trucker in
            "While you listen to weather radio, it picks the closest station as you drive"
        },
    ]
}

/// The list of switches. `binding` says where each one reads and writes: the
/// live model in Settings, the walkthrough's draft in the walkthrough.
struct SettingsSwitchList: View {
    let trucker: Bool
    let binding: (SettingsSwitchRow) -> Binding<Bool>
    /// The walkthrough draws every label in its one option font.
    var uniformFont = false

    var body: some View {
        ForEach(SettingsSwitchRow.all) { row in
            Toggle(isOn: binding(row)) {
                if uniformFont {
                    Text(row.title(trucker)).walkthroughOptionFont()
                } else {
                    Text(row.title(trucker)).scaledFont(.caption)
                }
            }
        }
    }
}

/// Settings, under Vehicle limits: a box truck's box size and the trailer's
/// height. Both feed the low-bridge check (owner, 2026-11-14).
struct VehicleSizeRows: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(BoxSizeWords.metricKey) private var boxMetric = false

    var body: some View {
        if model.vehicleShape == .box {
            HStack {
                Text(BoxSizeWords.label(feet: model.boxTruckLengthFeet, metric: boxMetric))
                    .scaledFont(.caption)
                    .goldenFrame(width: 90, alignment: .leading)
                BoxSizeSlider(lengthFeet: $model.boxTruckLengthFeet)
            }
            if let stands = BoxSizeWords.stands(feet: model.boxTruckLengthFeet) {
                Text(stands)
                    .scaledFont(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        HStack {
            Text(TrailerHeightWords.label(feet: model.trailerHeightFeet))
                .scaledFont(.caption)
                .goldenFrame(width: 90, alignment: .leading)
            Slider(value: $model.trailerHeightFeet, in: 0...14, step: 0.25)
        }
        Text("While towing, low bridges are checked against the taller of the two.")
            .scaledFont(.caption2)
            .foregroundStyle(.secondary)
    }
}

/// A box truck's box length on a slider, in feet or in meters (feet first;
/// owner, 2026-11-14). The length is kept in feet either way, and a length
/// between two rental sizes is checked as the taller one.
struct BoxSizeSlider: View {
    @Binding var lengthFeet: Double
    @AppStorage(BoxSizeWords.metricKey) private var metric = false

    var body: some View {
        let range = TowingLimits.boxLengthRangeFeet
        let shown = min(max(lengthFeet, range.lowerBound), range.upperBound)
        let per = BoxSizeWords.feetPerMeter
        HStack(spacing: GoldenLive.gap(8)) {
            if metric {
                Slider(
                    value: Binding(get: { shown / per }, set: { lengthFeet = $0 * per }),
                    in: (range.lowerBound / per)...(range.upperBound / per), step: 0.25)
            } else {
                Slider(
                    value: Binding(get: { shown }, set: { lengthFeet = $0 }),
                    in: range, step: 1)
            }
            Picker("Unit", selection: $metric) {
                Text("ft").tag(false)
                Text("m").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Box size")
    }
}

enum BoxSizeWords {
    static let metricKey = "flows.boxSizeMetric"
    static let feetPerMeter = 3.28084

    /// "Box 16 ft", "Box 4.9 m", or "Box size" before a size is picked.
    static func label(feet: Double, metric: Bool) -> String {
        guard feet > 0 else { return "Box size" }
        return metric ? "Box \((feet / feetPerMeter).fixed(1)) m" : "Box \(feet.fixed(0)) ft"
    }

    /// "Stands 11'0\" tall", from the rental size this length is checked as.
    static func stands(feet: Double) -> String? {
        TowingLimits.boxTruckSize(lengthFeet: feet).map {
            "Stands " + FilterLimits.feetAndInches(feet: $0.clearanceFeet) + " tall"
        }
    }
}

enum TrailerHeightWords {
    static func label(feet: Double) -> String {
        feet > 0 ? "Trailer " + FilterLimits.feetAndInches(feet: feet) : "Trailer: none"
    }
}
