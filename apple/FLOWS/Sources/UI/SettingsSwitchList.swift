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
            "\(trucker ? "Trucker" : "Emergency") radio switches to the nearest weather "
                + "station as you drive"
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
