// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import Foundation

/// The paid-parking companies with lots in many cities of the USA, Canada or
/// Mexico (owner, 2026-11-14): the letters and sign colours for the row's
/// tile, and the company's own site for the row's link. The link is the
/// company's front page, where a driver finds and pays for a lot; FLOWS has
/// no price for a single lot (that needs a partner key from a booking
/// service). Only read for rows of a Parking list, so "Indigo" never names
/// a hotel.
enum ParkingBrands {
    struct Brand: Equatable, Sendable {
        /// The company as it writes its own name.
        let name: String
        /// What the tile says.
        let initials: String
        let background: BrandMark.RGB
        let ink: BrandMark.RGB
        let site: String

        var url: URL? { URL(string: site) }
    }

    /// Keys in lower case; the longest key that the name holds as whole
    /// words wins. Each site answered when this table was written
    /// (2026-11-15). Park 'N Fly now lives on The Parking Spot's site.
    static let table: [(key: String, brand: Brand)] = [
        ("laz parking", b("LAZ Parking", "LAZ", 0xD2232A, 0xFFFFFF, "https://www.lazparking.com")),
        ("laz", b("LAZ Parking", "LAZ", 0xD2232A, 0xFFFFFF, "https://www.lazparking.com")),
        ("sp+", b("SP+ Parking", "SP+", 0x00539B, 0xFFFFFF, "https://www.parking.com")),
        ("sp plus", b("SP+ Parking", "SP+", 0x00539B, 0xFFFFFF, "https://www.parking.com")),
        ("impark", b("Impark", "IM", 0x0072CE, 0xFFFFFF, "https://www.impark.com")),
        ("premium parking", b("Premium Parking", "PP", 0x1E2A5A, 0xFFD100, "https://www.premiumparking.com")),
        ("ace parking", b("Ace Parking", "ACE", 0xC8102E, 0xFFFFFF, "https://aceparking.com")),
        ("diamond parking", b("Diamond Parking", "DP", 0x003DA5, 0xFFFFFF, "https://www.diamondparking.com")),
        ("propark", b("Propark Mobility", "PM", 0x00843D, 0xFFFFFF, "https://www.propark.com")),
        ("icon parking", b("Icon Parking", "IP", 0xE4002B, 0xFFFFFF, "https://www.iconparkingsystems.com")),
        ("the parking spot", b("The Parking Spot", "TPS", 0xFFD100, 0x111111, "https://www.theparkingspot.com")),
        ("park 'n fly", b("Park 'N Fly", "PNF", 0xFFD100, 0x111111, "https://www.theparkingspot.com")),
        ("park n fly", b("Park 'N Fly", "PNF", 0xFFD100, 0x111111, "https://www.theparkingspot.com")),
        ("wallypark", b("WallyPark", "WP", 0x00A3E0, 0xFFFFFF, "https://www.wallypark.com")),
        ("green p", b("Green P", "P", 0x00843D, 0xFFFFFF, "https://parking.greenp.com")),
        ("indigo", b("Indigo", "IN", 0x3D2683, 0xFFFFFF, "https://indigoneo.ca")),
        ("towne park", b("Towne Park", "TP", 0x0B2545, 0xFFFFFF, "https://towne.com")),
        ("republic parking", b("Republic Parking", "RP", 0xBF0D3E, 0xFFFFFF, "https://www.republicparking.com")),
        ("ranver", b("Ranver", "RV", 0x004B8D, 0xFFFFFF, "https://ranver.com")),
    ]

    private static func b(
        _ name: String, _ initials: String, _ background: UInt32, _ ink: UInt32, _ site: String
    ) -> Brand {
        Brand(
            name: name, initials: initials, background: BrandMark.RGB(background),
            ink: BrandMark.RGB(ink), site: site)
    }

    /// The company a parking row's name holds, or nil.
    static func brand(for name: String) -> Brand? {
        let text = Array(name.lowercased().unicodeScalars)
        var best: (count: Int, brand: Brand)?
        for (key, brand) in table {
            let want = Array(key.unicodeScalars)
            guard want.count <= text.count, want.count > (best?.count ?? 0) else { continue }
            var at = 0
            while at + want.count <= text.count {
                if Array(text[at..<(at + want.count)]) == want,
                    at == 0 || !isWordPart(text[at - 1]),
                    at + want.count == text.count || !isWordPart(text[at + want.count])
                {
                    best = (want.count, brand)
                    break
                }
                at += 1
            }
        }
        return best?.brand
    }

    private static func isWordPart(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isAlphabetic || (scalar.value >= 48 && scalar.value <= 57)
    }
}
