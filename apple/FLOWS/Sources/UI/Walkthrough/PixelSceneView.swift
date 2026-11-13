// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import SwiftUI

/// Draws a `PixelScene` as crisp blocks: a whole-number scale, no smoothing,
/// twelve frames a second over a five second loop. With Reduce Motion on it
/// draws one still picture (a quarter of the way round) and stops.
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
        let frame = scene.draw(phase)
        return Canvas { gc, size in
            let fit = min(size.width / CGFloat(PixelFrame.width), size.height / CGFloat(PixelFrame.height))
            let scale = max(1, fit.rounded(.down))
            let w = CGFloat(PixelFrame.width) * scale
            let h = CGFloat(PixelFrame.height) * scale
            let ox = ((size.width - w) / 2).rounded(.down)
            let oy = ((size.height - h) / 2).rounded(.down)
            for run in frame.runs {
                let rect = CGRect(
                    x: ox + CGFloat(run.x) * scale, y: oy + CGFloat(run.y) * scale,
                    width: CGFloat(run.w) * scale, height: CGFloat(run.h) * scale)
                gc.fill(Path(rect), with: .color(Self.color(run.rgb)))
            }
        }
        .accessibilityHidden(true)
    }

    private static func color(_ rgb: UInt32) -> Color {
        Color(
            red: Double((rgb >> 16) & 0xFF) / 255, green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255)
    }
}
