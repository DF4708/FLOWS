// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import CoreLocation
import XCTest

/// BrandKnowledge — the offline chain-facts table that prefills POI rows
/// when no live ratings provider is keyed: "$" tiers, hotel sites, gym
/// showers, parking fees, and shelter typing.
final class PoiAndCostTests: XCTestCase {

    // Seed tiers across the three tables, case-insensitive, with store
    // numbers and punctuation variants along for the ride.
    func testBrandCostTiers() {
        XCTAssertEqual(BrandKnowledge.costTier(name: "McDonald's"), 1)
        XCTAssertEqual(BrandKnowledge.costTier(name: "McDonalds #4302"), 1)
        XCTAssertEqual(BrandKnowledge.costTier(name: "WENDY'S"), 1)
        XCTAssertEqual(BrandKnowledge.costTier(name: "Chick-Fil-A"), 1)
        XCTAssertEqual(BrandKnowledge.costTier(name: "Waffle House"), 1)
        XCTAssertEqual(BrandKnowledge.costTier(name: "Olive Garden Italian Restaurant"), 2)
        XCTAssertEqual(BrandKnowledge.costTier(name: "Cracker Barrel Old Country Store"), 2)
        XCTAssertEqual(BrandKnowledge.costTier(name: "Texas Roadhouse"), 3)
        XCTAssertEqual(BrandKnowledge.costTier(name: "Outback Steakhouse"), 3)
        XCTAssertEqual(BrandKnowledge.costTier(name: "Walmart Supercenter"), 1)
        XCTAssertEqual(BrandKnowledge.costTier(name: "Dollar General"), 1)
        XCTAssertEqual(BrandKnowledge.costTier(name: "Target"), 2)
        XCTAssertEqual(BrandKnowledge.costTier(name: "CVS Pharmacy"), 2)
        XCTAssertEqual(BrandKnowledge.costTier(name: "Whole Foods Market"), 3)
        XCTAssertEqual(BrandKnowledge.costTier(name: "Motel 6 Nashville"), 1)
        XCTAssertEqual(BrandKnowledge.costTier(name: "Days Inn by Wyndham"), 2)
        XCTAssertEqual(BrandKnowledge.costTier(name: "Holiday Inn Express & Suites"), 3)
        XCTAssertEqual(BrandKnowledge.costTier(name: "Hilton Nashville Downtown"), 4)
        XCTAssertEqual(BrandKnowledge.costTier(name: "The Ritz-Carlton, Atlanta"), 5)
        XCTAssertEqual(BrandKnowledge.costTier(name: "Four Seasons Hotel"), 5)
        XCTAssertEqual(BrandKnowledge.costTier(name: "Waldorf Astoria Chicago"), 5)
        XCTAssertNil(BrandKnowledge.costTier(name: "Mel's Roadside Diner"))
        XCTAssertNil(BrandKnowledge.costTier(name: ""))
    }

    // Precision guards: a brand token counts only as a standalone word run —
    // a longer word that merely starts with the brand never matches — and
    // the LONGEST matching brand wins over any shorter one inside it.
    func testBrandMatchingWordBoundary() {
        XCTAssertNil(BrandKnowledge.costTier(name: "Hiltonia Cafe"))
        XCTAssertNil(BrandKnowledge.costTier(name: "Grand Hiltons Banquet Hall"))
        XCTAssertNil(BrandKnowledge.costTier(name: "Chisholm Trail BBQ"))
        XCTAssertNil(BrandKnowledge.costTier(name: "Targeted Staffing Inc"))
        XCTAssertNil(BrandKnowledge.costTier(name: "Kfcx Logistics"))
        // Longest match wins: the Hampton Inn tier, not the Hilton tier.
        XCTAssertEqual(BrandKnowledge.costTier(name: "Hampton Inn & Suites by Hilton"), 3)
        XCTAssertEqual(BrandKnowledge.costTier(name: "Hilton Garden Inn Memphis"), 3)
    }

