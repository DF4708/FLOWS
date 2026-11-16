// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import Foundation

/// Demo keys for the development copy (owner, 2026-11-14): "plug them into
/// where the code needs them for now so I can demonstrate how the app would
/// work once I obtain an enterprise key."
///
/// `scripts/install_demo_keys.sh` copies a file git ignores into the app's
/// own folder. A Debug build reads it once at launch, moves each key it
/// knows into the Keychain, and deletes the file. The keys are in no build
/// and no commit, and a Release build has none of this code; it finds the
/// keys in the Keychain like any key pasted in Settings.
enum DemoKeys {
    static let fileName = "demo-keys.json"
    /// The Keychain names the app reads. Anything else in the file is left.
    static let known = ["googlePlaces.key", "yelp.key", "tomtom.key"]

    /// The keys of `data` the app knows, with their values. Pure.
    static func parse(_ data: Data) -> [String: String] {
        guard let all = try? JSONDecoder().decode([String: String].self, from: data) else {
            return [:]
        }
        var out: [String: String] = [:]
        for key in known {
            let value = (all[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { out[key] = value }
        }
        return out
    }

    /// Before anything reads the Keychain. Says how many keys it took, never
    /// which values.
    static func importIfPresent() {
        #if DEBUG
            guard
                let folder = FileManager.default
                    .urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            else { return }
            let file = folder.appendingPathComponent(fileName)
            guard let data = try? Data(contentsOf: file) else { return }
            let keys = parse(data)
            var stored = 0
            for (key, value) in keys where SecureStore.set(value, for: key) { stored += 1 }
            // The file goes only when every key is safely in the Keychain.
            if stored == keys.count { try? FileManager.default.removeItem(at: file) }
            FlowsDiag.log(.info, "privacy", "demo keys: \(stored) of \(keys.count) stored in the Keychain")
        #endif
    }
}
