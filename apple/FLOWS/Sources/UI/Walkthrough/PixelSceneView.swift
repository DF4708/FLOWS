// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import SwiftUI

/// Draws a `PixelScene` over the whole of the space it is given, twelve
/// frames a second over a five second loop. The picture is drawn natively on
/// a 480 by 270 grid, scaled up until it covers the space with no bars (never
/// stretched: the longer side is cropped) and centred on its middle. With Reduce Motion on it draws one still picture (a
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
        let runs = scene.draw(phase).mergedRuns()
        return Canvas { gc, size in
            guard size.width > 0, size.height > 0 else { return }
            let w = CGFloat(PixelFrame.width)
            let h = CGFloat(PixelFrame.height)
            // Cover: the larger of the two fits, so no edge of the space is bare.
            let scale = max(size.width / w, size.height / h)
            let originX = (size.width - w * scale) / 2
            let originY = (size.height - h * scale) / 2
            // One path per colour; the picture's merged runs are the
            // rectangles. A hair of overlap keeps seams from showing.
            var paths: [UInt32: Path] = [:]
            for run in runs {
                paths[run.rgb, default: Path()].addRect(
                    CGRect(
                        x: originX + CGFloat(run.x) * scale, y: originY + CGFloat(run.y) * scale,
                        width: CGFloat(run.w) * scale + 0.5, height: CGFloat(run.h) * scale + 0.5))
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
