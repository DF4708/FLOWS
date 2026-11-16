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
import MapKit

/// Stops along the corridor, from Apple Maps (MKLocalSearch) — ranked by
/// POIRanking so results are ahead of the vehicle, on-corridor, and ordered
/// the way a driver decides:
///   Food → cuisine category first, then soonest-reachable restaurants.
///   Gas  → remembered fuel type (electric/gas/diesel), stations ranked by
///          fill cost + detour time (cheaper fuel justifies a longer detour).
@MainActor
final class POIService: ObservableObject {
    enum Kind: String, CaseIterable, Identifiable {
        case gas = "Fuel"
        case food = "Food"
        case stores = "Stores"
        case tourist = "Tourist"
        case rest = "Rest"
        case hotel = "Hotels"
        case medical = "Medical"
        case shelter = "Shelter"
        case gyms = "Gyms"
        // Trucker-mode kinds.
        case shower = "Showers"
        case truckParking = "Truck parking"
        case parking = "Parking"
        case weighStation = "Weigh station"
        var id: String { rawValue }

        var symbol: String {
            switch self {
            case .gas: return "fuelpump.fill"
            case .food: return "fork.knife"
            case .stores: return "bag.fill"
            case .tourist: return "star.fill"
            case .rest: return "chair.lounge.fill"
            case .hotel: return "bed.double.fill"
            case .medical: return "cross.case.fill"
            case .shelter: return "house.lodge.fill"
            case .gyms: return "dumbbell.fill"
            case .shower: return "shower.fill"
            case .truckParking: return "truck.box.fill"
            case .parking: return "parkingsign"
            case .weighStation: return "scalemass.fill"
            }
        }

        /// The bottom-bar button sets per mode.
        static let standardKinds: [Kind] = [
            .gas, .food, .stores, .rest, .parking,
            .hotel, .gyms, .medical, .shelter,
        ]
        // Stores sits before hotel/food so it never scrolls out of first view
        // on the wider trucker bar (it was technically present but off-screen).
        static let truckerKinds: [Kind] = [
            .gas, .shower, .truckParking, .weighStation,
            .stores, .rest, .hotel, .food, .medical,
            .shelter,
        ]
    }

    /// Category constraint per kind — review finding: the natural-language
    /// query alone let MKLocalSearch return name matches ("Hospital Bar &
    /// Grill" for Medical). Rest areas and shelters have no MK category, so
    /// those stay query-only.
    private static func poiFilter(for kind: Kind, fuel: FuelType?) -> MKPointOfInterestFilter? {
        switch kind {
        case .gas:
            return MKPointOfInterestFilter(
                including: fuel == .electric ? [.evCharger] : [.gasStation])
        case .food:
            return MKPointOfInterestFilter(
                including: [.restaurant, .cafe, .bakery, .foodMarket])
        case .stores:
            // No category filter: retail spans MK categories inconsistently
            // (AutoZone ≠ .store; some chains carry no category at all), and
            // the [.store, .foodMarket] filter silently dropped Best Buy /
            // AutoZone / Publix. The brand-augmented queries constrain instead.
            return nil
        case .tourist:
            // No category filter: state parks and historic sites come back
            // as plain parks or with no category at all, and the filter hid
            // every one of them. `isAttraction` keeps the real attractions.
            return nil
        case .medical:
            return MKPointOfInterestFilter(including: [.hospital, .pharmacy])
        case .hotel:
            return MKPointOfInterestFilter(including: [.hotel])
        case .shower:
            // No category filter: travel centers are tagged inconsistently
            // (some .gasStation, some .store, some nothing), and the filter
            // silently dropped the very truck stops that HAVE showers. The
            // brand-and-term queries constrain instead.
            return nil
        case .parking:
            return MKPointOfInterestFilter(including: [.parking])
        case .gyms:
            return MKPointOfInterestFilter(including: [.fitnessCenter])
        case .rest, .shelter, .truckParking, .weighStation:
            // No MK category models rest areas, shelters, truck parking, or
            // weigh stations.
            return nil
        }
    }

    /// Kind → offline shard group byte(s) (PlacesStore stays Kind-agnostic).
    static func shardGroups(for kind: Kind) -> Set<UInt8>? {
        let bits = kind.policy.shard_groups
        guard bits != 0 else { return nil }  // not in the dataset
        return Set((0..<32).filter { bits & (1 << $0) != 0 }.map { UInt8($0) })
    }

    /// Kind → everyday-cache category. nil = not remembered: tourist stops
    /// and the trucker-specific kinds aren't everyday habits near home.
    static func everydayCategory(for kind: Kind) -> EverydayCategory? {
        switch kind {
        case .gas: return .fuel
        case .food: return .food
        case .stores: return .stores
        case .rest: return .rest
        case .shelter: return .shelter
        case .medical: return .medical
        case .hotel: return .hotels
        case .gyms: return .gyms
        // Repeat-visit stop types ARE habits: a trucker returns to the same
        // shower and the same overnight parking, a commuter to the same
        // garage. Their taps used to be dropped on the floor.
        case .shower: return .showers
        case .truckParking, .parking: return .parking
        // Genuinely not habits, and deliberately still excluded: an
        // attraction is somewhere you go ONCE (frequency would rank the
        // place you've already seen above the one you haven't), and a weigh
        // station is a legal obligation, not a preference — "learning" it
        // would just re-suggest a mandatory stop as if it were a choice.
        case .tourist, .weighStation: return nil
        }
    }

    /// A ranked result row for the list card.
    struct RankedPOI: Identifiable {
        let id = UUID()
        let item: MKMapItem
        let aheadMeters: CLLocationDistance
        let detourMeters: CLLocationDistance
        /// Fuel $/unit or hotel $/night, when a source is available.
        let pricePerUnit: Double?
        /// Public review rating 0…5 (hotels/food), when a source is available.
        var rating: Double? = nil
        /// Cost tier 1–5 ("$"…"$$$$$", income-anchored), when known.
        var costTier: Int? = nil
        /// Trucker shower availability (brand table).
        var showers: ShowerAvailability = .unknown
        /// Open right now (Yelp hours, when a key is configured).
        var isOpenNow: Bool? = nil
        /// Open or closed and until when; nil with no hours on file.
        var openStatus: OpenStatus? = nil
        /// The place's phone number as written, when one is known.
        var phone: String? = nil
        /// The provider's business page (Yelp requires the link).
        var businessURL: URL? = nil
        /// Who supplied the stars or $ (`RatingsProvider.credit`) — nil
        /// when they are FLOWS's own brand-table tier.
        var ratingCredit: String? = nil
        /// Parking only: true = costs money, false = free, nil = unknown.
        var parkingFee: Bool? = nil
        /// Shelter only: plain-words type ("Storm shelter", "Flood shelter",
        /// "Cooling center", "Emergency shelter").
        var shelterType: String? = nil
        /// True when pricePerUnit is a REAL posted price (CRE/TomTom), not
        /// a state-average estimate — the HUD only headlines real prices.
        var isLivePrice = false
        /// How far the row's distance can be trusted as a route fact.
        var placement: Placement = .onRoute
    }

    /// What a row's distance means. Only a ranked row knows how far AHEAD a
    /// stop is and what the detour costs; the others know a straight line.
    enum Placement {
        /// Ranked along the route: miles ahead, detour minutes.
        case onRoute
        /// Straight-line miles from the vehicle (the nearest ER, a
        /// remembered stop before the search confirms it).
        case straightLine
        /// Nothing ranked on the route; the nearest hits around it, shown
        /// so the driver isn't told none exist — but not on the route.
        case offRoute
    }

    @Published private(set) var results: [RankedPOI] = []
    @Published var activeKind: Kind?
    @Published private(set) var isSearching = false
    @Published private(set) var emptyResultMessage: String?
    /// Row the driver tapped — map zooms to it; Add Stop targets it.
    @Published var selected: RankedPOI?
    /// Tourist star the driver tapped — opens the stop's detail card
    /// (kept separate from `selected`, which auto-picks the first result
    /// after every search; the card must only appear on a real tap).
    @Published var touristDetail: RankedPOI?

    /// Food flow: category picker shown before searching.
    @Published var pendingFoodChoice = false
    @Published var activeFoodCategory: FoodCategory?

