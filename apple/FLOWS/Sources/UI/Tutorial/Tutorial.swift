// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import FlowsBridge
import Foundation
import SwiftUI

/// One step of the tutorial: a picture of a screen, the part of it the step
/// is about (as parts of the picture, 0 to 1), a title and the words.
struct TutorialStep: Identifiable, Equatable, Sendable {
    let id: Int
    let picture: String
    let box: CGRect
    let title: String
    let words: String
}

/// The tutorial (H1, owner 2026-11-14): a click-through of each main screen's
/// icons and of the pop-ups a driver may see. It starts from the
/// walkthrough's last question or from Settings. The steps are
/// Resources/TutorialArt/tutorial.tsv; which rows are usable is decided in
/// rust/flows-core/src/tutorial.rs.
@MainActor
final class Tutorial: ObservableObject {
    static let shared = Tutorial()

    @Published private(set) var showing = false

    /// True when the app holds the tutorial's steps and pictures.
    static var isHere: Bool { !steps(set: "phone").isEmpty || !steps(set: "wide").isEmpty }

    func start() {
        guard Self.isHere else { return }
        showing = true
    }

    func close() { showing = false }

    /// The last step's Done (H4): the tour was used, so its delivered
    /// pictures and table are removed. A device build only; the Mac keeps its
    /// copy. Close, part way through, removes nothing.
    func finish() {
        showing = false
        guard IntroContent.remove(.tutorial) > 0 else { return }
        Self.loaded = [:]
        WalkthroughArt.forget()
    }

    private static var loaded: [String: [TutorialStep]] = [:]

    /// The steps of one set ("phone" or "wide"), in the table's order. A step
    /// whose picture the app does not hold is left out.
    static func steps(set: String) -> [TutorialStep] {
        if let steps = loaded[set] { return steps }
        let steps = read(set: set)
        loaded[set] = steps
        return steps
    }

    private static func read(set: String) -> [TutorialStep] {
        guard let url = IntroContent.url("tutorial", extension: "tsv"),
            let text = try? String(contentsOf: url, encoding: .utf8), !text.isEmpty
        else { return [] }
        // Lines are cut the way Rust cuts them, so a line number means the
        // same row on both sides.
        let lines = text.utf8.split(separator: 10, omittingEmptySubsequences: false).map { String(Substring($0)) }
        let rows = Array(flows_tutorial_rows(text, set))
        var steps: [TutorialStep] = []
        var at = 0
        while at + 4 < rows.count {
            defer { at += 5 }
            let line = Int(rows[at])
            guard line > 0, line < lines.count else { continue }
            let cells = lines[line].split(separator: "\t", omittingEmptySubsequences: false).map {
                $0.trimmingCharacters(in: .whitespaces)
            }
            guard cells.count >= 8, WalkthroughArt.image(cells[1]) != nil else { continue }
            steps.append(
                TutorialStep(
                    id: steps.count, picture: cells[1],
                    box: CGRect(x: rows[at + 1], y: rows[at + 2], width: rows[at + 3], height: rows[at + 4]),
                    title: cells[6], words: cells[7]))
        }
        return steps
    }
}
