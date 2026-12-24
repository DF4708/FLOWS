// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import CryptoKit
import Foundation
import Security
import os

/// ENCRYPTED-AT-REST storage for everything the app learns about the DRIVER —
/// where they go, when, how they drive, and what they pick.
///
/// The threat this answers: a phone that is lost, stolen, seized, or resold
/// with its filesystem readable. iOS Data Protection already covers a locked
/// device, but these files must survive `afterFirstUnlock` (background
/// training and arrival recording happen with the screen off), which leaves
/// them readable to anything that can walk the container on a running or
/// jailbroken device. A destination history is a map of someone's life —
/// home, work, doctor, church, the shelter they visited — so it gets its own
/// envelope: AES-GCM with a 256-bit key that lives ONLY in the Keychain, is
/// marked device-only, and is never synced to iCloud or copied into a backup.
/// (A Mac's login keychain can land in a backup; there the sealed files are
/// kept out of it instead — `keepOutOfBackups`.)
/// Without the key the files are noise.
///
/// Sealed with AES-GCM (authenticated): tampering is detected, not silently
/// consumed — a corrupted or forged behavior file reads as "no data" rather
/// than injecting bogus training rows.
///
/// The contract callers rely on: data is decrypted only into memory, only
/// while it is being read or trained on, and is re-sealed on every write.
/// Nothing plaintext ever touches disk — including the training export the
/// Rust trainer consumes, which is the most sensitive file of the set (raw
/// trip rows).
enum SecureBehaviorStore {
    static let service = "com.flows.app.behavior"

    /// Which key a file is sealed under.
    ///
    /// `.behavior` is everything the app LEARNS, and "Erase everything FLOWS
    /// has learned" destroys that key. `.favorites` is what the driver
    /// TYPED — Home, Work — which the same button must not touch: losing a
    /// saved home address because you asked the app to forget your habits
    /// would be a betrayal of the button's own wording. Separate key,
    /// separate lifetime; both device-only and absent from backups.
    enum Keyspace: String {
        case behavior = "behavior-data-key-v1"
        case favorites = "favorites-key-v1"
    }

    /// The Keychain service the keys are stored under. The test runner has
    /// its own, so a test never reads or changes the key of the installed app.
    #if FLOWS_TESTS
        static let keyService = service + ".tests"
    #else
        static let keyService = service
    #endif

    /// The Keychain as the key code uses it; tests pass one that refuses.
    struct Keychain: Sendable {
        var read: @Sendable (Keyspace) -> KeychainAnswer
        var add: @Sendable (Keyspace, Data) -> OSStatus
        var remove: @Sendable (Keyspace) -> Void

        static let live = Keychain(
            read: { keyspace in
                var query = item(keyspace)
                query[kSecReturnData as String] = true
                query[kSecMatchLimit as String] = kSecMatchLimitOne
                return SystemAnswers.keychainAnswer(query)
            },
            add: { keyspace, bytes in
                var add = item(keyspace)
                add[kSecValueData as String] = bytes
                add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
                return SecItemAdd(add as CFDictionary, nil)
            },
            remove: { SecItemDelete(item($0) as CFDictionary) })

        private static func item(_ keyspace: Keyspace) -> [String: Any] {
            [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: keyService,
                kSecAttrAccount as String: keyspace.rawValue,
            ]
        }
    }

    /// The device-only data key, created on first use and never exported.
    /// `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` mirrors SecureStore:
    /// available to background work after the first unlock, absent from
    /// backups, never synced.
    ///
    /// A key is made only when the Keychain says there is none. Every failed
    /// read used to count as "none": the key was deleted and a new one made,
    /// so one denied prompt could cost everything sealed under it.
    static func key(_ keyspace: Keyspace = .behavior, in keychain: Keychain = .live) -> SymmetricKey? {
        switch keychain.read(keyspace) {
        case .found(let data) where data.count == 32:
            return SymmetricKey(data: data)
        case .found:
            // Never one of ours: no file can be sealed under it, and keeping
            // it would stop every save for good.
            keychain.remove(keyspace)
        case .missing:
            break
        case .refused(let status):
            FlowsDiag.logThrottled(
                key: "behavior.keyRefused", .warn, "privacy",
                "the Keychain refused the data key (\(status)) — kept as it is")
            return nil
        }
        guard let bytes = RawBytes.secureRandom(32) else { return nil }
        switch keychain.add(keyspace, bytes) {
        case errSecSuccess:
            return SymmetricKey(data: bytes)
        case errSecDuplicateItem:
            // Another thread made one first: use that one.
            guard case .found(let data) = keychain.read(keyspace), data.count == 32 else { return nil }
            return SymmetricKey(data: data)
        default:
            return nil
        }
    }

