// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import Foundation

/// Where the walkthrough's and the tutorial's pictures live, and their
/// removal after use (owner, 2026-11-14, H4 and H5).
///
/// An app cannot delete files from inside its own signed bundle, so content
/// that must be removable is not shipped in the bundle on device builds. It
/// is delivered into the app's own data folder by
/// `scripts/install_intro_content.sh` when the device is plugged into the
/// Mac, and that delivered copy is what gets removed. Getting it back means
/// plugging the device in and running the script again (owner's answer 3:
/// no download for now, the repository is private).
///
/// H5, "never on this Mac development copy", holds by construction: the Mac
/// keeps the content in its bundle, nothing is ever delivered, and `remove`
/// does nothing on macOS.
enum IntroContent {
    /// The two parts, removed apart: the walkthrough's scenes when the
    /// walkthrough is finished, the tutorial's pictures and table when the
    /// tutorial is done.
    enum Part: String, CaseIterable, Sendable {
        case walkthrough, tutorial

        /// Whether a delivered file belongs to this part.
        func owns(_ fileName: String) -> Bool {
            switch self {
            case .walkthrough: fileName.hasPrefix("wt_")
            case .tutorial: fileName.hasPrefix("tut_") || fileName == "tutorial.tsv"
            }
        }

        fileprivate var removedKey: String { "flows.intro.removed.\(rawValue)" }
    }

    /// The delivered copy's folder: Application Support/IntroContent.
    static var deliveredFolder: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("IntroContent", isDirectory: true)
    }

    /// A content file by name: the delivered copy first, then the bundle.
    static func url(_ name: String, extension ext: String) -> URL? {
        if let delivered = deliveredFolder?.appendingPathComponent("\(name).\(ext)"),
            FileManager.default.fileExists(atPath: delivered.path)
        {
            return delivered
        }
        #if DEBUG
            // Test switch: act as a device build, whose bundle holds no intro content.
            if UserDefaults.standard.bool(forKey: "flows.intro.noBundle") { return nil }
        #endif
        return Bundle.main.url(forResource: name, withExtension: ext)
    }

    /// True when this part was removed here after use and has not come back.
    static func wasRemoved(_ part: Part) -> Bool {
        UserDefaults.standard.bool(forKey: part.removedKey)
    }

    /// Removes one part's delivered files. Returns how many files went.
    /// Does nothing on macOS, and never touches the bundle.
    @discardableResult
    static func remove(_ part: Part) -> Int {
        #if os(macOS)
            return 0
        #else
            guard let folder = deliveredFolder,
                let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path)
            else { return 0 }
            var gone = 0
            for name in names where part.owns(name) {
                if (try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))) != nil {
                    gone += 1
                }
            }
            if gone > 0 { UserDefaults.standard.set(true, forKey: part.removedKey) }
            // An empty folder goes too.
            if let left = try? FileManager.default.contentsOfDirectory(atPath: folder.path), left.isEmpty {
                try? FileManager.default.removeItem(at: folder)
            }
            return gone
        #endif
    }

    /// The words shown where removed content would have been.
    static let removedWords =
        "The intro pictures are not on this device. They are removed after use to save space. "
        + "To get them back, plug the device into the Mac and install them again."
}
