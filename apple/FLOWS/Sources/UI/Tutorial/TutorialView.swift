// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import FlowsBridge
import SwiftUI

/// The tutorial's screen: one picture at a time, a white box round the icon
/// or area the step is about, a bold white arrow pointing at the box, and the
/// words at the arrow's other end. Back and Next sit in one place below.
struct TutorialView: View {
    @ObservedObject private var tutorial = Tutorial.shared
    @State private var at = 0
    @State private var wordsSize = CGSize(width: 280, height: 90)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let barHeight: CGFloat = 60

    var body: some View {
        GeometryReader { geo in
            let steps = Tutorial.steps(set: WindowClass.of(geo.size) == .phone ? "phone" : "wide")
            let index = min(at, max(steps.count - 1, 0))
            ZStack(alignment: .bottom) {
                Color.black.ignoresSafeArea()
                if steps.indices.contains(index) {
                    let stage = CGSize(width: geo.size.width, height: max(geo.size.height - Self.barHeight, 1))
                    page(steps[index], stage: stage)
                        .frame(width: stage.width, height: stage.height)
                        .frame(maxHeight: .infinity, alignment: .top)
                    bar(index: index, count: steps.count)
                }
            }
            .onChange(of: steps.isEmpty, initial: true) { _, empty in
                if empty { tutorial.close() }
            }
        }
        // A keyboard left up must not squeeze the pictures or change the set.
        .ignoresSafeArea(.keyboard)
        .environment(\.colorScheme, .dark)
        .transition(.opacity)
    }

    // MARK: One step

    private func page(_ step: TutorialStep, stage: CGSize) -> some View {
        let image = WalkthroughArt.image(step.picture)
        let size = image.map { CGSize(width: $0.width, height: $0.height) } ?? stage
        let scale = min(stage.width / max(size.width, 1), stage.height / max(size.height, 1))
        let shown = CGSize(width: size.width * scale, height: size.height * scale)
        let origin = CGPoint(x: (stage.width - shown.width) / 2, y: (stage.height - shown.height) / 2)
        let target = CGRect(
            x: origin.x + step.box.minX * shown.width, y: origin.y + step.box.minY * shown.height,
            width: step.box.width * shown.width, height: step.box.height * shown.height
        ).insetBy(dx: -3, dy: -3)
        let wordsWidth = min(320, max(stage.width - 24, 120))
        let spot = Array(
            flows_tutorial_place(
                Double(stage.width), Double(stage.height), Double(target.minX), Double(target.minY),
                Double(target.width), Double(target.height), Double(wordsWidth), Double(wordsSize.height)))

        return ZStack(alignment: .topLeading) {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: shown.width, height: shown.height)
                    .offset(x: origin.x, y: origin.y)
            }
            // Everything but the boxed part is dimmed.
            Path { p in
                p.addRect(CGRect(origin: .zero, size: stage))
                p.addRoundedRect(in: target, cornerSize: CGSize(width: 8, height: 8))
            }
            .fill(Color.black.opacity(0.5), style: FillStyle(eoFill: true))
            RoundedRectangle(cornerRadius: GoldenLive.gap(8))
                .stroke(Color.white, lineWidth: 3)
                .frame(width: target.width, height: target.height)
                .offset(x: target.minX, y: target.minY)
                .shadow(color: .black.opacity(0.8), radius: 2)
            if spot.count >= 7 {
                TutorialArrow(
                    tail: CGPoint(x: spot[2], y: spot[3]), head: CGPoint(x: spot[4], y: spot[5])
                )
                .fill(Color.white)
                .shadow(color: .black.opacity(0.8), radius: 2)
                words(step, width: wordsWidth)
                    .offset(x: spot[0], y: spot[1])
            }
        }
        .frame(width: stage.width, height: stage.height, alignment: .topLeading)
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(step.title). \(step.words)")
    }

    private func words(_ step: TutorialStep, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: GoldenLive.gap(4)) {
            Text(step.title)
                .scaledFont(size: 15, weight: .bold)
            Text(step.words)
                .scaledFont(size: 13)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(.white)
        .goldenPadding(10)
        .frame(width: width, alignment: .leading)
        .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: GoldenLive.gap(10)))
        .overlay(RoundedRectangle(cornerRadius: GoldenLive.gap(10)).stroke(Color.white, lineWidth: 1.5))
        .onGeometryChange(for: CGSize.self) {
            $0.size
        } action: {
            if abs(wordsSize.width - $0.width) > 0.5 || abs(wordsSize.height - $0.height) > 0.5 {
                wordsSize = $0
            }
        }
    }

    // MARK: Back, Next, close

    private func bar(index: Int, count: Int) -> some View {
        HStack(spacing: GoldenLive.gap(12)) {
            Button("Back") { move(to: index - 1) }
                .buttonStyle(TutorialButton(strong: false))
                .disabled(index == 0)
                .opacity(index == 0 ? 0.4 : 1)
            Spacer(minLength: 0)
            Text("\(index + 1) of \(count)")
                .scaledFont(size: 13, weight: .semibold)
                .foregroundStyle(.white.opacity(0.8))
                .monospacedDigit()
            Spacer(minLength: 0)
            Button("Close") { tutorial.close() }
                .buttonStyle(TutorialButton(strong: false))
                .opacity(index == count - 1 ? 0 : 1)
                .disabled(index == count - 1)
                .accessibilityHidden(index == count - 1)
            Button(index == count - 1 ? "Done" : "Next") {
                if index == count - 1 { tutorial.finish() } else { move(to: index + 1) }
            }
            .buttonStyle(TutorialButton(strong: true))
            .keyboardShortcut(.defaultAction)
        }
        .goldenPadding(.horizontal, 16)
        .frame(height: Self.barHeight)
        .background(Color.black)
    }

    private func move(to index: Int) {
        if reduceMotion {
            at = index
        } else {
            withAnimation(.easeInOut(duration: 0.2)) { at = index }
        }
    }
}