    /// Stores flow: category picker (Grocery/Electronics/…) before searching.
    @Published var pendingStoreChoice = false
    @Published var activeStoreCategory: StoreCategory?

    /// Gas flow: fuel type persisted after the first choice (Settings gear
    /// can change it later); nil = never chosen → prompt once.
    @Published var pendingFuelChoice = false
    @Published var fuelType: FuelType? {
        didSet {
            UserDefaults.standard.set(fuelType?.rawValue, forKey: Self.fuelTypeKey)
        }
    }

    /// Long-haul mode (Trucker route option): fuel searches favor truck
    /// stops (Loves / Pilot / Flying J / TA), the allowed detour range grows
    /// (savings justify distance on long hauls), and the fill size reflects
    /// a long-haul tank so price dominates the cost model.
    @Published var truckerMode = false

    /// Monotonic search id — see the generation guard in `search()`.
    private var searchGeneration = 0

    /// Where the driver was when the last search started — the everyday
    /// cache's lookup-context (start cell) for habit correlation.
    private var lastSearchPosition: CLLocationCoordinate2D?

    /// What counts as shelter from whatever is actually happening — set by
    /// AppModel from ShelterPolicy. Ordinary open buildings for weather you
    /// wait out indoors, real shelters only when the hazard needs one.
    var shelterQueries: () -> [String] = { ShelterPolicy.Kind.anyBuilding.searchQueries }

    /// Station-level price source — nil prices until a licensed feed
    /// (GasBuddy / OPIS) is wired in; the cost model then uses fleet averages
    /// for comparability and the UI shows "price unavailable".
    var priceProvider: (MKMapItem, FuelType) -> Double? = { _, _ in nil }
    /// Async LIVE station price (TomTom when keyed) — overrides the estimate.
    var livePriceProvider: (CLLocationCoordinate2D, FuelType) async -> Double? = { _, _ in nil }

    /// Hotel review/price source — publicly available ratings need a
    /// licensed places feed (Yelp Fusion / Google Places); until wired,
    /// hotel ranking degrades to closest-to-corridor (POIRanking.rankHotels
    /// treats unknowns as neutral).
    var hotelInfoProvider: (MKMapItem) -> (rating: Double?, nightly: Double?) = { _ in (nil, nil) }

    private static let fuelTypeKey = "flows.fuelType"

    private var routePath: POIRanking.RoutePath?
    private var corridor: [CLLocationCoordinate2D] = []
    /// Bundled per-location shower table (1,505 OSM truck stops).
    /// `static let` (lazy, once) — as stored `let`s these four decoded
    /// ~160 KB of JSON on the main thread during APP LAUNCH (POIService is an
    /// eager AppModel property); now they parse on the first shower lookup.
    private static let showerTable = ShowerAvailability.LocationTable.loadBundled()
    /// Verified city-keyed shower counts (scraped chain store pages).
    // VERIFIED per-city shower counts, one table per chain (scraped from each
    // brand's own store data) — kept separate so a Love's hit never matches a
    // Pilot city key. Pilot/Flying J + Love's + TA/Petro are all verified now.
    private static let cityShowers = ShowerAvailability.CityTable.loadBundled()
    private static let lovesShowers = ShowerAvailability.CityTable.loadBundled(
        resource: "loves_city_showers")
    private static let taShowers = ShowerAvailability.CityTable.loadBundled(
        resource: "ta_petro_city_showers")

    init() {
        fuelType = UserDefaults.standard.string(forKey: Self.fuelTypeKey)
            .flatMap(FuelType.init(rawValue:))
    }

    func beginCorridorSearch(along route: PlannedRoute) {
        let part = RouteService.corridorPartition(of: route.route.polyline, everyMeters: 30_000)
        corridor = part.samples
        // Full-resolution path for ahead/detour ranking (decimated to ~1500
        // points so nearest() stays sub-millisecond).
        let poly = route.route.polyline
        var coords = poly.coordinateList
        let step = Int(flows_places_route_decimation_step(Int64(coords.count)))
        if step > 1 {
            coords = stride(from: 0, to: coords.count, by: step).map { coords[$0] }
        }
        routePath = POIRanking.RoutePath(coords: coords)
    }

    func reset() {
        corridor = []
        routePath = nil
        aheadTask?.cancel()
        warm = []
        clearResults()
    }

    /// Entry point for the HUD buttons. Food and first-time Gas divert into
    /// their category pickers; everything else searches immediately.
    func request(_ kind: Kind, aheadOf position: CLLocationCoordinate2D?) async {
        // BUTTON ISOLATION: pressing any button clears every other kind's
        // submenu, category state, and title — nothing bleeds across.
        // Bump the generation FIRST: an in-flight search from the previous
        // tap must not repopulate results (and re-zoom the map) behind the
        // freshly opened category picker.
        searchGeneration += 1
        // The search this one replaces leaves isSearching alone (it is no
        // longer the current one), so it is cleared here: Fuel, then Food
        // while fuel was still out, spun over the Food picker until some
        // later search ended. A search started below sets it again.
        isSearching = false
        pendingFoodChoice = false
        pendingFuelChoice = false
        pendingStoreChoice = false
        activeFoodCategory = nil
        activeStoreCategory = nil
        results = []
        selected = nil
        touristDetail = nil
        emptyResultMessage = nil
        // A list the driver opened never waits behind one started on a guess.
        aheadTask?.cancel()
        switch kind {
        case .food:
            activeKind = kind
            pendingFoodChoice = true
        case .stores:
            activeKind = kind
            pendingStoreChoice = true
        default:
            activeKind = kind
            if let words = searchWords(for: kind) {
                await search(kind, queries: words.queries, fuel: words.fuel, aheadOf: position)
            } else {
                pendingFuelChoice = true  // first run only; persisted after
            }
        }
    }

    /// The words one kind is searched by, and its fuel. nil for a kind that
    /// asks the driver first: Food and Stores open their pickers, and Fuel
    /// asks once which fuel.
    private func searchWords(for kind: Kind) -> (queries: [String], fuel: FuelType?)? {
        switch kind {
        case .food, .stores:
            return nil
        case .tourist:
            // Notable stops along the way: parks, monuments, museums —
            // Mammoth Cave shows up on the Louisville→Nashville corridor.
            return (Self.touristQueries, nil)
        case .gas:
            return fuelType.map { (fuelQueries($0), $0) }
        case .rest:
            // State/county rest areas AND commercial stops: MKLocalSearch
            // names official areas "rest area" / "welcome center" / "service
            // plaza" depending on the state — search all three.
            // (Trucker parking/scales have their own buttons — mixing
            // "truck parking" here surfaced CAT Scales as rest areas.)
            // Owner 2026-11-13: official State rest areas, public roadside
            // restrooms, and known public places where an RV, a truck or a
            // family can stop and stretch (restrooms and/or overnight
            // parking); Buc-ee's and Love's are examples. No Amtrak, no
            // paid parking.
            return (
                [
                    "rest area", "welcome center", "service plaza", "public restroom",
                    "Buc-ee's", "Love's Travel Stop",
                ], nil
            )
        case .hotel:
            // Plain lodging queries — the category filter guarantees hotels;
            // truck-friendliness comes from ranking bias, not the query (the
            // old "motel truck parking" phrasing conflicted with the
            // hotel-only filter and returned NOTHING).
            return (["hotel", "motel"], nil)
        case .medical:
            // Emergencies don't care about direction of travel: the list
            // leads with the ABSOLUTE nearest ER, wide radius.
            return (["emergency room hospital", "urgent care"], nil)
        case .shelter:
            // Government-recognized public refuge only: the alert-specific
            // Whatever the hazard actually calls for (ShelterPolicy), each
            // term its own search — MKLocalSearch matches a query as a
            // PHRASE, so a string of them finds nothing. Private noise
            // (animal shelters, service offices) is name-filtered after.
            return (shelterQueries(), nil)
        case .gyms:
            return (["gym", "fitness center"], nil)
        case .shower:
            return (
                [
                    "truck stop", "travel center",
                    "Love's Travel Stop", "Pilot Travel Center",
                    "Flying J", "TA Travel Center", "Petro",
                ], nil
            )
        case .truckParking:
            // Legal overnight parking: truck stops, official rest areas, and
            // the signed ramp/weigh-station lots states allow.
            // "truck parking" alone found nothing between Madison and
            // Milwaukee (2026-11-16) while two truck stops stood on the way:
            // the stops and rest areas are asked for by name as well.
            return (["truck parking", "rest area truck parking", "truck stop", "rest area"], nil)
        case .parking:
            return (["parking", "free parking"], nil)
        case .weighStation:
            return (["weigh station", "truck scales CAT scale"], nil)
        }
    }

