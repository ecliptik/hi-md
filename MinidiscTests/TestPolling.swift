import Foundation

/// The limit for a loop that polls until something asynchronous happens.
///
/// It passes only when the time is up *and* the condition has been checked often enough. A full
/// run starts about 2,000 tests at once, and each trip to the main actor then queues behind the
/// others: a wall-clock limit alone can run out after one or two checks, before the awaited work
/// has had a turn. Counting checks gives that work its turns, and costs nothing in an idle run,
/// where the checks are done well before the time is up.
///
/// Use it as `var deadline = PollDeadline(.seconds(5)); while !(condition), !deadline.hasPassed() { sleep }`.
nonisolated struct PollDeadline {
    private let end: ContinuousClock.Instant
    private var checksLeft = 200

    init(_ timeout: Duration) { end = .now + timeout }

    /// Call once per check.
    mutating func hasPassed() -> Bool {
        checksLeft -= 1
        return checksLeft < 0 && ContinuousClock.now >= end
    }
}

/// Polls `condition` until it holds or `timeout` passes, and returns whether it held.
///
/// Use this instead of a fixed sleep before asserting that something asynchronous happened: a full
/// parallel run can delay a main-actor task far past a few milliseconds, while a successful poll
/// still returns as soon as the condition is true. See `PollDeadline` for how the limit works.
@MainActor
func pollUntil(
    timeout: Duration = .seconds(5),
    interval: Duration = .milliseconds(10),
    _ condition: @MainActor () async -> Bool
) async -> Bool {
    var deadline = PollDeadline(timeout)
    while !deadline.hasPassed() {
        if await condition() { return true }
        try? await Task.sleep(for: interval)
    }
    return await condition()
}
