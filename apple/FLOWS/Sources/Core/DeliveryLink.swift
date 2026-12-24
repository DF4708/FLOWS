// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import FlowsBridge
import Foundation

/// One place to deliver to.
struct DeliveryDrop: Equatable, Sendable {
    let latitude: Double
    let longitude: Double
    /// Never empty: a drop with no name in the link is "Stop 1", "Stop 2", …
    let name: String
}

/// A delivery a dispatcher sends as a `flows://delivery` link.
/// Never the driver's name, plate or position.
struct Delivery: Equatable, Sendable {
    let drops: [DeliveryDrop]  // 1...12, in order
    let dockPhone: String?  // "+14145550123" style, or nil
}

enum DeliveryDecode: Equatable, Sendable {
    case delivery(Delivery)
    case refused(String)
}

enum DeliveryLink {
    static func decode(_ url: URL) -> DeliveryDecode {
        let link = url.absoluteString
        let v = Array(flows_delivery_decode(link))
        guard let status = v.first else { return .refused(refusal(5)) }
        guard status == 0 else { return .refused(refusal(Int(status))) }
        guard v.count >= 4 else { return .refused(refusal(5)) }
        let count = Int(v[1])
        guard count >= 1, v.count >= 2 + 2 * count else { return .refused(refusal(5)) }
        let names = flows_delivery_names(link).text
            .split(separator: "\u{1F}", omittingEmptySubsequences: false).map(String.init)
        let drops = (0..<count).map { i in
            let sent = i < names.count ? names[i] : "-"
            return DeliveryDrop(
                latitude: v[2 + 2 * i], longitude: v[3 + 2 * i],
                name: sent == "-" || sent.isEmpty ? "Stop \(i + 1)" : sent)
        }
        let phone = flows_delivery_phone(link).text
        return .delivery(Delivery(drops: drops, dockPhone: phone.isEmpty ? nil : phone))
    }

    /// True when a trip that ends at (latitude, longitude) ends at this drop.
    static func reached(_ drop: DeliveryDrop, endLatitude: Double, endLongitude: Double) -> Bool {
        flows_delivery_drop_reached(endLatitude, endLongitude, drop.latitude, drop.longitude)
    }

    /// Plain words for each refusal code.
    private static func refusal(_ code: Int) -> String {
        switch code {
        case 1: return "This link is from a different version of FLOWS."
        case 2: return "This link is too long to trust."
        case 3: return "This link has a place that is not on the map."
        case 4: return "This link has too many stops."
        case 6: return "This link has a phone number FLOWS cannot use."
        default: return "This link is not a FLOWS delivery."
        }
    }
}