    // MARK: - Loading ahead

    /// The kind the stop-button presses are kept under in the choice log (one
    /// of the stores the erase button empties).
    static let buttonPickKind = "driveStop"

    /// A stop button was pressed by the driver (not by Siri or by the app
    /// itself): counted, so the button pressed most can be loaded ahead.
    func noteButtonPress(_ kind: Kind) {
        guard let rank = Kind.allCases.firstIndex(of: kind) else { return }
        ChoiceLogStore.shared.record(
            kind: Self.buttonPickKind, options: [.init(shownRank: rank, chosen: true)])
    }

    /// One answer kept from a search started ahead.
    private struct Warm {
        var query: String
        var kind: Kind
        var fuel: FuelType?
        var center: CLLocationCoordinate2D
        var at: Date
        var items: [MKMapItem]
    }

    private var warm: [Warm] = []
    private var aheadTask: Task<Void, Never>?
    /// An answer started ahead is used for this long and this near. The
    /// search box is tens of miles wide, so a mile or two off changes
    /// nothing the driver would see.
    private static let warmSeconds = 300.0
    private static let warmMeters = 3_000.0
    /// At most this many searches are spent on a guess: the map allows only
    /// so many a minute, and the list the driver does open needs them.
    private static let aheadQueries = 3

    private func warmHits(
        _ query: String, kind: Kind, fuel: FuelType?, center: CLLocationCoordinate2D
    ) -> [MKMapItem]? {
        let now = Date()
        warm.removeAll { now.timeIntervalSince($0.at) > Self.warmSeconds }
        return warm.first {
            $0.query == query && $0.kind == kind && $0.fuel == fuel
                && POIRanking.meters($0.center, center) <= Self.warmMeters
        }?.items
    }

    /// The stop list this driver opens most starts loading before its button
    /// is pressed (owner, 2026-11-15): the searches nearest the vehicle are
    /// asked now and kept for a few minutes, so the first rows are there at
    /// the press. Nothing starts unless one button passes the confidence
    /// rule (rust/flows-core/src/preload.rs), a drive is on, no list is
    /// open, and Low Data is off. A kind that asks first has nothing to load.
    func loadLikelyAhead(of position: CLLocationCoordinate2D?) {
        guard routePath != nil, activeKind == nil, !NetworkPath.shared.isLowData,
            let center = position ?? corridor.first,
            let rank = ChoiceLogStore.shared.log.likelyRank(
                kind: Self.buttonPickKind, of: Kind.allCases.count),
            let words = searchWords(for: Kind.allCases[rank])
        else { return }
        let kind = Kind.allCases[rank]
        let regionMeters = kind.policy.region_meters
        aheadTask?.cancel()
        aheadTask = Task(priority: .utility) { [weak self] in
            for query in words.queries.prefix(Self.aheadQueries) {
                guard let self, !Task.isCancelled else { return }
                if self.warmHits(query, kind: kind, fuel: words.fuel, center: center) != nil { continue }
                let request = MKLocalSearch.Request()
                request.naturalLanguageQuery = query
                request.resultTypes = .pointOfInterest
                request.pointOfInterestFilter = Self.poiFilter(for: kind, fuel: words.fuel)
                request.region = MKCoordinateRegion(
                    center: center,
                    latitudinalMeters: regionMeters, longitudinalMeters: regionMeters)
                guard let hits = await Self.pacedLocalSearchResult(request), !Task.isCancelled else {
                    return
                }
                self.warm.append(
                    Warm(
                        query: query, kind: kind, fuel: words.fuel, center: center, at: Date(),
                        items: hits))
            }
        }
    }

    /// The tourist button's queries — also the per-route count's. One subject
    /// each: MapKit answers a run of words ("tourist attraction landmark
    /// museum") with nothing at all, and "national park monument" with the
    /// national parks of Colorado wherever it was asked — so between Madison
    /// and Milwaukee the search found no stop to add (owner, 2026-10-01).
    private static let touristQueries = ["museum", "state park", "zoo", "historic site"]

    /// Whether a map hit is a place worth a detour as a tourist stop: a
    /// museum, zoo, aquarium, amusement park, national park, landmark or
    /// monument — or a park its name says is a state or national one (city
    /// parks and playgrounds share the park category).
    nonisolated static func isAttraction(_ item: MKMapItem) -> Bool {
        let name = (item.name ?? "").lowercased()
        let namedAttraction =
            [
                "state park", "state forest", "state natural area",
                "national", "historic", "monument", "museum", "zoo",
                "aquarium", "landmark", "memorial",
                "lighthouse", "falls", "waterfall", "cave", "cavern", "battlefield",
                "garden", "botanical", "arboretum", "castle", "observatory", "recreation area",
                "provincial park", "county park", "natural area", "nature preserve", "nature center",
                "scenic", "overlook", "historic site", "historic district", "gorge", "canyon",
                "dunes", "lake park",
            ]
            .contains { name.contains($0) }
            || " \(name) ".contains(" fort ")
        guard let category = item.pointOfInterestCategory else { return namedAttraction }
        switch category {
        case .museum, .zoo, .aquarium, .amusementPark, .nationalPark:
            return true
        case .park:
            return namedAttraction
        default:
            // Newer systems' landmark categories, read by name so older ones
            // still build.
            let raw = category.rawValue.lowercased()
            return raw.contains("landmark") || raw.contains("monument")
                || raw.contains("castle") || raw.contains("fortress")
        }
    }

    /// Attractions near ONE route's own road, for the tourist order on the
    /// choice cards: the tourist button's queries, box and spread of search
    /// points, run along that route WITHOUT touching the results card. The
    /// pins follow the highlighted route, and counting them handed the
    /// tapped card the most stops, so it jumped to the top of the list.
    /// nil when a search could not be done (throttled twice, offline): an
    /// unknown, never a zero — a stored 0 was never counted again and sank
    /// that route in the tourist order.
    func touristCount(along route: PlannedRoute) async -> Int? {
        let samples = RouteService.corridorPartition(
            of: route.route.polyline, everyMeters: 30_000
        ).samples
        let centerCap = Int(flows_places_search_center_cap(Int64(Self.touristQueries.count)))
        // Start, middle and END, like the button: the even spread stopped at
        // the midpoint, so a route with its parks in the last third counted 0.
        let centers = POIRanking.endToEndPicks(count: samples.count, cap: centerCap)
            .map { samples[$0] }
        let policy = Kind.tourist.policy
        var found: [MKMapItem] = []
        for center in centers {
            for query in Self.touristQueries {
                let request = MKLocalSearch.Request()
                request.naturalLanguageQuery = query
                request.resultTypes = .pointOfInterest
                request.pointOfInterestFilter = Self.poiFilter(for: .tourist, fuel: nil)
                request.region = MKCoordinateRegion(
                    center: center,
                    latitudinalMeters: policy.region_meters,
                    longitudinalMeters: policy.region_meters)
                guard let items = await Self.pacedLocalSearchResult(request) else { return nil }
                found.append(contentsOf: items)
                if Task.isCancelled { return nil }
            }
        }
        // The same offline supplement the button's sweep merges in.
        if let groups = Self.shardGroups(for: .tourist) {
            for center in centers {
                for p in await PlacesStore.shared.places(
                    near: center, groups: groups, radiusMeters: policy.region_meters)
                {
                    let item = MKMapItem(placemark: MKPlacemark(coordinate: p.coordinate))
                    item.name = p.name
                    found.append(item)
                }
            }
        }
        let places = dedupIndices(found, locationOnly: policy.location_dedup)
            .map { found[$0] }
            .filter(Self.isAttraction)
            .map(\.placemark.coordinate)
        // Within a worthwhile detour (40 km) of the route.
        return places.filter { place in
            samples.contains { POIRanking.meters($0, place) < 40_000 }
        }.count
    }

