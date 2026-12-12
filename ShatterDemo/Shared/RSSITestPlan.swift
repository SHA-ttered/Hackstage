import Foundation

struct RSSITestStep: Equatable, Sendable {
    /// Grouped by prefix in the analyzer: A same spot, B board orientation, C body, D distance, E stability.
    let label: String
    let instruction: String
    let seconds: TimeInterval
}

/// The receiver-comparison test, done sitting down: receivers on a table, the attendee phone on a chair.
enum RSSITestPlan {
    static let standard: [RSSITestStep] = [
        .init(label: "A-3m-p1", instruction: "Attendee phone on the chair 3 m away, SOS on. A1, A2, Steward and Medic phones side by side on the table.", seconds: 60),
        .init(label: "A-3m-p2", instruction: "Move every receiver one place to the left (the leftmost goes to the right end).", seconds: 60),
        .init(label: "A-3m-p3", instruction: "Again: every receiver one place to the left.", seconds: 60),
        .init(label: "A-3m-p4", instruction: "Again: every receiver one place to the left.", seconds: 60),
        .init(label: "B-0", instruction: "Both ESP32 boards: antenna end pointing at the chair (0°).", seconds: 30),
        .init(label: "B-90", instruction: "Turn both boards 90° clockwise.", seconds: 30),
        .init(label: "B-180", instruction: "Turn both boards another 90° (antenna away from the chair).", seconds: 30),
        .init(label: "B-270", instruction: "Turn both boards another 90°.", seconds: 30),
        .init(label: "C-hand", instruction: "Boards back to 0°. Someone sits on the chair holding the attendee phone in hand.", seconds: 60),
        .init(label: "C-pocket", instruction: "Same person, attendee phone in a trouser pocket.", seconds: 60),
        .init(label: "C-steward-hand", instruction: "Attendee phone back on the chair. Someone at the table holds the Steward phone in hand.", seconds: 60),
        .init(label: "D-1m", instruction: "Steward phone back on the table. Move the chair to 1 m.", seconds: 45),
        .init(label: "D-6m", instruction: "Move the chair to 6 m.", seconds: 45),
        .init(label: "D-10m", instruction: "Move the chair to 10 m.", seconds: 45),
        .init(label: "E-static", instruction: "Chair back at 3 m. Nobody moves near it for 5 minutes.", seconds: 300),
    ]
}

/// Walks through a plan: a step starts when tapped, ends when its time is up, the next waits for a tap.
struct RSSITestRunner: Equatable, Sendable {
    let plan: [RSSITestStep]
    let index: Int
    let startedAt: Date?

    init(plan: [RSSITestStep] = RSSITestPlan.standard) {
        self.init(plan: plan, index: 0, startedAt: nil)
    }

    private init(plan: [RSSITestStep], index: Int, startedAt: Date?) {
        self.plan = plan
        self.index = index
        self.startedAt = startedAt
    }

    var current: RSSITestStep? { plan.indices.contains(index) ? plan[index] : nil }
    var isDone: Bool { index >= plan.count }
    var isRunning: Bool { startedAt != nil }

    func starting(at time: Date) -> RSSITestRunner {
        RSSITestRunner(plan: plan, index: index, startedAt: time)
    }

    /// Seconds left in the running step, or nil when none is running.
    func remaining(at now: Date) -> TimeInterval? {
        guard let startedAt, let current else { return nil }
        return max(current.seconds - now.timeIntervalSince(startedAt), 0)
    }

    /// The running step once its time is up.
    func finishedStep(at now: Date) -> RSSITestStep? {
        guard let left = remaining(at: now), left <= 0 else { return nil }
        return current
    }

    func advanced() -> RSSITestRunner {
        RSSITestRunner(plan: plan, index: min(index + 1, plan.count), startedAt: nil)
    }

    func goingBack() -> RSSITestRunner {
        RSSITestRunner(plan: plan, index: max(index - 1, 0), startedAt: nil)
    }
}
