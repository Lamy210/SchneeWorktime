import Foundation
import WorktimeDomain

/// Count actual corrections, not an initial declaration of completed attendance.
struct WorktimeCorrectionCounts {
    let byDay: [UUID: Int]
    let total: Int

    init(catalog: WorkdayCatalog) {
        byDay = catalog.correctionCountsByDay
        total = byDay.values.reduce(0, +)
    }
}