    /// Siri's add-a-stop search: the same corridor sweep as the buttons,
    /// but for ONE named place or chain ("Starbucks", "Buc-ee's",
    /// "Yellowstone"), returning candidates nearest-first WITHOUT touching
    /// the results card — Siri adds the best match directly, so no
    /// published state may change under a live search.
    func namedStops(
        _ term: String,
        aheadOf position: CLLocationCoordinate2D?
    ) async -> [MKMapItem] {
        var centers: [CLLocationCoordinate2D] = position.map { [$0] } ?? []
        let ahead = corridorAhead(of: position)
        centers.append(
            contentsOf: POIRanking.centerPicks(count: ahead.count, cap: SearchLimits.namedCenters)
                .map { ahead[$0] })
        var found: [MKMapItem] = []
        for center in centers.prefix(SearchLimits.namedCenters) {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = term
            request.resultTypes = .pointOfInterest
            request.region = MKCoordinateRegion(
                center: center,
                latitudinalMeters: SearchLimits.namedRegionMeters,
                longitudinalMeters: SearchLimits.namedRegionMeters)
            found.append(contentsOf: await Self.pacedLocalSearch(request))
            if found.count >= SearchLimits.namedEnoughHits { break }
        }
        // Prefer places whose NAME carries the asked words — MKLocalSearch
        // fills sparse areas with same-category lookalikes (a Starbucks
        // query in ranch country returns any cafe). Lookalikes stay as the
        // fallback: Siri speaks the real name back, so nothing is added
        // silently under a wrong label.
        let named = found.filter { BrandKnowledge.askedName(term, matches: $0.name ?? "") }
        let candidates = named.isEmpty ? found : named
        let unique = dedupIndices(candidates, locationOnly: false).map { candidates[$0] }
        guard let from = position else { return unique }
        return POIRanking.byDistance(unique.map(\.placemark.coordinate), from: from, limit: unique.count)
            .map { unique[$0.index] }
    }

    /// Food category chosen from the picker.
    func chooseFood(_ category: FoodCategory, aheadOf position: CLLocationCoordinate2D?) async {
        pendingFoodChoice = false
        activeFoodCategory = category
        await search(.food, queries: [category.searchQuery], aheadOf: position)
    }

    /// Store category chosen from the picker.
    func chooseStore(_ category: StoreCategory, aheadOf position: CLLocationCoordinate2D?) async {
        pendingStoreChoice = false
        activeStoreCategory = category
        await search(.stores, queries: category.searchQueries, aheadOf: position)
    }

    /// Fuel type chosen (first run or from Settings).
    func chooseFuel(_ fuel: FuelType, aheadOf position: CLLocationCoordinate2D?) async {
        pendingFuelChoice = false
        fuelType = fuel
        await search(.gas, queries: fuelQueries(fuel), fuel: fuel, aheadOf: position)
    }

    /// One fuel-query builder (was copy-pasted in request() and chooseFuel()).
    /// In trucker mode, truck stops ride along as their OWN queries:
    /// MKLocalSearch matches a query as a phrase, and the old run-on
    /// "truck stop gas station Loves Pilot Flying J TA" matched nothing on
    /// the corridor — the list fell back to Love's stations 549 miles away.
    private func fuelQueries(_ fuel: FuelType) -> [String] {
        truckerMode && fuel != .electric
            ? [fuel.searchQuery, "truck stop", "travel center"]
            : [fuel.searchQuery]
    }

    /// One MKLocalSearch with the throttle handled: MapKit rejects rapid
    /// bursts (MKError.loadingThrottled) and the old bare `try?` swallowed
    /// that into "no results" — a 15-request sweep (5 centers x 3 queries)
    /// could come back completely empty and the card said "none found ahead"
    /// with pharmacies in plain sight. Retries once after the throttle
    /// window and paces successive calls.
    private static func pacedLocalSearch(_ request: MKLocalSearch.Request) async -> [MKMapItem] {
        await pacedLocalSearchResult(request) ?? []
    }

    /// `pacedLocalSearch`, telling "nothing here" ([], MapKit's
    /// placemarkNotFound) from a search that could not be done (nil).
    private static func pacedLocalSearchResult(_ request: MKLocalSearch.Request) async -> [MKMapItem]? {
        for attempt in 0..<2 {
            do {
                let response = try await MKLocalSearch(request: request).start()
                // Small gap between burst requests keeps MapKit's limiter happy.
                try? await Task.sleep(for: .milliseconds(120))
                return response.mapItems
            } catch {
                let mk = (error as? MKError)?.code
                if mk == .placemarkNotFound { return [] }
                if attempt == 0, mk == .loadingThrottled {
                    try? await Task.sleep(for: .seconds(2))
                    continue
                }
                return nil
            }
        }
        return nil
    }

    private func search(
        _ kind: Kind, queries: [String], fuel: FuelType? = nil,
        aheadOf position: CLLocationCoordinate2D?
    ) async {
        activeKind = kind
        // Generation guard: a rapid same-kind re-tap starts a NEWER search;
        // the superseded one must neither clear the shared isSearching flag
        // mid-flight nor repopulate stale results behind a fresh picker.
        searchGeneration += 1
        let gen = searchGeneration
        isSearching = true
        emptyResultMessage = nil
        selected = nil
        touristDetail = nil
        defer { if gen == searchGeneration { isSearching = false } }

        // INSTANT-FIRST: inside the learned everyday circle, the stops the
        // driver already uses appear immediately (most-used first) while the
        // network searches run; the fresh results merge in below.
        lastSearchPosition = position
        let category = Self.everydayCategory(for: kind)
        // Truck parking shares the parking habit store with car parking: a
        // remembered campus garage must not be pinned into a trucker's list.
        let everyday: [RankedPOI] =
            category.map { cat in
                EverydayPlaces.shared.instantResults(in: cat, near: position)
                    .filter { kind != .truckParking || Self.truckCanPark(named: $0.name) }
                    .filter { kind != .shower || Self.showerStop(named: $0.name) }
                    .prefix(SearchLimits.instantRows).map { Self.instantRow(for: $0, from: position) }
            } ?? []
        if !everyday.isEmpty {
            results = everyday
            selected = everyday.first
        }

        var found: [MKMapItem] = []
        // Tourist stops are about the WAY there: the start's own museums
        // filled the list and stopped the sweep before it reached the road
        // (Madison to Milwaukee listed only downtown Madison). They search
        // the corridor alone, every stretch of it.
        let wholeCorridor = kind == .tourist
        var centers: [CLLocationCoordinate2D] = wholeCorridor ? [] : (position.map { [$0] } ?? [])
        // Multi-query kinds probe fewer centers so total request count stays
        // level (3 centers x 3 queries ≈ 5 centers x 1 query + change).
        // Tourist stops take five stretches of road, so the middle of the
        // drive is searched as well as its ends.
        let centerCap = wholeCorridor ? 5 : Int(flows_places_search_center_cap(Int64(queries.count)))
        // Spread centers EVENLY along the remaining corridor (a GA→WI route
        // used to search only near the start — hotels 800 mi ahead never
        // appeared).
        let ahead = corridorAhead(of: position)
        // Tourist stops reach the END too: the even spread stopped a stride
        // short of it, and Madison to Milwaukee never searched Milwaukee.
        let picks =
            wholeCorridor
            ? POIRanking.endToEndPicks(count: ahead.count, cap: centerCap)
            : POIRanking.centerPicks(count: ahead.count, cap: centerCap)
        centers.append(contentsOf: picks.map { ahead[$0] })
        // What this kind does differently (rust/flows-core places.rs): hotels
        // and stores cluster in towns OFF the highway, parks sit well off the
        // interstate and ERs matter at any range, so each searches its own
        // box size; the same policy names the fallbacks and decorations below.
        let policy = kind.policy
        let regionMeters = policy.region_meters
        var asked = 0
        var unanswered = 0
        var sweep = Sweep(
            kind: kind, queries: queries, fuel: fuel, position: position, gen: gen,
            everyday: everyday, category: category, centers: centers, centerCap: centerCap)
        // Nearest first (owner, 2026-11-15): the vehicle's own surroundings
        // are searched first, and their rows show as soon as they answer.
        // The stretches farther on, then hours and live prices, fill in after.
        var shownFirst = false
        searchLoop: for center in centers.prefix(centerCap) {
            for query in queries {
                let request = MKLocalSearch.Request()
                request.naturalLanguageQuery = query
                request.resultTypes = .pointOfInterest
                request.pointOfInterestFilter = Self.poiFilter(for: kind, fuel: fuel)
                request.region = MKCoordinateRegion(
                    center: center,
                    latitudinalMeters: regionMeters, longitudinalMeters: regionMeters)
                // nil is a search that could not be done, not an empty one.
                asked += 1
                // An answer started ahead for this spot is used as it is.
                let kept = warmHits(query, kind: kind, fuel: fuel, center: center)
                let answer: [MKMapItem]?
                if let kept { answer = kept } else { answer = await Self.pacedLocalSearchResult(request) }
                if let hits = answer {
                    found.append(contentsOf: hits)
                } else {
                    unanswered += 1
                }
                // Multi-center x multi-query can reach 15 requests; enough
                // raw hits means later centers only add far-away duplicates
                // (not for tourist stops, where later centers are the point).
                if !wholeCorridor, found.count >= SearchLimits.enoughHits { break searchLoop }
                if gen != searchGeneration { return }  // superseded mid-sweep
                if !shownFirst, !found.isEmpty {
                    shownFirst = true
                    await publish(sweep, found: found, early: true)
                    if gen != searchGeneration { return }
                }
            }
        }
        // OFFLINE-FIRST supplement: FLOWS's own FSQ OS Places shards (7.5M US
        // POIs, Apache 2.0, keyless). Results merge with MKLocalSearch's and
        // dedup below removes overlap — with no network, this is the whole
        // list; with network, it fills the chains MKLocalSearch misses.
        if let groups = Self.shardGroups(for: kind) {
            for center in centers.prefix(centerCap) {
                for p in await PlacesStore.shared.places(
                    near: center, groups: groups, radiusMeters: regionMeters)
                {
                    let placemark = MKPlacemark(
                        coordinate: p.coordinate,
                        addressDictionary: [
                            "Street": p.street, "City": p.city,
                        ])
                    let item = MKMapItem(placemark: placemark)
                    item.name = p.name
                    if !p.website.isEmpty { item.url = URL(string: p.website) }
                    found.append(item)
                }
            }
        }

        if gen != searchGeneration { return }
        // Everything the searches found, before the slower hours and prices.
        await publish(sweep, found: found, early: true)
        if gen != searchGeneration { return }
        sweep.asked = asked
        sweep.unanswered = unanswered
        let lateBefore = await OSMHoursLink.shared.lateAnswers
        await publish(sweep, found: found, early: false)
        // The map's hours can come after a row stopped waiting for them.
        // When they do, the same rows are shown once more with the hours.
        // The list is whole by now: the button's spinner stops here, not
        // after the wait (it turned for up to a minute over a full list).
        if gen == searchGeneration { isSearching = false }
        let lateAfter = await OSMHoursLink.shared.settledLateAnswers()
        if lateAfter > lateBefore, gen == searchGeneration {
            await publish(sweep, found: found, early: false)
        }
    }

