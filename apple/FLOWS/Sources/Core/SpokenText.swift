// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import AVFoundation
import FlowsBridge
import Foundation

/// Lines as they are spoken (V3, V7). Printed text, Siri text and the screen
/// never go through this.
enum SpokenText {
    /// The line with its short forms written out ("45 mph" becomes "45 miles
    /// per hour", "I-94" becomes "Interstate 94"). The rules are in
    /// rust/flows-core/src/spoken_text.rs. Never empty for a non-empty line.
    static func speakable(_ line: String) -> String {
        guard !line.isEmpty else { return line }
        let out = flows_spoken_expand(line).text
        return out.isEmpty ? line : out
    }

    /// The utterance to speak for `line`.
    static func utterance(_ line: String) -> AVSpeechUtterance {
        AVSpeechUtterance(string: speakable(line))
    }
}

/// The credit the pronunciation table needs (V7).
enum PronunciationCredit {
    static let line =
        "Name pronunciations use the CMU Pronouncing Dictionary, Copyright (C) 1993-2015 "
        + "Carnegie Mellon University, used under its BSD-style licence."

    /// The licence text shipped with the app; nil if the file is missing.
    static var licenseText: String? {
        guard let url = Bundle.main.url(forResource: "CMUDICT-LICENSE", withExtension: "txt"),
            let text = try? String(contentsOf: url, encoding: .utf8), !text.isEmpty
        else { return nil }
        return text
    }
}