    // Hotel chains carry their brand site; non-hotels and non-brands do not.
    func testHotelWebsites() {
        XCTAssertEqual(
            BrandKnowledge.website(name: "Hilton Nashville Downtown")?.host,
            "www.hilton.com")
        XCTAssertEqual(
            BrandKnowledge.website(name: "Motel 6 Amarillo")?.host,
            "www.motel6.com")
        XCTAssertEqual(
            BrandKnowledge.website(name: "Waldorf Astoria Chicago")?.host,
            "www.waldorfastoria.com")
        XCTAssertEqual(
            BrandKnowledge.website(name: "Hampton Inn by Hilton")?.host,
            "www.hilton.com")
        XCTAssertNil(BrandKnowledge.website(name: "Hiltonia Cafe"))
        XCTAssertNil(BrandKnowledge.website(name: "McDonald's"))
        XCTAssertNil(BrandKnowledge.website(name: "Joe's Motor Lodge"))
    }

    // Gym shower table: the national chains where showers are the brand
    // standard say yes; a known no-shower format says no; unknown says nil.
    func testGymShowerTable() {
        for gym in [
            "Planet Fitness", "LA Fitness", "Gold's Gym Downtown",
            "Anytime Fitness", "Crunch Fitness", "24 Hour Fitness",
            "YMCA of Middle Tennessee",
        ] {
            XCTAssertEqual(BrandKnowledge.gymHasShowers(name: gym), true, gym)
        }
        XCTAssertEqual(BrandKnowledge.gymHasShowers(name: "Curves"), false)
        XCTAssertNil(BrandKnowledge.gymHasShowers(name: "Bob's Barbell Club"))
        // Word boundary: a brand fragment inside a longer word is no match.
        XCTAssertNil(BrandKnowledge.gymHasShowers(name: "Crunchy Granola Co"))
    }

    // Parking fee: paid operators and structure words say paid; explicit
    // "free" (and rest areas) says free — and beats structure words; a bare
    // street lot says unknown.
    func testParkingFeeHeuristic() {
        XCTAssertEqual(BrandKnowledge.parkingFee(name: "LAZ Parking"), true)
        XCTAssertEqual(BrandKnowledge.parkingFee(name: "SP+ Parking"), true)
        XCTAssertEqual(BrandKnowledge.parkingFee(name: "Impark Lot 22"), true)
        XCTAssertEqual(BrandKnowledge.parkingFee(name: "Main Street Garage"), true)
        XCTAssertEqual(BrandKnowledge.parkingFee(name: "$5 Event Parking"), true)
        XCTAssertEqual(BrandKnowledge.parkingFee(name: "Paid Public Lot"), true)
        XCTAssertEqual(BrandKnowledge.parkingFee(name: "Free City Lot"), false)
        XCTAssertEqual(BrandKnowledge.parkingFee(name: "Free Parking Garage"), false)
        XCTAssertEqual(BrandKnowledge.parkingFee(name: "I-40 Rest Area"), false)
        XCTAssertEqual(BrandKnowledge.parkingFee(name: "Park & Ride North"), false)
        XCTAssertNil(BrandKnowledge.parkingFee(name: "Elm Street Lot"))
        // Word boundary: "Freeport" is not "free".
        XCTAssertNil(BrandKnowledge.parkingFee(name: "Freeport Municipal Lot"))
    }

