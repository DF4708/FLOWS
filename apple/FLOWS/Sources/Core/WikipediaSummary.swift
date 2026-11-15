// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import FlowsBridge
import Foundation

/// A short, whole-sentence summary of a place from Wikipedia (E2).
struct WikiSummary: Equatable, Sendable {
    let text: String
    /// Always shown beside the text.
    let licenseLine: String
}

enum WikipediaSummary {
    /// The contact line Wikipedia asks every client to send. Set the real
    /// contact here, in this one place.
    static let contact = "FLOWS/1.0 (driving app)"
    static let licenseLine = "From Wikipedia, CC BY-SA 4.0"
    private static let maxCharacters: Int64 = 600

    /// The summary for a page title, or nil when there is no page, the page
    /// is not a plain article (a disambiguation page, for one), the title
    /// does not match, or the network does not answer.
    static func get(_ title: String) async -> WikiSummary? {
        let wanted = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty else { return nil }
        if let hit = await page(wanted, wanted: wanted) { return hit }
        // A map name often differs from the page title only in its capitals
        // ("RiverWalk" for "Riverwalk"): ask for the title spelled their way.
        // It must still be the same name, so another town's page is never shown.
        guard let spelled = await spelling(of: wanted), spelled != wanted else { return nil }
        return await page(spelled, wanted: wanted)
    }

    /// The page title Wikipedia files `wanted` under, when it has one that
    /// is the same name.
    private static func spelling(of wanted: String) async -> String? {
        var parts = URLComponents(string: "https://en.wikipedia.org/w/rest.php/v1/search/title")
        parts?.queryItems = [URLQueryItem(name: "q", value: wanted), URLQueryItem(name: "limit", value: "5")]
        guard let url = parts?.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue(contact, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, resp) = try? await ThrottledNet.fetch(request),
            (resp as? HTTPURLResponse)?.statusCode == 200,
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let pages = json["pages"] as? [[String: Any]]
        else { return nil }
        return pages.lazy.compactMap { $0["title"] as? String }.first { sameTitle($0, wanted) }
    }

    private static func page(_ title: String, wanted: String) async -> WikiSummary? {
        guard
            let encoded = title.replacingOccurrences(of: " ", with: "_")
                .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
            let url = URL(string: "https://en.wikipedia.org/api/rest_v1/page/summary/\(encoded)")
        else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue(contact, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, resp) = try? await ThrottledNet.fetch(request),
            (resp as? HTTPURLResponse)?.statusCode == 200,
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            json["type"] as? String == "standard",
            let extract = json["extract"] as? String, !extract.isEmpty
        else { return nil }
        // The page found must be the one asked for.
        let found = (json["title"] as? String) ?? ""
        guard sameTitle(found, wanted) else { return nil }
        let trimmed = flows_wiki_trim(extract, maxCharacters).text
        guard !trimmed.isEmpty, trimmed != "-" else { return nil }
        return WikiSummary(text: trimmed, licenseLine: licenseLine)
    }

    private static func sameTitle(_ a: String, _ b: String) -> Bool {
        func fold(_ s: String) -> String {
            s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .replacingOccurrences(of: "_", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return fold(a) == fold(b)
    }
}
