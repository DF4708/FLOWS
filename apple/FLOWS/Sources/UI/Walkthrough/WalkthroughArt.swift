// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import CoreGraphics
import ImageIO
import SwiftUI

/// The walkthrough's painted pictures (owner, 2026-11-14): packed WebP files
/// in the app (`wt_*.webp`, built by `scripts/build_walkthrough_art.sh`),
/// opened once each. When the files are not there the walkthrough falls back
/// to the pictures Rust draws.
@MainActor
enum WalkthroughArt {
    /// The sky a scene shows, from the "Screen light" pick: following the sun
    /// keeps the painted sunset, Light is daytime, Dark is moonlit.
    enum Light: Sendable {
        case sunset, day, moon

        init(screenLight: Bool?) {
            self =
                switch screenLight {
                case nil: .sunset
                case false?: .day
                case true?: .moon
                }
        }
    }

    /// Every painted background is this size; the scenes are laid out in it.
    static let stage = CGSize(width: 2000, height: 667)

    private static var opened: [String: CGImage] = [:]
    private static var absent: Set<String> = []

    /// One picture by name (no extension), or nil when the app does not hold it.
    static func image(_ name: String) -> CGImage? {
        if let image = opened[name] { return image }
        if absent.contains(name) { return nil }
        guard let url = IntroContent.url(name, extension: "webp"),
            let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else {
            absent.insert(name)
            return nil
        }
        opened[name] = image
        return image
    }

    /// Drops every opened picture, after its files were removed (H4).
    static func forget() {
        opened = [:]
        absent = []
    }

    /// The top or bottom two rows of a background, to stretch over room the
    /// picture does not reach.
    static func edge(_ name: String, top: Bool) -> CGImage? {
        let key = name + (top ? "#top" : "#foot")
        if let image = opened[key] { return image }
        guard let whole = image(name) else { return nil }
        let rows = CGRect(x: 0, y: top ? 0 : whole.height - 2, width: whole.width, height: 2)
        guard let strip = whole.cropping(to: rows) else { return nil }
        opened[key] = strip
        return strip
    }

    /// The background's file for a scene.
    static func background(_ scene: PixelScenes.Scene) -> String {
        switch scene {
        case .cliffRoad: "wt_coast"
        case .beach: "wt_beach"
        case .garage: "wt_garage"
        case .cottage: "wt_bedroom"
        }
    }

    /// Whether the app holds the painted picture for a scene.
    static func has(_ scene: PixelScenes.Scene) -> Bool {
        image(background(scene)) != nil
    }
}
