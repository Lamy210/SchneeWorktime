import Foundation
import WorktimeDomain

/// Count actual corrections, not an initial declaration of completed attendance.
struct WorktimeCorrectionCounts {
    let byDay: [UUID: Int]
    let total: Int

    init(catalog: WorkdayCatalog) {
        var counts: [UUID: Int] = [:]
        for audit in catalog.reviewAudit {
            counts[audit.dayID, default: 0] += 1
        }
        for audit in catalog.manualAttendanceAudit where audit.previousIntervals != nil {
            counts[audit.dayID, default: 0] += 1
        }
        for audit in catalog.declaredRestAudit {
            counts[audit.dayID, default: 0] += 1
        }
        byDay = counts
        total = counts.values.reduce(0, +)
    }
}
