import WorktimeDomain

/// Display-only setting. The source of truth remains the validated glance.
package enum MenuDisplayMode: String, CaseIterable {
    case countdown, worked, remaining, status, iconOnly

    package init(storedValue: String?) {
        self = storedValue.flatMap(Self.init(rawValue:)) ?? .countdown
    }

    package var title: String {
        switch self {
        case .countdown: "退勤まで"
        case .worked: "実働時間"
        case .remaining: "残り実働"
        case .status: "勤務状態"
        case .iconOnly: "アイコンのみ"
        }
    }

    package func label(_ glance: WorktimeGlance) -> String {
        switch self {
        case .countdown:
            DepartureCountdown(goal: glance.forecast.goal, observedAt: glance.observedAt).menuTitle
        case .worked:
            "実働 " + Self.duration(glance.snapshot.bounds.lower ... glance.snapshot.bounds.upper)
        case .remaining:
            "残り " + Self.duration(glance.forecast.remaining)
        case .status, .iconOnly:
            switch glance.day.state {
            case .working: "勤務中"
            case .onBreak: "休憩中"
            case .ended: "退勤済み"
            }
        }
    }

    private static func duration(_ bounds: ClosedRange<Int64>) -> String {
        let lower = DepartureCountdown.duration(bounds.lowerBound)
        let upper = DepartureCountdown.duration(bounds.upperBound)
        return lower == upper ? lower : lower + "〜" + upper
    }
}