    /// Files that are on disk but could not be opened because the Keychain
    /// or the file system refused. Their stores started empty, so a save
    /// would replace a good file with next to nothing: nothing is written
    /// over one until it is read, or erased. The next launch tries again.
    private static let unopened = OSAllocatedUnfairLock<Set<String>>(initialState: [])

    private static func hold(_ url: URL) {
        unopened.withLock { _ = $0.insert(url.standardizedFileURL.path) }
    }

    private static func release(_ url: URL) {
        unopened.withLock { _ = $0.remove(url.standardizedFileURL.path) }
    }

    private static func isHeld(_ url: URL) -> Bool {
        unopened.withLock { $0.contains(url.standardizedFileURL.path) }
    }

    /// The file's bytes; nil when there is none. One that is there and will
    /// not read (a phone not yet unlocked) is held.
    private static func contents(_ url: URL) -> Data? {
        guard let raw = try? Data(contentsOf: url) else {
            if FileManager.default.fileExists(atPath: url.path) { hold(url) }
            return nil
        }
        return raw.isEmpty ? nil : raw
    }

    /// Seal and write atomically. `false` means nothing was written — callers
    /// must treat that as "this learning did not persist", never as success.
    @discardableResult
    static func write(
        _ data: Data, to url: URL,
        keyspace: Keyspace = .behavior, keychain: Keychain = .live
    ) -> Bool {
        guard !isHeld(url) else {
            FlowsDiag.logThrottled(
                key: "behavior.held.\(url.lastPathComponent)", .warn, "privacy",
                "\(url.lastPathComponent) could not be opened at launch — not written over")
            return false
        }
        guard let key = key(keyspace, in: keychain),
            let sealed = try? AES.GCM.seal(data, using: key).combined
        else {
            FlowsDiag.logThrottled(
                key: "behavior.sealFail", .warn, "privacy",
                "could not seal behavior data — not persisted this time")
            return false
        }
        do {
            try sealed.write(to: url, options: .atomic)
            // Belt and braces with the app's own envelope: ask the OS for the
            // strongest protection class that still permits background work.
            try? FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                ofItemAtPath: url.path)
            keepOutOfBackups(url)
            return true
        } catch {
            return false
        }
    }

    /// A Mac keeps the key in the login keychain, which ignores the
    /// device-only class and which Time Machine backs up — so there the
    /// sealed files stay out of backups instead, and no backup holds both.
    /// Applied on every write (the atomic replace drops the flag) and every
    /// read (files sealed before this existed).
    private static func keepOutOfBackups(_ url: URL) {
        #if os(macOS)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var target = url
            try? target.setResourceValues(values)
        #endif
    }

    /// Read and open the envelope. nil = absent, unreadable, wrong key, or
    /// FAILED AUTHENTICATION (tampered). All four are "no data" — a behavior
    /// file that does not authenticate is never partially trusted.
    static func read(
        _ url: URL, keyspace: Keyspace = .behavior, keychain: Keychain = .live
    ) -> Data? {
        guard let raw = contents(url) else { return nil }
        guard let key = key(keyspace, in: keychain) else {
            hold(url)
            return nil
        }
        release(url)
        guard let opened = open(raw, with: key) else {
            logUnauthenticated(url)
            return nil
        }
        keepOutOfBackups(url)
        return opened
    }

    /// The envelope's contents, or nil — silently, so the plaintext upgrade
    /// can try it before anything is called tampered.
    private static func open(_ raw: Data, with key: SymmetricKey) -> Data? {
        guard let box = try? AES.GCM.SealedBox(combined: raw) else { return nil }
        return try? AES.GCM.open(box, using: key)
    }

    private static func logUnauthenticated(_ url: URL) {
        FlowsDiag.log(
            .warn, "privacy",
            "behavior file did not authenticate — ignoring \(url.lastPathComponent)")
    }

    /// Codable convenience.
    static func load<T: Decodable>(
        _ type: T.Type, from url: URL,
        keyspace: Keyspace = .behavior
    ) -> T? {
        read(url, keyspace: keyspace).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    @discardableResult
    static func save<T: Encodable>(
        _ value: T, to url: URL,
        keyspace: Keyspace = .behavior
    ) -> Bool {
        guard let data = try? JSONEncoder().encode(value) else { return false }
        let saved = write(data, to: url, keyspace: keyspace)
        // Said once in a while, never the contents: most callers (the learned
        // stores, the trail) drop this answer, and a full disk or a refused
        // Keychain read then lost the file in silence.
        if !saved {
            FlowsDiag.logThrottled(
                key: "behavior.save.\(url.lastPathComponent)", .warn, "privacy",
                "could not save \(url.lastPathComponent) — the copy in memory is ahead of the disk")
        }
        return saved
    }

    /// Read a behavior file, transparently upgrading a PLAINTEXT store left
    /// by an earlier build. Earlier versions wrote unencrypted JSON to these
    /// exact paths, so the upgrade is in-place: if the sealed read fails but
    /// the bytes parse as JSON, they are re-sealed at the same path and the
    /// plaintext is overwritten before being replaced. A driver who updates
    /// keeps their history and stops leaving it in the clear, with no action
    /// and no data loss.
    ///
    /// The plaintext is expected here, so it is not reported: this used to
    /// go through `read`, which logged every old file as one that "did not
    /// authenticate" before upgrading it. Only bytes that are neither
    /// sealed nor JSON still earn that warning.
    static func readMigrating(_ url: URL, keychain: Keychain = .live) -> Data? {
        guard let raw = contents(url) else { return nil }
        guard let dataKey = key(in: keychain) else {
            // No key today. An old plaintext file is used as it is and
            // upgraded another day: scrambling it first would lose it, as
            // the sealed copy cannot be written. A sealed one is held.
            if (try? JSONSerialization.jsonObject(with: raw)) != nil { return raw }
            hold(url)
            return nil
        }
        release(url)
        if let opened = open(raw, with: dataKey) {
            keepOutOfBackups(url)
            return opened
        }
        guard (try? JSONSerialization.jsonObject(with: raw)) != nil else {
            logUnauthenticated(url)
            return nil
        }
        // Overwrite the plaintext bytes in place, THEN write the sealed copy.
        // If the random source refuses, zeros still overwrite the plaintext.
        let noise = RawBytes.secureRandom(raw.count) ?? Data(count: raw.count)
        try? noise.write(to: url, options: .atomic)
        guard write(raw, to: url, keychain: keychain) else { return raw }
        FlowsDiag.log(
            .info, "privacy",
            "upgraded \(url.lastPathComponent) to encrypted storage")
        return raw
    }

    /// Best-effort secure delete: overwrite with random bytes of the same
    /// length, then remove. On a flash-translation layer this cannot
    /// guarantee the old blocks are gone — it removes the easy recovery, and
    /// the encryption above is what actually protects the data.
    static func shred(_ url: URL) {
        if let size =
            (try? FileManager.default
                .attributesOfItem(atPath: url.path)[.size] as? Int) ?? nil, size > 0
        {
            // If the random source refuses, zeros still overwrite the file.
            let noise = RawBytes.secureRandom(size) ?? Data(count: size)
            try? noise.write(to: url, options: .atomic)
        }
        try? FileManager.default.removeItem(at: url)
        release(url)
    }

    /// Drop the encryption key, so any copy of a behavior file that escaped
    /// — a backup, a forensic image — is permanently undecryptable.
    ///
    /// Shredding the plaintext is not enough on its own: each store shreds
    /// its OWN file when the driver erases, but until the key goes too, an
    /// escaped ciphertext is still readable. This is the last step of
    /// "erase everything FLOWS has learned", and without it that promise
    /// was only half kept.
    /// The ONE queue every behaviour store seals on.
    ///
    /// It exists so erasing is ordered. The stores each had a private queue
    /// and the erase button deleted the key synchronously, so a snapshot
    /// enqueued a moment earlier could run AFTER the key was gone — find no
    /// key, mint a fresh one, and write the driver's learned history back to
    /// disk perfectly readable. The confirmation said "back to knowing
    /// nothing" while the data was being re-sealed behind it.
    ///
    /// One FIFO queue means every pending seal lands under the OLD key
    /// before the delete runs, leaving ciphertext nothing can open.
    static let persistQueue = DispatchQueue(
        label: "com.flows.behavior.persist", qos: .utility)

    /// Destroys the LEARNED-data key only. The favourites key is the
    /// driver's own typed addresses and is not part of "what FLOWS learned".
    static func destroyKey() {
        persistQueue.async {
            SecItemDelete(
                [
                    kSecClass as String: kSecClassGenericPassword,
                    kSecAttrService as String: keyService,
                    kSecAttrAccount as String: Keyspace.behavior.rawValue,
                ] as CFDictionary)
            FlowsDiag.log(.info, "privacy", "behavior data erased and key destroyed")
        }
    }
}
