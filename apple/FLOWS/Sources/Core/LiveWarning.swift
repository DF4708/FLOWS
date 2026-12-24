// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import FlowsBridge
import Foundation

/// The words of the red warning banner (rust/flows-core/src/live_warning.rs).
enum LiveWarning {
    /// Which way and how fast the storm moves, from the NWS motion text.
    /// nil when it is not given.
    static func motion(_ description: String?) -> (towardDegrees: Double, mph: Double)? {
        guard let description, !description.isEmpty else { return nil }
        let v = Array(flows_live_warning_motion(description))
        guard v.count >= 2, v[0].isFinite, v[1].isFinite else { return nil }
        return (v[0], v[1])
    }

    /// "h:mma" in lowercase ("2:15pm"), in the phone's time zone.
    static func clock(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "h:mma"
        return f.string(from: date).lowercased()
    }

    /// "Tornado warning 6 miles ahead, moving northeast at 35mph, shelter
    /// until 2:15pm." Clauses that are not known are left out.
    static func liveLine(
        event: String, wait: Bool, miles: Double?, motion: String?, until: Date?
    ) -> String {
        let m = Self.motion(motion)
        let text = flows_live_warning_line(
            event, wait, miles ?? .nan, m?.towardDegrees ?? .nan, m?.mph ?? .nan,
            until.map(clock) ?? ""
        ).text
        return Self.read(text) ?? event
    }

    /// The bold line under the title when the hazard needs a real building;
    /// nil for the kinds whose own advice stands.
    static func topLine(kind: ShelterPolicy.Kind, vehicle: VehicleShape?) -> String? {
        let code: Int64
        switch kind {
        case .inVehicle: code = 0
        case .anyBuilding: code = 1
        case .sturdyBuilding: code = 2
        case .officialShelter: code = 3
        }
        let shape = vehicle.map { Int64(VehicleShape.allCases.firstIndex(of: $0) ?? -1) } ?? -1
        return read(flows_live_warning_top_line(code, shape).text)
    }

    /// "Going to Library, 2 miles ahead."
    static func chosenLine(name: String, meters: Double?) -> String {
        read(flows_live_warning_chosen_line(name, meters ?? .nan).text) ?? "Going to shelter."
    }

    private static func read(_ text: String) -> String? {
        text == "-" || text.isEmpty ? nil : text
    }
}