private struct TutorialButton: ButtonStyle {
    let strong: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaledFont(size: 15, weight: .bold)
            .foregroundStyle(strong ? Theme.onCTA : Color.white)
            .goldenPadding(.horizontal, 16)
            .goldenFrame(minWidth: 64, minHeight: Theme.tapMinimum)
            .background(
                strong ? AnyShapeStyle(Theme.cta) : AnyShapeStyle(Color.white.opacity(0.16)),
                in: RoundedRectangle(cornerRadius: GoldenLive.gap(10))
            )
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Rectangle())
    }
}

/// A bold arrow from `tail` to `head`: a thick shaft and a wide point.
struct TutorialArrow: Shape {
    var tail: CGPoint
    var head: CGPoint

    func path(in rect: CGRect) -> Path {
        let dx = head.x - tail.x
        let dy = head.y - tail.y
        let length = (dx * dx + dy * dy).squareRoot()
        var p = Path()
        guard length > 1 else { return p }
        let ux = dx / length
        let uy = dy / length
        // Across the arrow.
        let nx = -uy
        let ny = ux
        let point = min(16, length * 0.6)
        let shaft: CGFloat = 3.5
        let wing: CGFloat = 10
        let neck = CGPoint(x: head.x - ux * point, y: head.y - uy * point)
        p.move(to: CGPoint(x: tail.x + nx * shaft, y: tail.y + ny * shaft))
        p.addLine(to: CGPoint(x: neck.x + nx * shaft, y: neck.y + ny * shaft))
        p.addLine(to: CGPoint(x: neck.x + nx * wing, y: neck.y + ny * wing))
        p.addLine(to: head)
        p.addLine(to: CGPoint(x: neck.x - nx * wing, y: neck.y - ny * wing))
        p.addLine(to: CGPoint(x: neck.x - nx * shaft, y: neck.y - ny * shaft))
        p.addLine(to: CGPoint(x: tail.x - nx * shaft, y: tail.y - ny * shaft))
        p.closeSubpath()
        return p
    }
}
