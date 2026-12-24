// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import CoreLocation
import FlowsBridge
import Foundation

/// A plan as a link someone can send (P5): where from, where to, the stops,
/// and the vehicle limits the sender used. Never a name, plate or contact.
struct SharedPlan: Equatable, Sendable {
    struct Place: Equatable, Sendable {
        var latitude: Double
        var longitude: Double
        var name: String
        var coordinate: CLLocationCoordinate2D {
            CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        }
        init(latitude: Double, longitude: Double, name: String = "") {
            self.latitude = latitude
            self.longitude = longitude
            self.name = name
        }
        init(_ c: CLLocationCoordinate2D, name: String = "") {
            self.init(latitude: c.latitude, longitude: c.longitude, name: name)
        }
    }

    /// nil start = "from where I am".
    var start: Place?
    var end: Place
    var stops: [Place] = []
    var rigHeightMeters: Double?
    var rigWeightLbs: Double?
    var maxGradePercent: Double?
    var avoidHighways: Bool?
    var routeIndex: Int?
}

enum ShareDecode: Equatable, Sendable {
    case plan(SharedPlan)
    case refused(String)
}

enum TripShareLink {
    /// The link for `plan`. Stops that do not fit (20 stops, 2,000
    /// characters) are dropped from the end; `droppedStops` says how many.
    static func encode(_ plan: SharedPlan) -> URL {
        let text = encodedText(plan)
        return URL(string: text.isEmpty ? "flows://plan" : text) ?? URL(string: "flows://plan")!
    }

    /// How many of the plan's stops the link could not carry.
    static func droppedStops(_ plan: SharedPlan) -> Int {
        if case .plan(let back) = decode(encode(plan)) {
            return max(0, plan.stops.count - back.stops.count)
        }
        return plan.stops.count
    }

    private static func encodedText(_ plan: SharedPlan) -> String {
        var nums: [Double] = [
            plan.start?.latitude ?? .nan, plan.start?.longitude ?? .nan,
            plan.end.latitude, plan.end.longitude,
            plan.rigHeightMeters ?? .nan, plan.rigWeightLbs ?? .nan,
            plan.maxGradePercent ?? .nan,
            plan.avoidHighways.map { $0 ? 1 : 0 } ?? .nan,
            plan.routeIndex.map(Double.init) ?? .nan,
        ]
        for s in plan.stops {
            nums.append(s.latitude)
            nums.append(s.longitude)
        }
        let names = [plan.start?.name ?? "", plan.end.name] + plan.stops.map(\.name)
        let column = RustTextColumn(names)
        return column.with { joined, lens, _ in
            nums.lent { n in
                flows_share_encode(n, joined, lens, Int64(names.count), Int64(plan.stops.count))
                    .text
            }
        }
    }

    static func decode(_ url: URL) -> ShareDecode {
        let link = url.absoluteString
        let v = Array(flows_share_decode(link))
        guard let status = v.first else { return .refused(refusal(5)) }
        guard status == 0 else { return .refused(refusal(Int(status))) }
        guard v.count >= 11 else { return .refused(refusal(5)) }
        let head = Array(v[1...9])
        let stopCount = Int(v[10])
        guard stopCount >= 0, v.count >= 11 + 2 * stopCount else { return .refused(refusal(5)) }
        let raw = flows_share_names(link).text
        let names = raw == "-" ? [] : raw.split(separator: "\u{1F}", omittingEmptySubsequences: false).map(String.init)
        func name(_ i: Int) -> String { i < names.count ? names[i] : "" }
        var plan = SharedPlan(
            start: head[0].isNaN || head[1].isNaN
                ? nil : .init(latitude: head[0], longitude: head[1], name: name(0)),
            end: .init(latitude: head[2], longitude: head[3], name: name(1)))
        plan.rigHeightMeters = head[4].isNaN ? nil : head[4]
        plan.rigWeightLbs = head[5].isNaN ? nil : head[5]
        plan.maxGradePercent = head[6].isNaN ? nil : head[6]
        plan.avoidHighways = head[7].isNaN ? nil : head[7] != 0
        plan.routeIndex = head[8].isNaN ? nil : Int(head[8])
        for i in 0..<stopCount {
            plan.stops.append(
                .init(latitude: v[11 + 2 * i], longitude: v[12 + 2 * i], name: name(2 + i)))
        }
        return .plan(plan)
    }

    /// Plain words for each refusal code.
    private static func refusal(_ code: Int) -> String {
        switch code {
        case 1: return "This link is from a different version of FLOWS."
        case 2: return "This link is too long to trust."
        case 3: return "This link has a place that is not on the map."
        case 4: return "This link has too many stops."
        default: return "This link is not a FLOWS trip."
        }
    }
}
