// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import FlowsBridge
import Foundation

/// Which stops a Trip Options list recommends first (owner, 2026-11-16). A
/// small screen shows the top three rows, so the order is the
/// recommendation. The rules are in rust/flows-core/src/stop_picks.rs; this
/// is their Swift face.
enum StopPicks {
    /// Where a fuel station sits in the stretch the tank can cover.
    enum Band: Int, Sendable {
        /// Near where the stretch starts.
        case green = 1
        /// Near the yellow line, not after it.
        case yellow = 2
        /// After the yellow line, not after the red one.
        case red = 3
    }

    /// What the rules know about one stop. Unknown numbers are nil.
    struct Row: Sendable {
        var milesAlong: Double
        var milesOff: Double
        /// 0 none, 1 a travel center, 2 a large family stop.
        var worth: Double = 0
        /// Times the driver picked this brand before.
        var picks: Int = 0
        var stars: Double?
        var reviews: Int?
        /// 1 to 5 on the $ scale.
        var costTier: Int?
        /// Known to be closed right now; a place with no hours on file is not.
        var closed = false

        fileprivate var numbers: [Double] {
            [
                milesAlong, milesOff, worth, Double(picks), stars ?? .nan,
                reviews.map(Double.init) ?? .nan, costTier.map(Double.init) ?? .nan,
                closed ? 1 : 0,
            ]
        }
    }

    /// The stretch a fuel list looks at, in miles along the road. A line the
    /// plan does not have (the tank reaches the end) is nil.
    struct FuelWindow: Equatable, Sendable {
        var from: Double
        var yellow: Double?
        var red: Double?
    }

    /// The stretch for a plan: from the last chosen fuel stop (or the
    /// driver's place) to the next red line.
    static func fuelWindow(hereMile: Double, endMile: Double, stops: [Double], plan: FuelPlan?) -> FuelWindow {
        let (window, _) = fuelOrder(
            hereMile: hereMile, endMile: endMile, budget: nil, stops: stops, plan: plan, rows: [])
        return window
    }

    /// The fuel list in the order to show it, with each station's band.
    /// Stations before the last fuel stop or past the red line are left out.
    static func fuelOrder(
        hereMile: Double, endMile: Double, budget: Double?, stops: [Double], plan: FuelPlan?,
        rows: [Row]
    ) -> (window: FuelWindow, order: [(index: Int, band: Band)]) {
        // The bridge must never see an empty buffer: NaN fills stand for none.
        let stopNumbers = stops.isEmpty ? [Double.nan] : stops
        var marks: [Double] = []
        for point in plan?.points ?? [] {
            marks.append(point.mile)
            marks.append(point.colour == .red ? 1 : 0)
        }
        if marks.isEmpty { marks = [.nan, .nan] }
        let numbers = rows.isEmpty ? Row(milesAlong: .nan, milesOff: .nan).numbers : rows.flatMap(\.numbers)
        let answer = Array(
            stopNumbers.lent { s in
                marks.lent { m in
                    numbers.lent { r in
                        flows_stop_fuel_order(hereMile, endMile, budget ?? .nan, s, m, r)
                    }
                }
            })
        guard answer.count >= 3 else { return (FuelWindow(from: hereMile), []) }
        let window = FuelWindow(
            from: answer[0], yellow: answer[1].isFinite ? answer[1] : nil,
            red: answer[2].isFinite ? answer[2] : nil)
        var order: [(index: Int, band: Band)] = []
        var at = 3
        while at + 1 < answer.count {
            let index = Int(answer[at])
            if rows.indices.contains(index), let band = Band(rawValue: Int(answer[at + 1])) {
                order.append((index, band))
            }
            at += 2
        }
        return (window, order)
    }

    /// Any other list in the order to show it: row indexes, best first.
    static func rank(budget: Double?, rows: [Row]) -> [Int] {
        guard !rows.isEmpty else { return [] }
        let answer = Array(rows.flatMap(\.numbers).lent { flows_stop_rank(budget ?? .nan, $0) })
        let order = answer.map { Int($0) }.filter { rows.indices.contains($0) }
        return order.count == rows.count ? order : Array(rows.indices)
    }

    /// 2 for a large family stop (Buc-ee's), 1 for a travel center (Love's,
    /// Pilot and the like), 0 for any other station.
    static func fuelWorth(_ name: String) -> Double {
        name.isEmpty ? 0 : flows_stop_fuel_worth(name)
    }