    // Shelter typing: the name decides first, the query second, and the
    // general case falls back to "Emergency shelter".
    func testShelterTypeInference() {
        XCTAssertEqual(
            BrandKnowledge.shelterType(name: "Smithville Tornado Shelter"),
            "Storm shelter")
        XCTAssertEqual(
            BrandKnowledge.shelterType(name: "County Storm Shelter #3"),
            "Storm shelter")
        XCTAssertEqual(
            BrandKnowledge.shelterType(name: "High Ground Evacuation Site"),
            "Flood shelter")
        XCTAssertEqual(
            BrandKnowledge.shelterType(name: "Cooling Center at Main Library"),
            "Cooling center")
        XCTAssertEqual(
            BrandKnowledge.shelterType(name: "Downtown Warming Center"),
            "Warming center")
        XCTAssertEqual(
            BrandKnowledge.shelterType(name: "Lincoln High School Gymnasium"),
            "Emergency shelter")
        // Query fallback: a plain-named civic center under a tornado search.
        XCTAssertEqual(
            BrandKnowledge.shelterType(
                name: "Community Center",
                query: "tornado shelter storm shelter"),
            "Storm shelter")
        XCTAssertEqual(
            BrandKnowledge.shelterType(
                name: "Civic Center",
                query: "emergency shelter"),
            "Emergency shelter")
    }

    // Shelter noise filter: private/animal/service listings are not public
    // refuge; civic buildings pass even when a word merely contains a
    // noise fragment ("Petersburg").
    func testShelterNoiseFilter() {
        XCTAssertTrue(BrandKnowledge.isShelterNoise(name: "Happy Paws Animal Shelter"))
        XCTAssertTrue(BrandKnowledge.isShelterNoise(name: "County Humane Society"))
        XCTAssertTrue(BrandKnowledge.isShelterNoise(name: "SPCA Adoption Center"))
        XCTAssertTrue(BrandKnowledge.isShelterNoise(name: "Homeless Services Office"))
        XCTAssertFalse(BrandKnowledge.isShelterNoise(name: "Petersburg Civic Center"))
        XCTAssertFalse(BrandKnowledge.isShelterNoise(name: "Community Storm Shelter"))
        XCTAssertFalse(BrandKnowledge.isShelterNoise(name: "Red Cross Emergency Shelter"))
    }

    // MARK: the stop list's brand tiles and price tiers

    func testABrandIsWrittenAsItWritesItself() {
        XCTAssertEqual(BrandMark.displayName("bp"), "BP")
        XCTAssertEqual(BrandMark.displayName("bp Gas Station"), "BP Gas Station")
        XCTAssertEqual(BrandMark.displayName("citgo"), "CITGO")
        XCTAssertEqual(BrandMark.displayName("Kwik Trip #742"), "Kwik Trip #742")
        XCTAssertEqual(BrandMark.displayName("Bpm Cafe"), "Bpm Cafe", "a whole word only")
        XCTAssertNil(BrandMark.mark(for: "Joe's Garage"), "no brand: a placeholder tile")
        XCTAssertEqual(BrandMark.mark(for: "Shell")?.initials, "S")
        XCTAssertEqual(BrandMark.mark(for: "Costco Gas")?.fuelTier, 1)
    }

    func testLivePricesRankOneToFiveAgainstEachOther() {
        XCTAssertEqual(BrandMark.comparativeTiers([3.10, 3.50, nil, 3.30]), [1, 5, nil, 3])
        XCTAssertEqual(
            BrandMark.comparativeTiers([3.10, 3.10]), [nil, nil],
            "the same price everywhere ranks nothing")
        XCTAssertEqual(BrandMark.comparativeTiers([nil]), [nil])
    }

    // MARK: tourist stops cover the whole drive

    func testTouristStopsAreSpreadOverTheWholeDrive() {
        // A 114 km road east from 90° W; ten museums in the starting city,
        // one halfway, one near the end. Soonest-first listed only the ten.
        let route = POIRanking.RoutePath(
            coords: (0..<141).map {
                CLLocationCoordinate2D(latitude: 43, longitude: -90 + Double($0) * 0.01)
            })
        var items = (0..<10).map {
            CLLocationCoordinate2D(
                latitude: 43 + Double($0) * 0.001,
                longitude: -89.99 + Double($0) * 0.002)
        }
        items.append(CLLocationCoordinate2D(latitude: 43.01, longitude: -89.3))
        items.append(CLLocationCoordinate2D(latitude: 43.02, longitude: -88.65))
        let tourist: UInt8 = 3  // places.rs kind::TOURIST
        let start = CLLocationCoordinate2D(latitude: 43, longitude: -89.995)
        let picked = route.spreadAlong(items, kind: tourist, trucker: false, from: start)
        XCTAssertEqual(picked.count, 8)
        XCTAssertTrue(picked.contains(10), "the middle of the drive is listed")
        XCTAssertTrue(picked.contains(11), "the end of the drive is listed")
        XCTAssertEqual(picked.last, 11, "in road order")
        XCTAssertEqual(route.spreadAlong([], kind: tourist, trucker: false, from: start), [])
        // Its search points run to the end of the drive.
        XCTAssertEqual(POIRanking.endToEndPicks(count: 6, cap: 5), [0, 1, 3, 4, 5])
        XCTAssertEqual(POIRanking.endToEndPicks(count: 0, cap: 5), [])
    }

