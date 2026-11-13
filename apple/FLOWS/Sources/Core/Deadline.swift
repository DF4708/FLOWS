// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import Foundation

/// A time limit on one piece of work (T1). Apple's geocoder, search and
/// directions calls can sit forever with no answer; every plan step runs
/// under one of these so the screen can never wait without end.
enum Deadline {
    /// Seconds each kind of step may take.
    static let geocodeSeconds = 10.0
    static let searchSeconds = 8.0
    static let directionsSeconds = 20.0
    static let otherDirectionsSeconds = 8.0
    static let wholePlanSeconds = 30.0

    /// The answer of `work`, or nil when `seconds` pass first. The loser is
    /// cancelled, not awaited: a call that ignores cancellation cannot hold
    /// the winner back.
    static func race<T: Sendable>(
        _ seconds: Double, _ work: @escaping @Sendable () async -> T?
    ) async -> T? {
        let gate = OneShot<T?>()
        let worker = Task { await gate.finish(await work()) }
        let timer = Task {
            try? await Task.sleep(for: .seconds(seconds))
            await gate.finish(nil)
        }
        let result = await gate.wait()
        worker.cancel()
        timer.cancel()
        return result
    }
}

/// Holds the first answer given and wakes whoever waits for it. Later
/// answers are dropped.
private actor OneShot<T: Sendable> {
    private var value: T?
    private var done = false
    private var waiter: CheckedContinuation<T, Never>?

    func finish(_ v: T) {
        guard !done else { return }
        done = true
        value = v
        if let waiter {
            self.waiter = nil
            waiter.resume(returning: v)
        }
    }

    func wait() async -> T {
        if done, let value { return value }
        return await withCheckedContinuation { waiter = $0 }
    }
}
