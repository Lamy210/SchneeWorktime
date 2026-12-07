import Foundation

package extension WorkdayCatalog {
    /// Excludes initial manual registrations and note annotations.
    var correctionCountsByDay: [UUID: Int] {
        var counts: [UUID: Int] = [:]
        for audit in reviewAudit {
            counts[audit.dayID, default: 0] += 1
        }
        for audit in manualAttendanceAudit where audit.previousIntervals != nil {
            counts[audit.dayID, default: 0] += 1
        }
        for audit in declaredRestAudit {
            counts[audit.dayID, default: 0] += 1
        }
        return counts
    }

    var correctionCount: Int {
        correctionCountsByDay.values.reduce(0, +)
    }
}