    /// The driver's usual cost tier from past picks (tier to times picked);
    /// nil with fewer than three picks.
    static func usualCost(_ picks: [Int: Int]) -> Double? {
        let pairs = picks.filter { $0.value > 0 }.sorted { $0.key < $1.key }
        guard !pairs.isEmpty else { return nil }
        let tiers = pairs.map { Double($0.key) }
        let counts = pairs.map { Double($0.value) }
        let usual = tiers.lent { t in counts.lent { c in flows_stop_usual_cost(t, c) } }
        return usual.isFinite ? usual : nil
    }

    /// How many rows a list shows before it scrolls: three on a phone, more
    /// where the screen has room for the list and the road together.
    static func rowsInView(screen: CGSize) -> Int {
        let short = min(screen.width, screen.height)
        if short < 500 { return 3 }
        return short < 900 ? 5 : 7
    }
}

/// What FLOWS learns from the stops the driver adds (owner, 2026-11-16):
/// which restaurants, fuel stations, hotels and the like are picked, and
/// what they cost on the $ scale. The lists put the driver's usual picks
/// near the top.
///
/// It is behaviour, so it is sealed on this device (SecureBehaviorStore) and
/// "Erase everything FLOWS has learned" clears it.
@MainActor
final class StopHabits: ObservableObject {
    static let shared = StopHabits()

    struct Stored: Codable, Equatable {
        /// List kind, then place key, then times picked.
        var picks: [String: [String: Int]] = [:]
        /// List kind, then cost tier, then times picked.
        var tiers: [String: [String: Int]] = [:]
    }

    /// The most places remembered for one kind of list; the least picked
    /// goes first.
    static let maxPlaces = 200

    @Published private(set) var stored: Stored
    private let url: URL

    init(directory: URL? = nil) {
        let dir =
            directory
            ?? (try? FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask,
                appropriateFor: nil, create: true))
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        url = dir.appendingPathComponent("flows_stop_habits.json")
        stored = SecureBehaviorStore.load(Stored.self, from: url) ?? Stored()
    }

    /// A place's name as the key it is counted under: lower-case words with
    /// the store number and the marks dropped, so every "Love's #412" counts
    /// as one Love's.
    nonisolated static func key(_ name: String) -> String {
        name.lowercased()
            .filter { $0 != "'" && $0 != "\u{2019}" }
            .split { !$0.isLetter }
            .joined(separator: " ")
    }

    /// The driver added this place from a list of `kind`.
    func picked(kind: PlaceKind, name: String, costTier: Int?) {
        let key = Self.key(name)
        guard !key.isEmpty else { return }
        let list = "\(kind)"
        var places = stored.picks[list] ?? [:]
        places[key, default: 0] += 1
        if places.count > Self.maxPlaces,
            let least = places.filter({ $0.key != key }).min(by: { ($0.value, $0.key) < ($1.value, $1.key) })
        {
            places[least.key] = nil
        }
        stored.picks[list] = places
        if let costTier, (1...5).contains(costTier) {
            stored.tiers[list, default: [:]]["\(costTier)", default: 0] += 1
        }
        SecureBehaviorStore.save(stored, to: url)
    }

    /// Times the driver picked this place's brand from a list of `kind`.
    func picks(kind: PlaceKind, name: String) -> Int {
        stored.picks["\(kind)"]?[Self.key(name)] ?? 0
    }

    /// The driver's usual cost tier for `kind`; nil until three picks.
    func usualCost(kind: PlaceKind) -> Double? {
        var counts: [Int: Int] = [:]
        for (tier, n) in stored.tiers["\(kind)"] ?? [:] {
            if let t = Int(tier) { counts[t] = n }
        }
        return StopPicks.usualCost(counts)
    }

    func erase() {
        stored = Stored()
        SecureBehaviorStore.shred(url)
    }
}

/// The order of a Trip Options list, from what is known about each place.
@MainActor
enum StopRanking {
    /// What a rating provider said about one place.
    struct Facts: Equatable, Sendable {
        var stars: Double?
        var reviews: Int?
        var costTier: Int?
        /// Open or closed right now, when a provider said.
        var isOpen: Bool?
        /// Open or closed and until when, and the weekly hours behind it:
        /// what a meal list reads to judge a meal hours ahead.
        var status: OpenStatus?
        var weekly: OpenHours.Weekly?
    }