    /// OpenStreetMap hours, the free source: the plain weekly forms are
    /// read, anything else is left out (never guessed), and a place only
    /// takes hours from a mapped place with the same name close by.
    func testOpenStreetMapHoursTable() {
        func minutes(_ tag: String) -> Int? {
            OpenHours.osmPeriods(tag).map { $0.reduce(0) { $0 + ($1.end - $1.start) } }
        }
        let table: [(String, Int?)] = [
            ("24/7", 7 * 1440),
            ("Mo-Fr 08:00-17:00", 5 * 540),
            ("Mo-Fr 08:00-17:00; Sa 09:00-13:00", 5 * 540 + 240),
            ("Mo,We 08:00-12:00,13:00-17:00", 2 * 480),
            ("06:00-22:00", 7 * 960),
            ("Mo-Su 06:00-22:00; Su off", 6 * 960),
            ("Fr-Sa 18:00-02:00", 2 * 480),
            ("Mo-Fr 08:00-17:00; PH off", 5 * 540),
            ("sunrise-sunset", nil),
            ("Jan-Mar Mo-Fr 08:00-17:00", nil),
            ("Mo-Fr 08:00+", nil),
            ("Mo-Fr 25:00-26:00", nil),
            ("", nil),
        ]
        for (tag, want) in table {
            XCTAssertEqual(minutes(tag), want, tag)
        }
        XCTAssertTrue(OpenHours.sameBusiness("Love's Travel Stop", "Loves"))
        XCTAssertTrue(OpenHours.sameBusiness("bp", "BP Gas"))
        XCTAssertFalse(OpenHours.sameBusiness("Shell", "Chevron"))
        XCTAssertFalse(OpenHours.sameBusiness("A", "Arby's"))

        // The nearest mapped place with the same name wins; a nearer place
        // with another name, or the same name too far off, gives nothing.
        func node(_ name: String, _ lat: Double, _ hours: String) -> [String: Any] {
            ["lat": lat, "lon": -88.0, "tags": ["name": name, "opening_hours": hours, "phone": "+1 555 0100"]]
        }
        let places = [
            node("Shell", 43.0001, "24/7"), node("Kwik Trip", 43.0005, "Mo-Su 05:00-23:00"),
            node("Kwik Trip", 43.0100, "24/7"),
        ].compactMap(OSMHoursLink.place)
        XCTAssertEqual(places.count, 3)
        let hit = OSMHoursLink.match(name: "Kwik Trip", latitude: 43.0, longitude: -88.0, places: places)
        XCTAssertEqual(hit?.hours, "Mo-Su 05:00-23:00")
        XCTAssertEqual(hit?.phone, "+1 555 0100")
        XCTAssertNil(OSMHoursLink.match(name: "Culver's", latitude: 43.0, longitude: -88.0, places: places))
        XCTAssertNil(OSMHoursLink.match(name: "Kwik Trip", latitude: 43.02, longitude: -88.0, places: places))
        // A way comes with its centre, and a place with no name is not used.
        XCTAssertNotNil(
            OSMHoursLink.place([
                "center": ["lat": 43.0, "lon": -88.0], "tags": ["brand": "BP", "opening_hours": "24/7"],
            ]))
        XCTAssertNil(OSMHoursLink.place(["lat": 43.0, "lon": -88.0, "tags": ["opening_hours": "24/7"]]))

        // A keyed provider's live "open" keeps its say; the free hours only
        // add their time when they agree, and fill a missing phone.
        var keyed = YelpLink.BusinessInfo(rating: 4.5, price: "$")
        keyed.isOpenNow = true
        var free = YelpLink.BusinessInfo(rating: nil, price: nil)
        free.status = OpenStatus(isOpen: false, until: .unknown)
        free.phone = "+1 555 0100"
        let kept = RatingsProvider.merged(keyed: keyed, free: free)
        XCTAssertEqual(kept?.isOpenNow, true)
        XCTAssertNil(kept?.status)
        XCTAssertEqual(kept?.phone, "+1 555 0100")
        XCTAssertEqual(kept?.rating, 4.5)
        free.status = OpenStatus(isOpen: true, until: .always)
        XCTAssertEqual(RatingsProvider.merged(keyed: keyed, free: free)?.status?.until, .always)
        XCTAssertEqual(RatingsProvider.merged(keyed: nil, free: free)?.phone, "+1 555 0100")
    }

