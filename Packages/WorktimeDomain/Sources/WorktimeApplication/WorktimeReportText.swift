import Foundation

/// A personal report, not a payroll calculation. Never rounds uncertain work to a single value.
public enum WorktimeReportText {
    public static func encode(_ current: WorktimeSummary, matching displayed: WorktimeSummary) throws -> String {
        guard current.version == displayed.version, current.period == displayed.period,
              current.daily == displayed.daily, current.worked == displayed.worked,
              current.target == displayed.target, current.recordedRest == displayed.recordedRest,
              current.endedDays == displayed.endedDays, current.uncertainDays == displayed.uncertainDays,
              current.dailyShortfall == displayed.dailyShortfall, current.dailySurplus == displayed.dailySurplus
        else { throw WorktimeSummaryError.staleSummary }
        guard let zone = TimeZone(identifier: displayed.period.timeZoneID) else {
            throw WorktimeSummaryError.invalidTimeZone
        }
        let format = DateFormatter()
        format.calendar = Calendar(identifier: .gregorian)
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = zone
        format.dateFormat = "yyyy/MM/dd"
        let first = format.string(from: Date(timeIntervalSince1970: Double(displayed.period.start)))
        let last = format.string(from: Date(timeIntervalSince1970: Double(displayed.period.end - 1)))
        let period = first == last ? first : first + "〜" + last
        var lines = [
            "勤務報告（退勤済み記録のみ）",
            "対象：\(period)（\(displayed.period.timeZoneID)）",
            "勤務記録：\(displayed.endedDays)件 / 要確認：\(displayed.uncertainDays)件",
            "実働：\(duration(displayed.worked))",
            "休憩：\(DepartureCountdown.duration(displayed.recordedRest))",
            "実働目標：\(DepartureCountdown.duration(displayed.target))",
            "不足合計：\(duration(displayed.dailyShortfall))",
            "超過合計：\(duration(displayed.dailySurplus))"
        ]
        for day in displayed.daily {
            let date = format.string(from: Date(timeIntervalSince1970: Double(day.id)))
            lines.append("\(date)  実働 \(duration(day.worked)) / 目標 \(DepartureCountdown.duration(day.target))")
        }
        lines.append("始業日で集計。未確認時間は範囲表示。休日・欠勤・法定残業の判定ではありません。")
        return lines.joined(separator: "\n")
    }

    private static func duration(_ range: ClosedRange<Int64>) -> String {
        let lower = DepartureCountdown.duration(range.lowerBound)
        let upper = DepartureCountdown.duration(range.upperBound)
        return lower == upper ? lower : lower + "〜" + upper
    }
}