    /// What one search sweep carries to each showing of its rows.
    private struct Sweep {
        var kind: Kind
        var queries: [String]
        var fuel: FuelType?
        var position: CLLocationCoordinate2D?
        var gen: Int
        var everyday: [RankedPOI]
        var category: EverydayCategory?
        var centers: [CLLocationCoordinate2D]
        var centerCap: Int
        var asked = 0
        var unanswered = 0
    }

    /// Ranks what a sweep has found so far and shows it. An `early` showing
    /// asks no provider for hours or live prices, remembers nothing, and
    /// never blanks the list or says "none found": only the last one may.
    private func publish(_ sweep: Sweep, found: [MKMapItem], early: Bool) async {
        let kind = sweep.kind
        let queries = sweep.queries
        let fuel = sweep.fuel
        let position = sweep.position
        let gen = sweep.gen
        let everyday = sweep.everyday
        let category = sweep.category
        let centers = sweep.centers
        let centerCap = sweep.centerCap
        let asked = sweep.asked
        let unanswered = sweep.unanswered
        let policy = kind.policy
        let regionMeters = policy.region_meters
        // Dedup by name+proximity. Weigh stations dedup by LOCATION alone
        // (~1 km): the same CAT Scale arrives from both queries under name
        // variants ("CAT Scale" / "CAT Scale Company") and showed as
        // duplicate rows.
        var unique = dedupIndices(found, locationOnly: policy.location_dedup).map { found[$0] }
        // Public shelters only: the shelter queries also surface animal/pet
        // shelters and service offices no storm-warned driver can use.
        if kind == .shelter {
            unique = unique.filter { !BrandKnowledge.isShelterNoise(name: $0.name ?? "") }
        }
        // Rest stops: the searches are broad. A parking garage led the list
        // in Madison (2026-11-16), and "public restroom" brought a campus
        // hall and a veterans post. A row stays when its name says rest
        // stop or the map files it as a stopping place.
        if kind == .rest {
            let stops: [MKPointOfInterestCategory] = [
                .restroom, .park, .nationalPark, .campground, .gasStation,
            ]
            unique = unique.filter { item in
                BrandKnowledge.isRestStop(
                    name: item.name ?? "",
                    stopCategory: item.pointOfInterestCategory.map(stops.contains) ?? false)
            }
        }
        // Tourist stops: the searches are broad, so only real attractions
        // stay (a county park or a museum café is not one).
        if kind == .tourist {
            unique = unique.filter(Self.isAttraction)
            // Eight rows over the whole drive: soonest-first alone listed
            // only the starting city's museums.
            if let routePath {
                unique = routePath.spreadAlong(
                    unique.map(\.placemark.coordinate),
                    kind: kind.rustCode, trucker: truckerMode,
                    from: position
                ).map { unique[$0] }
            }
        }
        // Truck parking: a "truck parking" search also finds every car park
        // and campus garage nearby — low-clearance ramps no truck fits.
        if kind == .truckParking {
            unique = unique.filter { Self.truckCanPark(named: $0.name ?? "") }
        }
        // Showers: a "travel center" search also finds every travel agent
        // nearby, and a driver sent there finds no shower.
        if kind == .shower {
            unique = unique.filter { Self.showerStop(named: $0.name ?? "") }
        }

        // Prices/ratings come from main-actor state; the O(items × vertices)
        // ranking hops off the main actor (review finding: it ran during
        // navigation renders and stalled frames on long routes).
        var prices: [Double?]
        var ratings: [Double?]
        var costTiers: [Int?] = unique.map { _ in nil }
        var liveIDs = Set<ObjectIdentifier>()
        var openFlags: [Bool?] = unique.map { _ in nil }
        var businessURLs: [URL?] = unique.map { _ in nil }
        var credits: [String?] = unique.map { _ in nil }
        // Hours and phone for EVERY kind (owner, 2026-11-14: fuel and the
        // rest had none). All asked at once; the request gate bounds them.
        // One after another, a list of twenty waited twenty round trips.
        let infoAsks = (early ? [] : unique).map { item in
            let at = item.placemark.coordinate
            let name = item.name ?? ""
            // The place's own clock: a trip can cross a time zone.
            let zone = item.timeZone?.secondsFromGMT()
            return Task {
                await RatingsProvider.info(
                    name: name, latitude: at.latitude, longitude: at.longitude,
                    secondsFromGMT: zone)
            }
        }
        var infos: [YelpLink.BusinessInfo?] = early ? unique.map { _ in nil } : []
        for ask in infoAsks { infos.append(await ask.value) }
        openFlags = infos.map { $0?.isOpenNow }
        if policy.ratings_lookup {
            // Public reviews + cost: Yelp Fusion when a key is configured
            // (Settings → Keys for extra info); stars/$ hide otherwise.
            // Gyms and shelters ride along for the open-now hours the same
            // lookup carries.
            var r: [Double?] = []
            var t: [Int?] = []
            var open: [Bool?] = []
            var urls: [URL?] = []
            var credit: [String?] = []
            for info in infos {
                if let info {
                    r.append(info.rating)
                    t.append(
                        info.price.map {
                            RatingsAndCost.costTier(yelpPrice: $0, rating: info.rating)
                        })
                    open.append(info.isOpenNow)
                    urls.append(info.url)
                    credit.append(RatingsProvider.credit(for: info))
                } else {
                    r.append(nil)
                    t.append(nil)
                    open.append(nil)
                    urls.append(nil)
                    credit.append(nil)
                }
            }
            ratings = r
            costTiers = t
            openFlags = open
            businessURLs = urls
            credits = credit
            prices =
                kind == .hotel
                ? unique.map { self.hotelInfoProvider($0).nightly }
                : unique.map { _ in nil }
        } else {
            var p: [Double?] = []
            // Never a blank price column: before the driver has picked a
            // fuel type, gas rows price as regular gasoline (the estimate is
            // already labeled "est." in the UI); the pick refines, it does
            // not reveal.
            let pricingFuel = fuel ?? (kind == .gas ? .gas : nil)
            // Every station's live price is asked for at once (the request
            // gate still bounds them): one after another, the list waited
            // a round trip per station before it showed.
            var live: [Int: Double] = [:]
            if let fuel, !early {
                // One task per station, all started before any is awaited.
                let asks = unique.map { item in
                    let at = item.placemark.coordinate
                    return Task { @MainActor in await self.livePriceProvider(at, fuel) }
                }
                for (i, ask) in asks.enumerated() {
                    if let price = await ask.value { live[i] = price }
                }
            }
            for (i, item) in unique.enumerated() {
                var value = pricingFuel.flatMap { self.priceProvider(item, $0) }
                if let real = live[i] {
                    value = real  // real station price wins over the estimate
                    liveIDs.insert(ObjectIdentifier(item))
                }
                p.append(value)
            }
            prices = p
            ratings = unique.map { _ in nil }
        }
        // The ranking runs off the main actor on plain values (points and
        // names); the map items stay here and the rows are built back on
        // this side.
        let order = await Self.rank(
            unique.map(\.placemark.coordinate), names: unique.map(\.name),
            kind: kind, prices: prices, ratings: ratings, fuel: fuel,
            position: position, path: routePath, trucker: truckerMode)
        var ranked = order.map { row in
            row.straightLine
                ? RankedPOI(
                    item: unique[row.index], aheadMeters: row.aheadMeters, detourMeters: 0,
                    pricePerUnit: nil, placement: .straightLine)
                : RankedPOI(
                    item: unique[row.index], aheadMeters: row.aheadMeters,
                    detourMeters: row.detourMeters,
                    pricePerUnit: prices[row.index], rating: ratings[row.index])
        }
        // Attach cost tiers + shower availability (brand table: Love's /
        // Pilot / TA showers are brand standard unless disproven).
        let tierByName = Dictionary(
            uniqueKeysWithValues:
                zip(unique.map { ObjectIdentifier($0) }, costTiers))
        let openByName = Dictionary(
            uniqueKeysWithValues:
                zip(unique.map { ObjectIdentifier($0) }, openFlags))
        let urlByName = Dictionary(
            uniqueKeysWithValues:
                zip(unique.map { ObjectIdentifier($0) }, businessURLs))
        let creditByName = Dictionary(
            uniqueKeysWithValues:
                zip(unique.map { ObjectIdentifier($0) }, credits))
        ranked = ranked.map { row in
            var r = row
            r.costTier = tierByName[ObjectIdentifier(row.item)] ?? nil
            r.isOpenNow = openByName[ObjectIdentifier(row.item)] ?? nil
            if let at = unique.firstIndex(where: { $0 === row.item }) {
                r.openStatus = infos[at]?.status
            }
            // The map's own number first: it belongs to this very place. A
            // provider finds the place by name, and a namesake down the road
            // has another number (the number changed under the driver's eye).
            if let own = row.item.phoneNumber, !own.isEmpty {
                r.phone = own
            } else if let at = unique.firstIndex(where: { $0 === row.item }) {
                r.phone = infos[at]?.phone
            }
            r.businessURL = urlByName[ObjectIdentifier(row.item)] ?? nil
            r.ratingCredit = creditByName[ObjectIdentifier(row.item)] ?? nil
            r.isLivePrice = liveIDs.contains(ObjectIdentifier(row.item))
            let poiName = row.item.name ?? ""
            // Brand-table prefill: with no ratings key (or no provider
            // listing), national chains still get their known "$" tier.
            if r.costTier == nil, policy.brand_cost_tier {
                r.costTier = BrandKnowledge.costTier(name: poiName)
            }
            // Hotel rows get the chain's own site when MapKit gave none.
            if kind == .hotel, row.item.url == nil {
                row.item.url = BrandKnowledge.website(name: poiName)
            }
            if kind == .parking {
                r.parkingFee = BrandKnowledge.parkingFee(name: poiName)
            }
            if kind == .shelter {
                // Only the FIRST query carries the live warning's intent
                // (shelterQuery() picks it per event); the static probe
                // queries contain the word "storm" and mislabeled every
                // unnamed shelter during floods and heat events.
                r.shelterType = BrandKnowledge.shelterType(
                    name: poiName, query: queries.first ?? "")
            }
            // Gym showers are a brand standard (or a known brand omission);
            // unknown brands say nothing rather than guess.
            if kind == .gyms, let has = BrandKnowledge.gymHasShowers(name: poiName) {
                r.showers = has ? .standard : .none
            }
            if policy.shower_ladder {
                let c = row.item.placemark.coordinate
                // VERIFIED chain data first (each brand's own store data,
                // keyed by the placemark's state+city), then the ladder.
                // Brand-anchored matches on the lowercased name (places.rs
                // `shower_brand`): bare substrings ("ta ", "love") had
                // false-positived on ordinary names like Loveland.
                let brandTable: ShowerAvailability.CityTable? =
                    switch flows_places_shower_brand(row.item.name ?? "") {
                    case 1: Self.cityShowers
                    case 2: Self.lovesShowers
                    case 3: Self.taShowers
                    default: nil
                    }
                // DRIVER REPORT OUTRANKS EVERYTHING — including the verified
                // brand table. The ladder is documented as "driver report →
                // table tag → brand", but the brand-city branch below
                // short-circuited before the report was ever consulted, so a
                // trucker reporting "no showers" at a Pilot was silently
                // overruled by the chain's own data. Someone standing in the
                // building beats a spreadsheet about it.
                if ShowerAvailability.isDisproved(lat: c.latitude, lon: c.longitude) {
                    r.showers = .disproven
                } else if let table = brandTable,
                    let count = table.showers(
                        state: row.item.placemark.administrativeArea,
                        city: row.item.placemark.locality)
                {
                    r.showers = count > 0 ? .standard : .none
                } else {
                    r.showers = ShowerAvailability.forStop(
                        named: row.item.name, lat: c.latitude, lon: c.longitude,
                        table: Self.showerTable)
                }
            }
            return r
        }
        // Fuel's green $ (1–5): stations with live prices ranked against each
        // other, the rest by what the brand usually charges (warehouse clubs
        // and discounters low, the big oil brands high) — so every station
        // shows one (owner, 2026-10-01).
        if kind == .gas {
            let live = BrandMark.comparativeTiers(ranked.map { $0.isLivePrice ? $0.pricePerUnit : nil })
            ranked = zip(ranked, live).map { row, tier in
                var r = row
                if r.costTier == nil {
                    r.costTier = tier ?? BrandMark.mark(for: r.item.name ?? "")?.fuelTier
                }
                return r
            }
        }
        guard gen == searchGeneration, activeKind == kind else { return }  // superseded
        // Never offer a stop that's outside its operating hours (unknown
        // hours stay listed).
        var finalRanked = ranked.filter { $0.isOpenNow != false }
        // ...but for ESSENTIAL categories, never tell a driver "none found" when
        // stations exist and were only filtered out as closed — Yelp hours are
        // frequently stale/wrong, and stranding someone low on fuel at 2am on bad
        // hours data is worse than showing a maybe-closed option. Fall back to the
        // full ranked list (closest first) instead of an empty result.
        if finalRanked.isEmpty, !ranked.isEmpty, policy.closed_fallback {
            finalRanked = ranked
        }
        // If the ahead-only/detour ranking dropped EVERY raw hit (vehicle
        // position quirks, all hits slightly behind, tight detour caps),
        // showing the nearest raw results beats claiming nothing exists.
        // Only hits inside the boxes this sweep searched: MapKit treats the
        // region as a hint and answers a brand query from anywhere, and the
        // fallback once listed Love's stations 549 miles off an 80-mile trip.
        // They're labelled as off the route, never as miles ahead.
        if finalRanked.isEmpty, !unique.isEmpty, let anchor = position ?? centers.first,
            policy.empty_fallback
        {
            let searched = Array(centers.prefix(centerCap))
            let nearby = unique.filter { item in
                searched.contains {
                    POIRanking.meters($0, item.placemark.coordinate) <= regionMeters
                }
            }
            finalRanked = POIRanking.byDistance(
                nearby.map(\.placemark.coordinate), from: anchor,
                limit: SearchLimits.fallbackRows
            )
            .map {
                RankedPOI(
                    item: nearby[$0.index], aheadMeters: $0.meters,
                    detourMeters: 0, pricePerUnit: nil, placement: .offRoute)
            }
        }
        // Medical rule: the ABSOLUTE nearest hospital/ER leads, regardless
        // of route direction — straight-line from the vehicle.
        if policy.nearest_leads, let position {
            // A hospital or ER, not the pharmacy that happens to be closer:
            // any hit leads only when the search found no hospital at all.
            let hospitals = unique.filter {
                let name = ($0.name ?? "").lowercased()
                return $0.pointOfInterestCategory == .hospital || name.contains("hospital")
                    || name.contains("emergency") || name.contains("medical center")
            }
            let pool = hospitals.isEmpty ? unique : hospitals
            if let i = POIRanking.firstNearest(pool.map(\.placemark.coordinate), to: position) {
                let nearest = pool[i]
                let d = POIRanking.meters(nearest.placemark.coordinate, position)
                let top = RankedPOI(
                    item: nearest, aheadMeters: d, detourMeters: 0,
                    pricePerUnit: nil, placement: .straightLine)
                finalRanked = [top] + finalRanked.filter { $0.item !== nearest }
            }
        }
        // Remember what this search found inside the everyday circle (the
        // store ignores everything outside it), then merge: remembered stops
        // stay pinned first, most-used first — except Medical, where the
        // nearest ER must lead and habit never outranks an emergency.
        if let category, !early {
            EverydayPlaces.shared.remember(
                unique.map {
                    let c = $0.placemark.coordinate
                    return (
                        name: $0.name ?? "?", lat: c.latitude, lon: c.longitude,
                        street: $0.placemark.thoroughfare ?? "",
                        city: $0.placemark.locality ?? ""
                    )
                },
                in: category)
        }
        // ...and a remembered stop the fresh search says is CLOSED right now
        // loses its pin (it can still rank normally via the essential-kind
        // fallback above, flagged as maybe-closed).
        let closedKeys = ranked.filter { $0.isOpenNow == false }.map(Self.rowKey)
        // Once ranked results exist, a remembered stop keeps its top pin ONLY
        // when the corridor search confirmed it (real ahead/detour numbers).
        // Unconfirmed remembered stops drop off rather than sit above the
        // ranking with straight-line distances — on a long trip away from
        // home they could be hundreds of miles BEHIND the vehicle.
        if early, finalRanked.isEmpty { return }
        let pinned = Self.pinned(
            policy.habit_pins ? everyday : [], closedKeys: closedKeys,
            rankedKeys: finalRanked.map(Self.rowKey))
        results = Self.merged(everyday: pinned, network: finalRanked)
        // 16: don't yank the camera a second time — keep the driver's current
        // selection when it survived the merge; only reseat when it vanished.
        if let cur = selected, results.contains(where: { $0.id == cur.id }) == false {
            // The fresh row for the same place has a new id: keep the place
            // the driver tapped while the search ran, not the first row.
            let key = Self.rowKey(cur)
            selected = results.first { Self.rowKey($0) == key } ?? results.first
        } else if selected == nil {
            selected = results.first
        }
        if results.isEmpty, !early {
            // Fail closed: when no search got an answer (offline, throttled),
            // "none found" would say there is no shelter or ER ahead.
            emptyResultMessage =
                asked > 0 && unanswered == asked
                ? "Couldn't search right now. Check the connection and try again."
                : kind == .tourist
                    ? "No tourist stops found within a short detour of this route."
                    : "No \(kind.rawValue.lowercased()) found ahead on this route."
            activeKind = nil
        }
    }