    /// The lists that are put in recommended order; the rest stay in road order.
    static func ranks(_ kind: PlaceKind) -> Bool {
        kind == .fuel || kind == .food || kind == .hotels || kind == .showers
    }

    /// A place's special worth: a fuel stop by its name, and a shower anyone
    /// can use (a truck stop) ahead of a members-only gym or a campground
    /// whose showers are for its campers.
    private static func worth(_ place: AlongPlace, kind: PlaceKind) -> Double {
        switch kind {
        case .fuel: StopPicks.fuelWorth(place.name)
        case .showers: place.icon == .gym || place.icon == .camp ? 0 : 1
        default: 0
        }
    }

    /// How many places at the top of a list are asked about by name.
    static let askedAbout = 6

    static func row(_ place: AlongPlace, kind: PlaceKind, facts: Facts?) -> StopPicks.Row {
        StopPicks.Row(
            milesAlong: place.milesAlong, milesOff: place.milesFromRoute,
            worth: worth(place, kind: kind),
            picks: StopHabits.shared.picks(kind: kind, name: place.name),
            stars: facts?.stars, reviews: facts?.reviews,
            costTier: facts?.costTier ?? BrandKnowledge.costTier(name: place.name),
            closed: facts?.isOpen == false)
    }

    /// `places` best first for `kind`; road order for a kind that is not ranked.
    static func ranked(_ places: [AlongPlace], kind: PlaceKind, facts: [String: Facts]) -> [AlongPlace] {
        guard ranks(kind), places.count > 1 else { return places }
        let rows = places.map { row($0, kind: kind, facts: facts[$0.id]) }
        return StopPicks.rank(budget: StopHabits.shared.usualCost(kind: kind), rows: rows).map { places[$0] }
    }

    /// Stars, review counts and cost for the places at the top of a list,
    /// asked together. A place no provider knows is left out.
    static func facts(for places: [AlongPlace]) async -> [String: Facts] {
        await withTaskGroup(of: (String, Facts?).self) { group in
            for place in places.prefix(askedAbout) {
                let (id, name, at) = (place.id, place.name, place.coordinate)
                // The place's own clock, as its row uses: read on this
                // device's clock, a place in another zone ranked as open
                // while its row said closed.
                let zone = place.mapItem.timeZone?.secondsFromGMT()
                group.addTask {
                    guard
                        let info = await RatingsProvider.info(
                            name: name, latitude: at.latitude, longitude: at.longitude,
                            secondsFromGMT: zone),
                        let open = Optional(info.status?.isOpen ?? info.isOpenNow),
                        info.rating != nil || info.price != nil || open != nil
                    else { return (id, nil) }
                    let tier = info.price.map { RatingsAndCost.costTier(yelpPrice: $0, rating: info.rating) }
                    var weekly = info.weekly
                    if weekly?.secondsFromGMT == nil { weekly?.secondsFromGMT = zone }
                    return (
                        id,
                        Facts(
                            stars: info.rating, reviews: info.reviews, costTier: tier, isOpen: open,
                            status: info.status, weekly: weekly)
                    )
                }
            }
            var out: [String: Facts] = [:]
            for await (id, facts) in group { if let facts { out[id] = facts } }
            remember(out)
            return out
        }
    }

    /// What the lists learned a short while ago, by place. A list opened
    /// again starts from it, so it comes up in the order it had: without it
    /// the first look and the next one asked about different top rows and
    /// showed two orders (seen 2026-11-17). Kept in memory only, and only
    /// for a while: open or closed goes stale.
    private static var learned: [String: (facts: Facts, at: Date)] = [:]
    static let rememberedSeconds: TimeInterval = 20 * 60
    private static let rememberedMost = 600

    static func remember(_ known: [String: Facts], now: Date = Date()) {
        for (id, facts) in known { learned[id] = (facts, now) }
        guard learned.count > rememberedMost else { return }
        learned = learned.filter { now.timeIntervalSince($0.value.at) < rememberedSeconds }
        // Still too many inside the time: the oldest go.
        if learned.count > rememberedMost {
            let keep = learned.sorted { $0.value.at > $1.value.at }.prefix(rememberedMost)
            learned = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
        }
    }

    static func remembered(for places: [AlongPlace], now: Date = Date()) -> [String: Facts] {
        var out: [String: Facts] = [:]
        for place in places {
            if let known = learned[place.id], now.timeIntervalSince(known.at) < rememberedSeconds {
                out[place.id] = known.facts
            }
        }
        return out
    }
}
