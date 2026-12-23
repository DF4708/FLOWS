// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import CoreLocation
import CryptoKit
import Security
import XCTest
import os

/// The behavioral-learning layer: encrypted storage, the personal ETA
/// correction, contextual destination prediction, relocation detection, the
/// choice log, and the on-device head fine-tune.
final class LearningAndPrivacyTests: XCTestCase {

    private func tempDir() -> URL {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("flows-learn-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: encryption at rest

    /// The whole point: what lands on disk must not be readable, and must
    /// round-trip exactly through the sealed path.
    func testBehaviorDataIsUnreadableOnDiskButRoundTrips() throws {
        let url = tempDir().appendingPathComponent("secret.json")
        let secret = "1600 Pennsylvania Ave, home, 07:45 Tuesday"
        XCTAssertTrue(SecureBehaviorStore.write(Data(secret.utf8), to: url))

        // On-disk bytes contain none of the plaintext.
        let onDisk = try Data(contentsOf: url)
        XCTAssertFalse(onDisk.isEmpty)
        XCTAssertNil(String(data: onDisk, encoding: .utf8)?.range(of: "Pennsylvania"))
        XCTAssertNil(onDisk.range(of: Data(secret.utf8)))

        // …and the app reads it back byte-for-byte.
        XCTAssertEqual(
            SecureBehaviorStore.read(url).map { String(decoding: $0, as: UTF8.self) },
            secret)
    }

    /// A tampered or truncated file authenticates as garbage and reads as NO
    /// DATA — never as partially-trusted content.
    func testTamperedBehaviorFileIsRejected() throws {
        let url = tempDir().appendingPathComponent("tampered.json")
        SecureBehaviorStore.write(Data("{\"a\":1}".utf8), to: url)
        var bytes = try Data(contentsOf: url)
        bytes[bytes.count - 1] ^= 0xFF  // flip a byte in the tag
        try bytes.write(to: url)
        XCTAssertNil(SecureBehaviorStore.read(url))
    }

    /// A plaintext store written by an earlier build is upgraded in place:
    /// the history survives and the clear copy stops existing.
    func testPlaintextStoreIsUpgradedInPlace() throws {
        let url = tempDir().appendingPathComponent("legacy.json")
        let legacy = #"{"places":["home","work"]}"#
        try Data(legacy.utf8).write(to: url)

        let recovered = SecureBehaviorStore.readMigrating(url)
        XCTAssertEqual(recovered.map { String(decoding: $0, as: UTF8.self) }, legacy)
        // The file on disk is now sealed, not the original text.
        let after = try Data(contentsOf: url)
        XCTAssertNil(after.range(of: Data(legacy.utf8)))
        // And a second read comes back through the sealed path.
        XCTAssertEqual(
            SecureBehaviorStore.read(url).map { String(decoding: $0, as: UTF8.self) },
            legacy)
    }

    /// The upgrade is expected, so it is not reported as tampering: every
    /// old file used to log "did not authenticate" just before the line
    /// saying it had been upgraded.
    func testThePlaintextUpgradeDoesNotWarnAboutTampering() async throws {
        let name = "legacy-\(UUID().uuidString).json"
        let url = tempDir().appendingPathComponent(name)
        try Data(#"{"a":1}"#.utf8).write(to: url)
        XCTAssertNotNil(SecureBehaviorStore.readMigrating(url))

        // The journal is fed by fire-and-forget tasks: wait for the upgrade
        // line, then check nothing called the same file tampered.
        var lines: [String] = []
        for _ in 0..<50 {
            lines = await FlowsDiag.shared.recent(400)
            if lines.contains(where: { $0.contains("upgraded \(name)") }) { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertTrue(lines.contains { $0.contains("upgraded \(name)") })
        XCTAssertFalse(lines.contains { $0.contains("did not authenticate — ignoring \(name)") })
    }

    #if os(macOS)
        /// A Mac's login keychain ignores the device-only class and rides Time
        /// Machine, so the sealed files stay out of backups: a backup must never
        /// hold both the key and the data.
        func testSealedFilesStayOutOfMacBackups() throws {
            let url = tempDir().appendingPathComponent("sealed.json")
            XCTAssertTrue(SecureBehaviorStore.write(Data("{}".utf8), to: url))
            let values = try url.resourceValues(forKeys: [.isExcludedFromBackupKey])
            XCTAssertEqual(values.isExcludedFromBackup, true)
        }
    #endif

    // MARK: a Keychain that refuses

    /// A Keychain in memory that can be told to refuse, and counts changes.
    private final class FakeKeychain: Sendable {
        struct State {
            var item: Data?
            var refuses = false
            var adds = 0
            var removes = 0
            /// A key another thread stores between our read and our add.
            var rival: Data?
        }
        let state = OSAllocatedUnfairLock(initialState: State())

        var keychain: SecureBehaviorStore.Keychain {
            SecureBehaviorStore.Keychain(
                read: { [state] _ in
                    state.withLock {
                        if $0.refuses { return .refused(errSecAuthFailed) }
                        return $0.item.map { .found($0) } ?? .missing
                    }
                },
                add: { [state] _, bytes in
                    state.withLock {
                        $0.adds += 1
                        if let rival = $0.rival { $0.item = rival }
                        guard $0.item == nil else { return errSecDuplicateItem }
                        $0.item = bytes
                        return errSecSuccess
                    }
                },
                remove: { [state] _ in
                    state.withLock {
                        $0.removes += 1
                        $0.item = nil
                    }
                })
        }
    }

    private func bytes(_ key: SymmetricKey?) -> Data? {
        key.map { $0.withUnsafeBytes { Data($0) } }
    }

    /// One denied prompt used to cost the key, and with it every sealed file.
    func testARefusedReadLeavesTheKeyAlone() {
        let fake = FakeKeychain()
        let first = bytes(SecureBehaviorStore.key(in: fake.keychain))
        XCTAssertEqual(first?.count, 32)
        fake.state.withLock { $0.refuses = true }
        XCTAssertNil(SecureBehaviorStore.key(in: fake.keychain))
        XCTAssertEqual(fake.state.withLock { $0.adds }, 1)
        XCTAssertEqual(fake.state.withLock { $0.removes }, 0)
        fake.state.withLock { $0.refuses = false }
        XCTAssertEqual(bytes(SecureBehaviorStore.key(in: fake.keychain)), first)
    }

    /// The same against the Keychain itself, under the tests' own name.
    func testARefusedReadLeavesTheStoredItemAlone() {
        XCTAssertEqual(SecureBehaviorStore.keyService, "com.flows.app.behavior.tests")
        let before = bytes(SecureBehaviorStore.key())
        XCTAssertNotNil(before)
        var refusing = SecureBehaviorStore.Keychain.live
        refusing.read = { _ in .refused(errSecInteractionNotAllowed) }
        XCTAssertNil(SecureBehaviorStore.key(in: refusing))
        XCTAssertEqual(bytes(SecureBehaviorStore.key()), before)
    }

    func testAKeyIsMadeOnlyWhenThereIsNone() {
        // An item of the wrong size opens nothing, so it is replaced.
        let odd = FakeKeychain()
        odd.state.withLock { $0.item = Data([1, 2, 3]) }
        XCTAssertEqual(bytes(SecureBehaviorStore.key(in: odd.keychain))?.count, 32)
        XCTAssertEqual(odd.state.withLock { $0.removes }, 1)
        // Two threads making the first key end up with the same one.
        let raced = FakeKeychain()
        let rival = Data(repeating: 7, count: 32)
        raced.state.withLock { $0.rival = rival }
        XCTAssertEqual(bytes(SecureBehaviorStore.key(in: raced.keychain)), rival)
        XCTAssertEqual(raced.state.withLock { $0.removes }, 0)
    }

    /// A store that could not be opened starts empty. Saving that once the
    /// Keychain answers again must not replace the good file.
    func testAFileThatCouldNotBeOpenedIsNotWrittenOver() throws {
        let fake = FakeKeychain()
        let keychain = fake.keychain
        let reads: [(URL) -> Data?] = [
            { SecureBehaviorStore.read($0, keychain: keychain) },
            { SecureBehaviorStore.readMigrating($0, keychain: keychain) },
        ]
        for read in reads {
            let url = tempDir().appendingPathComponent("history.json")
            let history = Data(#"{"trips":900}"#.utf8)
            let empty = Data(#"{"trips":0}"#.utf8)
            XCTAssertTrue(SecureBehaviorStore.write(history, to: url, keychain: keychain))
            let sealed = try Data(contentsOf: url)

            fake.state.withLock { $0.refuses = true }
            XCTAssertNil(read(url))
            fake.state.withLock { $0.refuses = false }
            XCTAssertFalse(SecureBehaviorStore.write(empty, to: url, keychain: keychain))
            XCTAssertEqual(try Data(contentsOf: url), sealed)

            // Opened again, it saves again.
            XCTAssertEqual(read(url), history)
            XCTAssertTrue(SecureBehaviorStore.write(empty, to: url, keychain: keychain))

            // Erasing frees the path too.
            fake.state.withLock { $0.refuses = true }
            XCTAssertNil(read(url))
            fake.state.withLock { $0.refuses = false }
            SecureBehaviorStore.shred(url)
            XCTAssertTrue(SecureBehaviorStore.write(empty, to: url, keychain: keychain))
        }
    }

    /// A phone not yet unlocked refuses the file, not only the key.
    func testAFileTheSystemWillNotReadIsNotWrittenOver() throws {
        let url = tempDir().appendingPathComponent("locked.json")
        let keychain = FakeKeychain().keychain
        XCTAssertTrue(SecureBehaviorStore.write(Data("{}".utf8), to: url, keychain: keychain))
        let files = FileManager.default
        try files.setAttributes([.posixPermissions: 0], ofItemAtPath: url.path)
        XCTAssertNil(SecureBehaviorStore.read(url, keychain: keychain))
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        XCTAssertFalse(SecureBehaviorStore.write(Data("[]".utf8), to: url, keychain: keychain))
        XCTAssertEqual(SecureBehaviorStore.read(url, keychain: keychain), Data("{}".utf8))
    }

    /// The upgrade scrambles the old plaintext before sealing it, so with no
    /// key it must leave the file alone.
    func testAPlaintextFileIsLeftAloneWhileThereIsNoKey() throws {
        let fake = FakeKeychain()
        fake.state.withLock { $0.refuses = true }
        let url = tempDir().appendingPathComponent("legacy.json")
        let legacy = Data(#"{"places":["home"]}"#.utf8)
        try legacy.write(to: url)
        XCTAssertEqual(SecureBehaviorStore.readMigrating(url, keychain: fake.keychain), legacy)
        XCTAssertEqual(try Data(contentsOf: url), legacy)
        fake.state.withLock { $0.refuses = false }
        XCTAssertEqual(SecureBehaviorStore.readMigrating(url, keychain: fake.keychain), legacy)
        XCTAssertNotEqual(try Data(contentsOf: url), legacy)
    }

    // MARK: personal ETA correction

    func testETACorrectionLearnsAndClamps() {
        var p = DrivingProfile()
        XCTAssertEqual(p.etaMultiplier, 1)  // unearned → no effect

        // A driver who consistently takes 20% longer than the estimate.
        for _ in 0..<8 { p.recordArrival(predicted: 3600, actual: 4320) }
        XCTAssertGreaterThan(p.etaMultiplier, 1.1)
        XCTAssertLessThan(p.etaMultiplier, 1.3)
        XCTAssertTrue(p.etaDescription.contains("longer"))

        // Clamped no matter what the history says.
        var extreme = DrivingProfile()
        for _ in 0..<50 { extreme.recordArrival(predicted: 3600, actual: 6300) }
        XCTAssertLessThanOrEqual(extreme.etaMultiplier, DrivingProfile.clampHigh)
    }

    /// A lunch stop is not evidence about driving pace: chosen stop time is
    /// removed, and an implausible ratio (an abandoned trip, a closure) is
    /// discarded rather than allowed to inflate every ETA in the app.
    func testETACorrectionIgnoresStopsAndOutliers() {
        var p = DrivingProfile()
        // 1 h predicted, 2 h elapsed, but 1 h of it was a chosen stop →
        // exactly on pace, so no correction accrues.
        p.recordArrival(predicted: 3600, actual: 7200, stoppedSeconds: 3600)
        XCTAssertEqual(p.etaSamples, 1)
        XCTAssertEqual(p.etaMultiplier, 1)

        var outliers = DrivingProfile()
        for _ in 0..<10 { outliers.recordArrival(predicted: 3600, actual: 36_000) }
        XCTAssertEqual(outliers.etaSamples, 0)  // 10× is not driving style
        XCTAssertEqual(outliers.etaMultiplier, 1)
    }

    func testPersonalPaceAppliesOnlyWhenEarned() {
        let routes: [PlannedRoute] = []
        XCTAssertTrue(RouteService.applyPersonalPace(routes, multiplier: 1.2).isEmpty)
        // A multiplier of exactly 1 must not rewrite anything.
        XCTAssertTrue(RouteService.applyPersonalPace(routes, multiplier: 1).isEmpty)
    }

    // MARK: contextual destination prediction

    private func evidence(
        _ id: String, context: Int = 0, time: Int = 0, total: Int = 0, daysAgo: Double = 1
    ) -> DestinationPrediction.Evidence {
        var e = DestinationPrediction.Evidence(
            id: id, name: id,
            coordinate: CLLocationCoordinate2D(latitude: 43, longitude: -89))
        e.contextHits = context
        e.timeHits = time
        e.totalHits = total
        e.lastUsed = Date().timeIntervalSince1970 - daysAgo * 86_400
        return e
    }

    /// The whole point of context: at 7am on a weekday the office should
    /// beat the restaurant the driver visits more often overall.
    func testContextBeatsRawFrequency() {
        let now = Date().timeIntervalSince1970
        let ranked = DestinationPrediction.rank(
            [
                evidence("Office", context: 9, time: 12, total: 30),
                evidence("Favorite diner", context: 0, time: 1, total: 44),
            ], now: now)
        XCTAssertEqual(ranked.first?.name, "Office")
        XCTAssertEqual(ranked.first?.reason, "You usually go here about now")
        XCTAssertEqual(ranked.first?.score ?? 0, 1.0, accuracy: 1e-9)  // normalized
    }

    func testPredictionDecaysWithRecencyAndSkipsUnvisited() {
        let now = Date().timeIntervalSince1970
        let ranked = DestinationPrediction.rank(
            [
                evidence("Stale", context: 4, total: 20, daysAgo: 200),
                evidence("Fresh", context: 3, total: 12, daysAgo: 1),
                evidence("Never", context: 0, time: 0, total: 0),
            ], now: now)
        XCTAssertEqual(ranked.first?.name, "Fresh")
        XCTAssertFalse(ranked.contains { $0.name == "Never" })  // no evidence, no guess
    }

    /// A weak guess about where someone is going is worse than silence.
    func testConfidenceGateWithholdsWeakPredictions() {
        let now = Date().timeIntervalSince1970
        let weak = DestinationPrediction.rank([evidence("Somewhere", total: 1)], now: now)
        XCTAssertFalse(DestinationPrediction.isConfident(weak, minimumEvidence: 1))
        let strong = DestinationPrediction.rank([evidence("Work", context: 8, total: 20)], now: now)
        XCTAssertTrue(DestinationPrediction.isConfident(strong, minimumEvidence: 8))
        XCTAssertFalse(DestinationPrediction.isConfident([], minimumEvidence: 99))
    }

    // MARK: relocation

    /// A driver who MOVES gets a new everyday center — but only after the
    /// new city has genuinely taken over. All-time counts alone could never
    /// notice this: the old home keeps its lead for years.
    func testHomeMovesOnlyForASustainedRelocation() {
        let now = Date().timeIntervalSince1970
        let day = 86_400.0
        var store = SeasonalStore()
        // Two years of departures from the old home.
        for i in 0..<300 {
            store.recordOrigin(lat: 430, lon: -894, t: now - (700 - Double(i)) * day)
        }
        let old = (lat: 430, lon: -894)
        XCTAssertEqual(store.learnedHome(now: now, currentHome: old).map { Int($0.lat * 10) }, 430)

        // A two-week work trip must NOT move home.
        var visiting = store
        for i in 0..<14 {
            visiting.recordOrigin(lat: 419, lon: -874, t: now - (14 - Double(i)) * day)
        }
        XCTAssertEqual(
            visiting.learnedHome(now: now, currentHome: old).map { Int($0.lat * 10) },
            430, "a two-week trip is not a move")

        // Six weeks of daily departures from the new city IS a move.
        var moved = store
        for i in 0..<45 {
            moved.recordOrigin(lat: 419, lon: -874, t: now - (45 - Double(i)) * day)
        }
        XCTAssertEqual(
            moved.learnedHome(now: now, currentHome: old).map { Int($0.lat * 10) },
            419, "six weeks of daily departures is a relocation")
    }

    // MARK: choice log

    func testChoiceLogKeepsTheRejectedAlternatives() {
        var log = ChoiceLog()
        let options = (0..<4).map { i in
            ChoiceLog.Option(
                aheadMiles: Double(i), detourMiles: Double(i) * 0.5,
                shownRank: i, chosen: i == 2)
        }
        log.record(
            ChoiceLog.Event(
                kind: "gas", t: 0, hourBucket: 2,
                weekend: false, options: options))
        XCTAssertEqual(log.events.count, 1)
        // The losers are what make a weight identifiable — they must survive.
        XCTAssertEqual(log.events[0].options.count, 4)
        XCTAssertEqual(log.events[0].options.filter(\.chosen).count, 1)
        XCTAssertEqual(log.events[0].options.first(where: \.chosen)?.shownRank, 2)

        // An event with no chosen row carries no label and is dropped.
        log.record(
            ChoiceLog.Event(
                kind: "gas", t: 0, hourBucket: 2, weekend: false,
                options: [ChoiceLog.Option(chosen: false)]))
        XCTAssertEqual(log.events.count, 1)
    }

    func testChoiceLogIsBounded() {
        var log = ChoiceLog()
        for i in 0..<(ChoiceLog.cap + 50) {
            log.record(
                ChoiceLog.Event(
                    kind: "food", t: Double(i), hourBucket: 0, weekend: false,
                    options: [ChoiceLog.Option(shownRank: 0, chosen: true)]))
        }
        XCTAssertEqual(log.events.count, ChoiceLog.cap)
        XCTAssertEqual(log.events.last?.t, Double(ChoiceLog.cap + 49))  // newest kept
    }

    // MARK: habit-cache coverage + stable feature encoding

    /// (The POI-kind → habit-category mapping itself lives on `POIService`,
    /// which is outside this test target. It needs no test: the mapping is
    /// an EXHAUSTIVE switch, so the compiler already refuses to build if a
    /// new POI kind is added without an explicit learn-or-exclude decision —
    /// a stronger guarantee than an assertion, and the reason the five
    /// dropped kinds were a deliberate-looking `nil` rather than an
    /// oversight the type system could have caught.)

    /// The learning feature encoding must be FROZEN: appending a category
    /// cannot be allowed to renumber existing ones (which `allCases
    /// .firstIndex` did, silently changing what "fuel" meant).
    func testCategoryFeatureIndexIsStable() {
        XCTAssertEqual(EverydayCategory.food.featureIndex, 0)
        XCTAssertEqual(EverydayCategory.fuel.featureIndex, 1)
        XCTAssertEqual(EverydayCategory.gyms.featureIndex, 7)
        // Appended cases take NEW values, never reusing an existing one.
        XCTAssertEqual(EverydayCategory.parking.featureIndex, 8)
        XCTAssertEqual(EverydayCategory.showers.featureIndex, 9)
        let indices = EverydayCategory.allCases.map(\.featureIndex)
        XCTAssertEqual(Set(indices).count, indices.count, "feature indices must be unique")
        XCTAssertTrue(indices.allSatisfy { $0 < EverydayCategory.featureIndexSpace })
        // The normalised feature for an existing category is unchanged by
        // the append, because the divisor is fixed rather than allCases.count.
        let v = EverydayFeatures.vector(
            hourBucket: 2, weekend: false, startLat: 43, startLon: -89,
            placeLat: 43.1, placeLon: -89.1, category: .fuel)
        XCTAssertEqual(v.count, EverydayFeatures.count)
        XCTAssertEqual(v.last ?? 0, 1.0 / 16.0, accuracy: 1e-12)
    }

    // MARK: driver shower reports (the crowd-correction path)

    /// A driver standing in the building outranks a spreadsheet about it.
    /// `disprove` was implemented and persisted with nothing able to call
    /// it, and the brand city-table short-circuited ahead of the report even
    /// when one existed.
    func testDriverShowerReportOutranksTheBrandTable() {
        let lat = 41.1234
        let lon = -95.4321
        // The report lands in the test runner's own preferences, which
        // persist between runs: left behind, the next run of this class
        // alone found the stop already disproved.
        let reportsKey = "flows.showersDisproved"
        UserDefaults.standard.removeObject(forKey: reportsKey)
        defer { UserDefaults.standard.removeObject(forKey: reportsKey) }
        XCTAssertFalse(ShowerAvailability.isDisproved(lat: lat, lon: lon))
        // Brand knowledge alone claims showers at a big-chain truck stop.
        XCTAssertEqual(
            ShowerAvailability.forStop(named: "Love's Travel Stop"), .standard)
        // After a driver reports otherwise, the ladder returns .disproven.
        ShowerAvailability.disprove(lat: lat, lon: lon)
        XCTAssertTrue(ShowerAvailability.isDisproved(lat: lat, lon: lon))
        XCTAssertEqual(
            ShowerAvailability.forStop(named: "Love's Travel Stop", lat: lat, lon: lon),
            .disproven)
        // A different stop is unaffected — the report is location-scoped.
        XCTAssertNotEqual(
            ShowerAvailability.forStop(
                named: "Love's Travel Stop",
                lat: lat + 1, lon: lon + 1),
            .disproven)
    }

    /// Each report is a truck stop the driver stood in; erasing what FLOWS
    /// learned left the list behind.
    func testErasingDropsTheShowerReports() {
        let lat = 41.2345
        let lon = -95.5432
        let reportsKey = "flows.showersDisproved"
        UserDefaults.standard.removeObject(forKey: reportsKey)
        defer { UserDefaults.standard.removeObject(forKey: reportsKey) }
        ShowerAvailability.disprove(lat: lat, lon: lon)
        XCTAssertTrue(ShowerAvailability.isDisproved(lat: lat, lon: lon))
        ShowerAvailability.eraseReports()
        XCTAssertFalse(ShowerAvailability.isDisproved(lat: lat, lon: lon))
        XCTAssertNil(UserDefaults.standard.object(forKey: reportsKey))
    }

    // MARK: erase reaches the in-memory copies

    /// The erased driving profile was sealed again within a minute: the
    /// vehicle kept the learned speed and idle it had been seeded with, and
    /// the next navigation fix wrote them back. The erase resets them first.
    @MainActor
    func testDrivingHabitsResetToTheUntrainedShape() throws {
        let suite = "flows.tests.habits.reset"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let vehicle = VehicleStore(defaults: defaults)
        let untrained = (vehicle.averageSpeedMph, vehicle.idleFraction)

        vehicle.restoreDriving(averageSpeedMph: 31, idleFraction: 0.2)
        XCTAssertEqual(vehicle.averageSpeedMph, 31, accuracy: 1e-9)

        vehicle.resetDrivingHabits()
        XCTAssertEqual(vehicle.averageSpeedMph, untrained.0, accuracy: 1e-9)
        XCTAssertEqual(vehicle.idleFraction, untrained.1, accuracy: 1e-9)
    }

    // MARK: credentials move out of plaintext preferences

    /// The ratings and fuel-price keys were plain preferences, which ride
    /// every backup. One launch moves each into the Keychain and removes
    /// the preference copy — only once the Keychain copy reads back.
    func testAPlaintextKeyMovesToTheKeychainAndLeavesThePreferences() throws {
        let suite = "flows.tests.securestore.migrate"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let account = "tests.migrate.\(UUID().uuidString)"
        defer {
            defaults.removePersistentDomain(forName: suite)
            SecureStore.set(nil, for: account)
        }
        defaults.set("abc123", forKey: "flows.someKey")

        let moved = SecureStore.migrateFromDefaults(
            key: account, defaultsKey: "flows.someKey",
            defaults: defaults)
        XCTAssertEqual(moved, "abc123")
        XCTAssertEqual(SecureStore.get(account), "abc123")
        XCTAssertNil(defaults.object(forKey: "flows.someKey"))

        // The next launch reads the Keychain copy; nothing is left to move.
        XCTAssertEqual(
            SecureStore.migrateFromDefaults(
                key: account, defaultsKey: "flows.someKey",
                defaults: defaults), "abc123")
    }

    // MARK: on-device fine-tune

    private func flatHead() -> LearnedHead {
        LearnedHead(
            w1: (0..<4).map { _ in [Double](repeating: 0.1, count: RouteFeatures.count) },
            b1: [Double](repeating: 0, count: 4),
            w2: [Double](repeating: 0.1, count: 4),
            b2: 0, version: 1)
    }

    private func rows(target: Double, count: Int) -> [[String: Double]] {
        (0..<count).map { i in
            [
                "oLat": 43, "oLon": -89, "dLat": 44, "dLon": -88,
                "week": Double(i % 52), "target": target, "weight": 1, "crossCountry": 0,
            ]
        }
    }

    /// A fine-tune must MOVE the model toward the driver's observations —
    /// and must remain anchored, so a handful of trips can refine the
    /// national baseline but never overwrite it.
    func testFineTuneImprovesFitAndStaysAnchored() throws {
        let base = flatHead()
        let observations = rows(target: 0.8, count: 40)
        let tuned = try XCTUnwrap(RouteHeadTrainer.fineTune(base: base, rows: observations))

        let before = try XCTUnwrap(RouteHeadTrainer.meanSquaredError(base, rows: observations))
        let after = try XCTUnwrap(RouteHeadTrainer.meanSquaredError(tuned, rows: observations))
        XCTAssertLessThan(after, before, "fine-tune must fit the driver's own data better")
        XCTAssertEqual(tuned.tunedOnDevice, true)
        XCTAssertEqual(tuned.inputWidth, RouteFeatures.count)

        // Anchoring: weights move, but stay in the baseline's neighborhood.
        for (row, baseRow) in zip(tuned.w1, base.w1) {
            for (w, b) in zip(row, baseRow) {
                XCTAssertLessThan(abs(w - b), 0.5, "anchor must prevent runaway drift")
            }
        }
    }

    func testFineTuneRefusesEmptyOrMismatchedInput() {
        let base = flatHead()
        XCTAssertNil(RouteHeadTrainer.fineTune(base: base, rows: []))
        let stale = LearnedHead(w1: [[0.1, 0.2]], b1: [0], w2: [0.1], b2: 0, version: 1)
        XCTAssertNil(RouteHeadTrainer.fineTune(base: stale, rows: rows(target: 0.5, count: 5)))
    }

    /// A fresh install clears the Keychain an earlier install left; an
    /// update never does. Every sign of an earlier launch keeps it.
    func testOnlyAFreshInstallClearsTheKeychain() {
        XCTAssertTrue(
            FreshInstall.isFresh(
                markerPresent: false, preferenceKeys: [],
                supportFileCount: 0))
        // Keys the system writes into the app's domain are not FLOWS's.
        XCTAssertTrue(
            FreshInstall.isFresh(
                markerPresent: false,
                preferenceKeys: ["AKLastLocale", "NSLanguages"],
                supportFileCount: 0))
        // Launched before (this build or one from before the marker).
        XCTAssertFalse(
            FreshInstall.isFresh(
                markerPresent: true, preferenceKeys: [],
                supportFileCount: 0))
        XCTAssertFalse(
            FreshInstall.isFresh(
                markerPresent: false,
                preferenceKeys: ["flows.lastUsed"],
                supportFileCount: 0))
        XCTAssertFalse(
            FreshInstall.isFresh(
                markerPresent: false, preferenceKeys: [],
                supportFileCount: 1))
        XCTAssertEqual(
            Set(FreshInstall.keychainServices),
            ["com.flows.app.secure", "com.flows.app.behavior"])
    }
}

/// A connected car's sign-in survives anything short of Smartcar refusing
/// it. Every failed refresh — no signal in a parking garage, a timeout, a
/// server error — used to delete the refresh token and demand the whole
/// sign-in again.
final class SmartcarExchangeTests: XCTestCase {
    func testOnlyTheTokenServerSayingNoEndsTheSignIn() {
        XCTAssertEqual(SmartcarLink.exchangeOutcome(statusCode: 200, hasAccessToken: true), .ok)
        // invalid_grant (revoked or expired) and a refused client.
        XCTAssertEqual(
            SmartcarLink.exchangeOutcome(statusCode: 400, hasAccessToken: false),
            .rejected)
        XCTAssertEqual(
            SmartcarLink.exchangeOutcome(statusCode: 401, hasAccessToken: false),
            .rejected)
    }

    func testNoAnswerOrAServerHiccupKeepsTheSignIn() {
        XCTAssertEqual(
            SmartcarLink.exchangeOutcome(statusCode: nil, hasAccessToken: false),
            .unreachable)
        XCTAssertEqual(
            SmartcarLink.exchangeOutcome(statusCode: 503, hasAccessToken: false),
            .unreachable)
        XCTAssertEqual(
            SmartcarLink.exchangeOutcome(statusCode: 429, hasAccessToken: false),
            .unreachable)
        // A 200 with no token in it says nothing about the grant either.
        XCTAssertEqual(
            SmartcarLink.exchangeOutcome(statusCode: 200, hasAccessToken: false),
            .unreachable)
    }
}

/// Settings named the risk map's age with the raw bundle stamp, which read
/// like a timestamp on live data.
final class RiskMapDateTests: XCTestCase {
    func testTheBuildStampReadsAsAPlainDate() throws {
        let utc = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let usEnglish = Locale(identifier: "en_US")
        XCTAssertEqual(
            RiskFieldService.builtDate(
                "2026-07-04T11:39:45Z",
                locale: usEnglish, timeZone: utc),
            "July 4, 2026")
        XCTAssertNil(RiskFieldService.builtDate("not a date", locale: usEnglish, timeZone: utc))
    }
}