    /// A list row for a remembered everyday stop — straight-line distance
    /// until the ranked network row (with real ahead/detour) replaces it.
    private static func instantRow(
        for place: EverydayPlace,
        from position: CLLocationCoordinate2D?
    ) -> RankedPOI {
        let coordinate = CLLocationCoordinate2D(
            latitude: place.latitude,
            longitude: place.longitude)
        let placemark = MKPlacemark(
            coordinate: coordinate,
            addressDictionary: ["Street": place.street, "City": place.city])
        let item = MKMapItem(placemark: placemark)
        item.name = place.name
        let ahead = position.map { POIRanking.meters(coordinate, $0) } ?? 0
        return RankedPOI(
            item: item, aheadMeters: ahead, detourMeters: 0,
            pricePerUnit: nil, placement: .straightLine)
    }

    /// The everyday cache's stable identity for a result row (name + ~220 m
    /// cell) — the same attribute id the store keys entries by.
    private static func rowKey(_ row: RankedPOI) -> String {
        let c = row.item.placemark.coordinate
        return EverydayPlace.attributeID(
            name: row.item.name ?? "?",
            latitude: c.latitude, longitude: c.longitude)
    }

    /// Everyday-first merge: remembered stops lead in most-used order, but
    /// each takes the RICHER network row (price/rating/hours) when the fresh
    /// search found the same place; new finds follow in ranked order.
    private static func merged(
        everyday: [RankedPOI],
        network: [RankedPOI]
    ) -> [RankedPOI] {
        guard !everyday.isEmpty else { return network }
        let keys = RustTextColumn(everyday.map(rowKey) + network.map(rowKey))
        let pairs = keys.with { joined, lens, _ in
            flows_places_merge(joined, lens, Int64(everyday.count), Int64(network.count))
        }
        return stride(from: 0, to: pairs.count, by: 2).map {
            pairs[$0] == 0 ? everyday[Int(pairs[$0 + 1])] : network[Int(pairs[$0 + 1])]
        }
    }

