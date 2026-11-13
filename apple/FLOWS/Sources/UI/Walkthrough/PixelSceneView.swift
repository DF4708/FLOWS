// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import CoreGraphics
import SwiftUI

/// Draws a `PixelScenes` picture over the whole of the space it is given:
/// aspect fill (never squeezed; the longer side is cropped), every pixel a
/// hard square (rectangles, no smoothing). The crop keeps the car's bottom row
/// above whatever covers the window's bottom (`clearBottom`). With no picture
/// it shows a plain dark fill.
struct PixelSceneView: View {
    let picture: PixelScenes.Picture?
    /// The height of what covers the bottom of the window, in points (0: none).
    var clearBottom: CGFloat = 0

    var body: some View {
        Canvas { gc, size in
            gc.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Self.darkFill))
            guard let picture, picture.pixels.count == PixelScenes.width * PixelScenes.height
            else { return }
            let frame = Self.frame(
                size: size, carBottomRow: picture.carBottomRow, clearBottom: clearBottom)
            guard frame.width > 0 else { return }
            let scale = frame.width / CGFloat(PixelScenes.width)
            // One path per colour, built from each row's runs; a hair of
            // overlap keeps seams from showing.
            var paths: [UInt32: Path] = [:]
            for row in 0..<PixelScenes.height {
                let base = row * PixelScenes.width
                var start = 0
                while start < PixelScenes.width {
                    let colour = picture.pixels[base + start]
                    var end = start + 1
                    while end < PixelScenes.width, picture.pixels[base + end] == colour { end += 1 }
                    let rect = CGRect(
                        x: frame.minX + CGFloat(start) * scale,
                        y: frame.minY + CGFloat(row) * scale,
                        width: CGFloat(end - start) * scale + 0.5, height: scale + 0.5)
                    if rect.maxY >= 0, rect.minY <= size.height {
                        paths[colour, default: Path()].addRect(rect)
                    }
                    start = end
                }
            }
            for (colour, path) in paths {
                gc.fill(path, with: .color(Self.colour(colour)))
            }
        }
        .accessibilityHidden(true)
    }

    private static let darkFill = Color(red: 0.07, green: 0.08, blue: 0.10)

    private static func colour(_ argb: UInt32) -> Color {
        Color(
            red: Double((argb >> 16) & 0xFF) / 255,
            green: Double((argb >> 8) & 0xFF) / 255,
            blue: Double(argb & 0xFF) / 255)
    }

    /// Most the picture may grow past cover scale to clear the card; past it
    /// the tyres may touch the card rather than zoom into blur.
    static let maxExtraZoom: CGFloat = 1.25

    /// Where the whole picture lands inside the space: cover scale, grown only
    /// when the crop alone cannot put the car above the card (never past
    /// `maxExtraZoom`), then moved up so the car sits just above it without
    /// baring the top or the bottom.
    static func frame(size: CGSize, carBottomRow: Int, clearBottom: CGFloat) -> CGRect {
        let w = CGFloat(PixelScenes.width)
        let h = CGFloat(PixelScenes.height)
        guard size.width > 0, size.height > 0 else { return .zero }
        let cover = max(size.width / w, size.height / h)
        var scale = cover
        var originY = (size.height - h * scale) / 2
        if carBottomRow > 0, clearBottom > 0 {
            let below = h - CGFloat(carBottomRow)
            scale = min(max(scale, clearBottom / below), cover * Self.maxExtraZoom)
            let ideal = size.height - clearBottom - CGFloat(carBottomRow) * scale
            originY = min(0, max(size.height - h * scale, ideal))
        }
        return CGRect(
            x: (size.width - w * scale) / 2, y: originY, width: w * scale, height: h * scale)
    }
}
