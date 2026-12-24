// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import CoreGraphics
import CoreImage
import SwiftUI

/// Draws a `PixelScenes` picture over the whole of the space it is given:
/// aspect fill (never squeezed; the longer side is cropped), every pixel a
/// hard square (one image, no smoothing). The crop keeps the car's bottom row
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
            // The whole picture as one image, its pixels left hard (no smoothing).
            guard let image = Self.image(picture.pixels) else { return }
            gc.draw(
                gc.resolve(Image(decorative: image, scale: 1).interpolation(.none)), in: frame)
        }
        .accessibilityHidden(true)
    }

    private static let darkFill = Color(red: 0.07, green: 0.08, blue: 0.10)

    /// The picture as an image: the words are laid out as bytes (blue, green,
    /// red, then the unused top byte), which is how a little-endian 32-bit
    /// picture with the alpha skipped reads them.
    static func image(_ pixels: [UInt32], seeThrough: Bool = false) -> CGImage? {
        let wide = PixelScenes.width
        let tall = PixelScenes.height
        guard pixels.count == wide * tall else { return nil }
        var bytes = Data(count: pixels.count * 4)
        var out = bytes.mutableSpan
        for (i, word) in pixels.enumerated() {
            out[i * 4] = UInt8(truncatingIfNeeded: word)
            out[i * 4 + 1] = UInt8(truncatingIfNeeded: word >> 8)
            out[i * 4 + 2] = UInt8(truncatingIfNeeded: word >> 16)
            out[i * 4 + 3] = seeThrough ? UInt8(truncatingIfNeeded: word >> 24) : 0xFF
        }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let size = CGSize(width: wide, height: tall)
        let picture = CIImage(
            bitmapData: bytes, bytesPerRow: wide * 4, size: size, format: .BGRA8, colorSpace: space)
        return painter.createCGImage(
            picture, from: CGRect(origin: .zero, size: size), format: .BGRA8, colorSpace: space)
    }

    /// Turns the bytes into an image; made once.
    private static let painter = CIContext(options: [.cacheIntermediates: false])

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