    /// A meal hours ahead: a place sinks only when it is known to stay
    /// closed through the whole meal time, read on the place's own clock.
    func testAPlaceClosedThroughAMealTime() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        // Tuesday 2026-11-17 at the given UTC hour and minute.
        func at(_ hour: Int, _ minute: Int = 0) -> Date {
            utc.date(from: DateComponents(year: 2026, month: 11, day: 17, hour: hour, minute: minute))!
        }
        // Open 16:00 to 22:00 every day.
        let evenings = (0..<7).compactMap {
            OpenHours.period(mondayDay: $0, startMinute: 16 * 60, endMinute: 22 * 60)
        }
        func shut(_ weekly: OpenHours.Weekly?, _ status: OpenStatus?, _ from: Date, _ to: Date) -> Bool {
            OpenHours.closedThrough(weekly: weekly, status: status, from: from, to: to, calendar: utc)
        }
        let here = OpenHours.Weekly(periods: evenings, secondsFromGMT: 0)
        XCTAssertTrue(shut(here, nil, at(7), at(9)), "opens after breakfast")
        XCTAssertFalse(shut(here, nil, at(17), at(19)), "open at dinner")
        XCTAssertFalse(shut(here, nil, at(15), at(16, 30)), "opens inside the meal time")
        XCTAssertTrue(shut(here, nil, at(15), at(15, 59)), "one minute short of opening")
        XCTAssertFalse(shut(here, nil, at(21), at(23)), "open at the start")
        // The same hours six hours west: 22:30 UTC is 16:30 there.
        let west = OpenHours.Weekly(periods: evenings, secondsFromGMT: -6 * 3600)
        XCTAssertFalse(shut(west, nil, at(22, 30), at(23, 30)))
        XCTAssertTrue(shut(west, nil, at(17), at(19)))
        // No weekly hours: only the next opening is known.
        let opensAtEleven = OpenStatus(isOpen: false, until: .time(at(11)))
        XCTAssertTrue(shut(nil, opensAtEleven, at(7), at(9)))
        XCTAssertFalse(shut(nil, opensAtEleven, at(10), at(12)))
        XCTAssertTrue(shut(nil, OpenStatus(isOpen: false, until: .permanently), at(7), at(9)))
        // Not known is never "closed".
        XCTAssertFalse(shut(nil, nil, at(7), at(9)))
        XCTAssertFalse(shut(nil, OpenStatus(isOpen: false, until: .unknown), at(7), at(9)))
        XCTAssertFalse(shut(nil, OpenStatus(isOpen: true, until: .time(at(6))), at(7), at(9)))
        XCTAssertFalse(shut(OpenHours.Weekly(periods: [], secondsFromGMT: 0), nil, at(7), at(9)))
    }
}
