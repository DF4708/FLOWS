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
import os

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

    /// The words of an already-expanded line that get a written pronunciation
    /// (V7): street and place names the voice would otherwise guess. The
    /// rules and the tables are in Rust; this only crosses and checks the
    /// answer. Empty when the table is unavailable, the line has no such
    /// words, a pair of answers disagrees, or the call ran past its budget.
    static func pronounce(_ line: String) -> [PronounceMark] {
        guard !line.isEmpty, let table = PronounceTable.shared else { return [] }
        if let kept = PronounceTable.cache.withLock({ $0.get(line) }) { return kept }
        let began = DispatchTime.now()
        let hand = table.hand
        let handCount = Int64(table.handCount)
        let answer: (ranges: [Double], ipa: String) = hand.with { joined, lengths, _ in
            table.bytes.lentBytes { bytes in
                (
                    Array(flows_pronounce_line(line, bytes, joined, lengths, handCount)),
                    flows_pronounce_ipa(line, bytes, joined, lengths, handCount).text
                )
            }
        }
        let spent = DispatchTime.now().uptimeNanoseconds &- began.uptimeNanoseconds
        guard spent <= PronounceTable.budgetNanoseconds else {
            FlowsDiag.log(.warn, "v7", "pronounce ran \(spent / 1_000_000) ms; spoken plain")
            return []
        }
        let marks = PronounceTable.marks(ranges: answer.ranges, ipa: answer.ipa, in: line)
        PronounceTable.cache.withLock { $0.put(line, marks) }
        return marks
    }

    /// The utterance to speak for `line`: the expanded text, with the written
    /// pronunciation on each name word the table knows. The text is the same
    /// either way; a voice that ignores the attribute says it as it always did.
    static func utterance(_ line: String) -> AVSpeechUtterance {
        let plain = speakable(line)
        let marks = pronounce(plain)
        guard !marks.isEmpty else { return AVSpeechUtterance(string: plain) }
        let attributed = NSMutableAttributedString(string: plain)
        let key = NSAttributedString.Key(rawValue: AVSpeechSynthesisIPANotationAttribute)
        for mark in marks { attributed.addAttribute(key, value: mark.ipa, range: mark.range) }
        guard attributed.string == plain else { return AVSpeechUtterance(string: plain) }
        return AVSpeechUtterance(attributedString: attributed)
    }

    /// One journal line per voice and outcome: which voice speaks and whether
    /// the line carried the pronunciation attribute, so a voice that ignores
    /// it shows up in the journal.
    static func noteVoice(of utterance: AVSpeechUtterance) {
        let name = utterance.voice?.name ?? "system default"
        let text = utterance.attributedSpeechString
        // Equal to the same text with no attributes means no pronunciation was written.
        let used = !text.isEqual(to: NSAttributedString(string: text.string))
        let seen = "\(name)|\(used)"
        let fresh = PronounceTable.voicesNoted.withLock { $0.insert(seen).inserted }
        if fresh {
            FlowsDiag.log(.info, "v7", "voice \(name): pronunciation attribute \(used ? "sent" : "not needed")")
        }
    }
}

/// One word of a line and how to say it.
struct PronounceMark: Equatable {
    /// UTF-16 range of the word in the line.
    let range: NSRange
    /// IPA for the voice.
    let ipa: String
}

/// The packed CMU dictionary and the hand table, read in place and never
/// written (V7). It holds no user data, so it is not a store and has nothing
/// to erase. Missing or damaged files make `shared` nil and every line plain.
struct PronounceTable: Sendable {
    /// The packed dictionary, mapped from the bundle.
    let bytes: Data
    /// Hand table lines (word, IPA, note), one text each.
    let hand: RustTextColumn
    let handCount: Int

    /// A call that ran longer than this is dropped and the line spoken plain.
    static let budgetNanoseconds: UInt64 = 20_000_000
    /// Lines kept so a repeated alert costs nothing.
    static let cacheSize = 64

    static let cache = OSAllocatedUnfairLock<MarkCache>(initialState: MarkCache())
    static let voicesNoted = OSAllocatedUnfairLock<Set<String>>(initialState: [])

    static let shared: PronounceTable? = load()

    private static func load() -> PronounceTable? {
        guard let url = Bundle.main.url(forResource: "cmudict", withExtension: "pron"),
            let data = try? Data(contentsOf: url, options: .alwaysMapped), !data.isEmpty,
            data.lentBytes({ flows_pronounce_check($0) }) == 1
        else {
            FlowsDiag.log(.warn, "v7", "table unavailable")
            return nil
        }
        var lines: [String] = []
        if let hand = Bundle.main.url(forResource: "names", withExtension: "tsv"),
            let text = try? String(contentsOf: hand, encoding: .utf8)
        {
            lines = text.split(separator: "\n").map(String.init).filter {
                !$0.isEmpty && !$0.hasPrefix("#")
            }
        }
        return PronounceTable(bytes: data, hand: RustTextColumn(lines), handCount: lines.count)
    }

    /// The pairs Rust answered, checked: both calls must agree on the count,
    /// and every range must lie inside the line. Any doubt gives no marks.
    static func marks(ranges: [Double], ipa: String, in line: String) -> [PronounceMark] {
        guard let first = ranges.first, first.isFinite, first >= 1, first <= 4_096 else { return [] }
        let count = Int(first)
        let pieces = ipa.split(separator: "\u{1F}", omittingEmptySubsequences: false)
        guard ranges.count == 1 + count * 3, pieces.count == count, ipa != "-" else { return [] }
        let limit = line.utf16.count
        var out: [PronounceMark] = []
        for i in 0..<count {
            let start = ranges[1 + i * 3]
            let length = ranges[2 + i * 3]
            guard start.isFinite, length.isFinite, start >= 0, length >= 1,
                Int(start) + Int(length) <= limit, !pieces[i].isEmpty
            else { return [] }
            out.append(
                PronounceMark(range: NSRange(location: Int(start), length: Int(length)), ipa: String(pieces[i])))
        }
        return out
    }

    /// A small least-recently-used map from line text to its marks.
    struct MarkCache {
        private var order: [String] = []
        private var kept: [String: [PronounceMark]] = [:]

        mutating func get(_ line: String) -> [PronounceMark]? {
            guard let marks = kept[line] else { return nil }
            order.removeAll { $0 == line }
            order.append(line)
            return marks
        }

        mutating func put(_ line: String, _ marks: [PronounceMark]) {
            order.removeAll { $0 == line }
            order.append(line)
            kept[line] = marks
            while order.count > PronounceTable.cacheSize {
                kept[order.removeFirst()] = nil
            }
        }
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
