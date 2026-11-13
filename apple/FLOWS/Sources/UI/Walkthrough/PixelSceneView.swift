// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import SwiftUI

/// Draws a `PixelScene` over the whole of the space it is given, twelve
/// frames a second over a five second loop. The picture is drawn three times
/// finer than its grid (`PixelFrame.fine`), scaled up until it covers the
/// space with no bars (never stretched: the longer side is cropped) and
/// centred on its middle. With Reduce Motion on it draws one still picture (a
/// quarter of the way round) and stops.
struct PixelSceneView: View {
    let scene: any PixelScene
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            canvas(phase: 0.25)
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / PixelLoop.framesPerSecond)) { context in
                canvas(phase: PixelLoop.phase(at: context.date.timeIntervalSinceReferenceDate))
            }
        }
    }

    private func canvas(phase: Double) -> some View {
        let fine = scene.draw(phase).fine()
        return Canvas { gc, size in
            guard fine.width > 0, fine.height > 0, size.width > 0, size.height > 0 else { return }
            let w = CGFloat(fine.width)
            let h = CGFloat(fine.height)
            // Cover: the larger of the two fits, so no edge of the space is bare.
            let scale = max(size.width / w, size.height / h)
            let originX = (size.width - w * scale) / 2
            let originY = (size.height - h * scale) / 2
            // One path per colour; each row's same-colour stretch is one
            // rectangle. A hair of overlap keeps seams from showing.
            var paths: [UInt32: Path] = [:]
            for y in 0..<fine.height {
                var x = 0
                while x < fine.width {
                    let colour = fine.pixels[y * fine.width + x]
                    var end = x + 1
                    while end < fine.width, fine.pixels[y * fine.width + end] == colour { end += 1 }
                    paths[colour, default: Path()].addRect(
                        CGRect(
                            x: originX + CGFloat(x) * scale, y: originY + CGFloat(y) * scale,
                            width: CGFloat(end - x) * scale + 0.5, height: scale + 0.5))
                    x = end
                }
            }
            for (colour, path) in paths {
                gc.fill(
                    path,
                    with: .color(
                        Color(
                            red: Double((colour >> 16) & 0xFF) / 255,
                            green: Double((colour >> 8) & 0xFF) / 255,
                            blue: Double(colour & 0xFF) / 255)))
            }
        }
        .accessibilityHidden(true)
    }
}