    /// The remembered rows that keep their top pin: none a closed row names
    /// and, once ranked rows exist, only those the corridor search confirmed
    /// (keys compare as strings do; places.rs `pinned_rows`).
    private static func pinned(
        _ everyday: [RankedPOI], closedKeys: [String],
        rankedKeys: [String]
    ) -> [RankedPOI] {
        guard !everyday.isEmpty else { return [] }
        let keys = RustTextColumn(everyday.map(rowKey) + closedKeys + rankedKeys)
        return keys.with { joined, lens, _ in
            flows_places_pinned(
                joined, lens, Int64(everyday.count),
                Int64(closedKeys.count), Int64(rankedKeys.count))
        }.map { everyday[Int($0)] }
    }

    /// Row tap: select the stop on the map AND count the lookup — the
    /// everyday cache ranks by how often each stop is actually used, and the
    /// context (time of day, weekday, start cell) feeds the habit patterns.
    /// Re-apply driver shower reports to the rows on screen, so tapping
    /// "no showers?" updates the list immediately instead of waiting for the
    /// next search.
    func refreshShowerResolution() {
        results = results.map { row in
            var r = row
            let c = row.item.placemark.coordinate
            if ShowerAvailability.isDisproved(lat: c.latitude, lon: c.longitude) {
                r.showers = .disproven
            }
            return r
        }
    }

    func choose(_ ranked: RankedPOI) {
        selected = ranked
        // The CHOICE SET, not just the winner: the rows that were on screen
        // and lost are what make a ranking weight identifiable at all. See
        // ChoiceLog — recorded passively, read by nothing yet.
        if let kind = activeKind {
            ChoiceLogStore.shared.record(
                kind: kind.rawValue,
                options: results.prefix(ChoiceLog.optionsPerEvent).enumerated().map { i, row in
                    ChoiceLog.Option(
                        aheadMiles: row.aheadMeters / 1609.344,
                        detourMiles: row.detourMeters / 1609.344,
                        price: row.pricePerUnit,
                        rating: row.rating,
                        costTier: row.costTier,
                        shownRank: i,
                        chosen: row.id == ranked.id)
                })
        }
        guard let kind = activeKind,
            let category = Self.everydayCategory(for: kind)
        else { return }
        let c = ranked.item.placemark.coordinate
        EverydayPlaces.shared.noteUse(
            name: ranked.item.name ?? "?",
            lat: c.latitude, lon: c.longitude,
            in: category, from: lastSearchPosition)
    }

    /// Route-aware ranking: ahead-only, capped detour, ordered per kind.
    /// nonisolated + async → runs on the global concurrent executor, off the
    /// main actor.
    /// One ranked place, by its index in the list that was ranked.
    private struct RankRow: Sendable {
        let index: Int
        let aheadMeters: CLLocationDistance
        let detourMeters: CLLocationDistance
        /// No route was active: ranked by straight-line distance instead.
        let straightLine: Bool
    }

    private nonisolated static func rank(
        _ points: [CLLocationCoordinate2D], names itemNames: [String?],
        kind: Kind, prices: [Double?], ratings: [Double?],
        fuel: FuelType?, position: CLLocationCoordinate2D?,
        path: POIRanking.RoutePath?, trucker: Bool
    ) async -> [RankRow] {
        guard let path else {
            // No active route (shouldn't happen in nav): fall back to
            // straight-line distance from the vehicle.
            guard let position else { return [] }
            return POIRanking.byDistance(points, from: position, limit: SearchLimits.rankedRows)
                .map {
                    RankRow(
                        index: $0.index, aheadMeters: $0.meters, detourMeters: 0,
                        straightLine: true)
                }
        }
        // Each item pairs with its price and rating; a shorter list drops the
        // items past its end, as zipping them always did.
        let n = min(points.count, prices.count, ratings.count)
        guard n > 0 else { return [] }
        let coords = points.prefix(n)
        let lats = coords.map(\.latitude)
        let lons = coords.map(\.longitude)
        let priceValues = prices.prefix(n).map { $0 ?? 0 }
        let hasPrice = prices.prefix(n).map { UInt8($0 == nil ? 0 : 1) }
        let ratingValues = ratings.prefix(n).map { $0 ?? 0 }
        let hasRating = ratings.prefix(n).map { UInt8($0 == nil ? 0 : 1) }
        let names = RustTextColumn(Array(itemNames.prefix(n)))
        // The vehicle's place along the route, every item's route metrics,
        // the kind's detour cap (hotels, stores, ERs and tourist stops justify
        // longer detours; trucker mode widens them), the kind's ordering —
        // parking by cost tier, stores by rating then brand, hotels by value,
        // a chosen fuel by fill cost plus detour time with a long-haul tank,
        // everything else soonest first — and the row cap: rust/flows-core
        // places.rs `rank_along`, as [item, ahead, detour] triples.
        let rows = names.with { joined, lens, present in
            lats.lent { la in
                lons.lent { lo in
                    priceValues.lent { p in
                        hasPrice.lent { hp in
                            ratingValues.lent { r in
                                hasRating.lent { hr in
                                    path.handle.rank_along(
                                        kind.rustCode, fuel != nil, fuel?.rustCode ?? 0, trucker,
                                        position != nil, position?.latitude ?? 0, position?.longitude ?? 0,
                                        la, lo, p, hp, r, hr, joined, lens, present)
                                }
                            }
                        }
                    }
                }
            }
        }
        return stride(from: 0, to: rows.count, by: 3).map { k in
            RankRow(
                index: Int(rows[k]), aheadMeters: rows[k + 1], detourMeters: rows[k + 2],
                straightLine: false)
        }
    }

    /// Somewhere a truck can park: a truck stop, rest area, travel plaza or
    /// the like, never a car park (rust/flows-core places.rs
    /// `truck_parking_admissible`).
    nonisolated static func truckCanPark(named name: String) -> Bool {
        !name.isEmpty && flows_places_truck_parking_admissible(name)
    }

    /// Somewhere a driver can shower: a truck stop or travel center, never a
    /// travel agent (rust/flows-core places.rs `shower_stop_admissible`).
    nonisolated static func showerStop(named name: String) -> Bool {
        !name.isEmpty && flows_places_shower_stop_admissible(name)
    }

    func clearResults() {
        searchGeneration += 1  // invalidate any in-flight search
        isSearching = false  // ...which no longer clears it (see request)
        results = []
        activeKind = nil
        activeFoodCategory = nil
        activeStoreCategory = nil
        selected = nil
        touristDetail = nil
        emptyResultMessage = nil
        pendingFoodChoice = false
        pendingFuelChoice = false
        pendingStoreChoice = false
    }

    private func corridorAhead(of position: CLLocationCoordinate2D?) -> [CLLocationCoordinate2D] {
        guard let position,
            let nearestIdx = POIRanking.firstNearest(corridor, to: position)
        else { return corridor }
        return Array(corridor[nearestIdx...])
    }
}

extension POIService.Kind {
    /// The kind's position in `allCases` — its declaration order, the code
    /// rust/flows-core places.rs numbers kinds by.
    var rustCode: UInt8 { UInt8(Self.allCases.firstIndex(of: self) ?? 0) }

    /// What the stop search does differently for this kind (places.rs
    /// `kind_policy`): detour caps, box size, shard groups, and which
    /// fallbacks and row decorations apply.
    var policy: FlowsPlacesKindPolicy { flows_places_kind_policy(rustCode) }
}

/// The stop search's row and hit limits, spelled once in places.rs.
private enum SearchLimits {
    static let rankedRows = Int(flows_places_limits().ranked_rows)
    static let instantRows = Int(flows_places_limits().instant_rows)
    static let fallbackRows = Int(flows_places_limits().fallback_rows)
    static let enoughHits = Int(flows_places_limits().search_enough_hits)
    static let namedEnoughHits = Int(flows_places_limits().named_enough_hits)
    static let namedCenters = Int(flows_places_limits().named_centers)
    static let namedRegionMeters = flows_places_limits().named_region_meters
}

/// The hits that survive the result dedup, in order: the first of each name
/// and ~220 m cell, or of each ~1 km cell alone for weigh stations, which
/// arrive under name variants (places.rs `dedup_rows`).
private func dedupIndices(_ items: [MKMapItem], locationOnly: Bool) -> [Int] {
    guard !items.isEmpty else { return [] }
    let names = RustTextColumn(items.map(\.name))
    let coords = items.map(\.placemark.coordinate)
    let lats = coords.map(\.latitude)
    let lons = coords.map(\.longitude)
    let kept = names.with { joined, lens, present in
        lats.lent { la in
            lons.lent { lo in
                flows_places_dedup(locationOnly, joined, lens, present, la, lo)
            }
        }
    }.map { Int($0) }
    // One place the map lists under two names (a station and the brand on
    // its pumps) answers one phone at one spot: one row stays, where the
    // first was, under the name every list keeps (`twinNameWins`).
    var out: [Int] = []
    var seen: [(digits: String, lat: Double, lon: Double, slot: Int)] = []
    for i in kept {
        let digits = (items[i].phoneNumber ?? "").filter(\.isNumber)
        guard digits.count >= 7 else {
            out.append(i)
            continue
        }
        let twin = seen.first {
            $0.digits == digits && abs($0.lat - lats[i]) < 0.003 && abs($0.lon - lons[i]) < 0.003
        }
        if let twin {
            if PlacesAlongRoute.twinNameWins(items[i].name, over: items[out[twin.slot]].name) {
                out[twin.slot] = i
            }
        } else {
            seen.append((digits, lats[i], lons[i], out.count))
            out.append(i)
        }
    }
    return out
}

/// Which POI button a scheduled trip need presses (kept out of
/// TripNeeds.swift so the trip-needs engine compiles headless for tests).
extension TripNeeds.Need {
    var poiKind: POIService.Kind {
        switch self {
        case .fuel: return .gas
        case .food: return .food
        case .rest: return .rest
        }
    }
}
