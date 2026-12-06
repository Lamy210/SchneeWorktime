#if os(macOS)
    import Foundation
    import SwiftUI
    import WorktimeApplication
    import WorktimeDomain

    private struct AttendanceClockDraft {
        var day: Date
        var time: String
        var originalInstant: Int64?

        func instant(calendar: Calendar) -> Int64? {
            guard let clock = WorktimeClockInput(time) else { return nil }
            if let originalInstant {
                let original = Date(timeIntervalSince1970: Double(originalInstant))
                let components = calendar.dateComponents([.hour, .minute], from: original)
                let sameMinute = components.hour == clock.hour && components.minute == clock.minute
                if calendar.isDate(original, inSameDayAs: day), sameMinute {
                    return originalInstant
                }
            }
            guard let date = clock.resolve(on: day, calendar: calendar) else { return nil }
            return Int64(exactly: date.timeIntervalSince1970)
        }
    }

    private struct AttendanceSpanDraft: Identifiable {
        let id = UUID()
        var start: AttendanceClockDraft
        var end: AttendanceClockDraft
        var isBreak = true
    }

    @MainActor
    struct SchemaTwoCompletedAttendanceView: View {
        @ObservedObject var model: DesktopModel
        let targetMinutes: Int
        let restMinutes: Int
        var editingDay: Workday?
        @State private var expanded = false
        @State private var start = AttendanceClockDraft(day: Date(), time: "10:00")
        @State private var end = AttendanceClockDraft(day: Date(), time: "18:00")
        @State private var spans: [AttendanceSpanDraft] = []
        @State private var target = ""
        @State private var plannedRest = ""
        @State private var proposal: CompletedAttendanceIntent?
        @State private var notice: String?

        private var draft: CompletedAttendanceDraft? {
            let zone = editingDay?.profile.reference.flatMap { TimeZone(identifier: $0.timeZoneID) } ?? .current
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            guard let first = start.instant(calendar: calendar), let last = end.instant(calendar: calendar),
                  let targetValue = Int(target), let restValue = Int(plannedRest),
                  let settings = try? NextDaySettings(targetMinutes: targetValue, restMinutes: restValue),
                  let profile = try? resolvedProfile(settings.profile, at: first, zone: zone)
            else { return nil }
            var nonworking: [RecordedInterval] = []
            for span in spans {
                guard let lower = span.start.instant(calendar: calendar),
                      let upper = span.end.instant(calendar: calendar)
                else { return nil }
                nonworking.append(.init(start: lower, end: upper, kind: span.isBreak ? .rest : .gap))
            }
            return CompletedAttendanceDraft(
                startedAt: first, endedAt: last, nonworking: nonworking, profile: profile
            )
        }

        var body: some View {
            DisclosureGroup(editingDay == nil ? "終了済みの勤務を登録" : "勤務記録を一括訂正", isExpanded: $expanded) {
                Text("未確認区間・中断・休憩合計申告のない終了済み勤務を一括訂正できます。")
                    .font(.caption)
                clockField("勤務開始", value: $start)
                clockField("勤務終了", value: $end)
                spanEditor
                HStack {
                    Text("当日の実働目標（分）")
                    TextField("420", text: $target).accessibilityLabel("当日の実働目標")
                        .disabled(editingDay != nil)
                }
                HStack {
                    Text("当日の標準休憩（分）")
                    TextField("60", text: $plannedRest).accessibilityLabel("当日の標準休憩")
                        .disabled(editingDay != nil)
                }
                Text("標準休憩は予定です。実際の休憩は上の区間で登録してください。")
                    .font(.caption)
                Text("タイムゾーン：\(editingDay?.profile.reference?.timeZoneID ?? TimeZone.current.identifier)")
                    .font(.caption)
                Button("登録内容を確認") { prepare() }
                    .disabled(draft == nil || !model.schemaTwoCompletedAttendanceEnabled)
                if let proposal {
                    preview(proposal)
                }
                if let notice {
                    Text(notice).font(.caption).foregroundStyle(.secondary)
                }
            }
            .onChange(of: expanded) { _, open in
                if open, target.isEmpty {
                    loadInitialDraft()
                }
            }
            .disabled(!model.schemaTwoCompletedAttendanceEnabled)
            .environment(\.timeZone, editingDay?.profile.reference.flatMap {
                TimeZone(identifier: $0.timeZoneID)
            } ?? .current)
        }

        private var spanEditor: some View {
            VStack(alignment: .leading, spacing: 5) {
                ForEach($spans) { $span in
                    VStack(alignment: .leading, spacing: 4) {
                        Picker("区間の種類", selection: $span.isBreak) {
                            Text("休憩").tag(true)
                            Text("非勤務").tag(false)
                        }
                        clockField("区間開始", value: $span.start)
                        clockField("区間終了", value: $span.end)
                        Button("この区間を削除") { removeSpan(span.id) }
                    }
                    Divider()
                }
                Button("休憩・非勤務区間を追加") {
                    spans.append(AttendanceSpanDraft(
                        start: .init(day: start.day, time: "12:00"),
                        end: .init(day: start.day, time: "13:00")
                    ))
                }
                .disabled(spans.count >= 20)
            }
        }

        private func removeSpan(_ id: UUID) {
            spans.removeAll { $0.id == id }
        }

        private func clockField(_ title: String, value: Binding<AttendanceClockDraft>) -> some View {
            VStack(alignment: .leading, spacing: 3) {
                DatePicker(title, selection: value.day, displayedComponents: .date)
                TextField("HH:mm", text: value.time)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel(title + "の24時間表記")
                if let original = value.wrappedValue.originalInstant, !original.isMultiple(of: 60) {
                    Text("未変更なら元の秒を保持します。").font(.caption2)
                }
            }
        }

        private func preview(_ value: CompletedAttendanceIntent) -> some View {
            VStack(alignment: .leading, spacing: 4) {
                Text("実働：\(DepartureCountdown.duration(value.preview.snapshot.bounds.lower))").font(.headline)
                Text("休憩：\(DepartureCountdown.duration(value.preview.snapshot.recordedRest))")
                Text("入力した区間を勤務実績として申告する場合にのみ保存してください。")
                    .font(.caption)
                if draft != value.draft {
                    Text("入力が変わりました。もう一度確認してください。").font(.caption)
                }
                Button("勤務実績を保存") { save(value) }
                    .buttonStyle(.borderedProminent)
                    .disabled(draft != value.draft || !model.schemaTwoCompletedAttendanceEnabled)
                Button("確認を取り消す") { proposal = nil }
            }
        }

        private func resolvedProfile(
            _ profile: WorkdayProfile, at first: Int64, zone: TimeZone
        ) throws -> WorkdayProfile {
            guard let editingDay else {
                return try profile.capturingReference(at: first, timeZoneID: zone.identifier, wallTime: nil)
            }
            guard let reference = editingDay.profile.reference else { return editingDay.profile }
            if reference.startedAt == first {
                return editingDay.profile
            }
            return try editingDay.profile.capturingReference(
                at: first, timeZoneID: reference.timeZoneID, wallTime: reference.wallTime
            )
        }

        private func loadInitialDraft() {
            target = String(targetMinutes)
            plannedRest = String(restMinutes)
            guard let editingDay, let first = editingDay.intervals.first?.start,
                  let last = editingDay.intervals.last?.end
            else { return }
            let zone = editingDay.profile.reference.flatMap { TimeZone(identifier: $0.timeZoneID) } ?? .current
            let formatter = DateFormatter()
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.timeZone = zone
            formatter.dateFormat = "HH:mm"
            func clock(_ instant: Int64) -> AttendanceClockDraft {
                let date = Date(timeIntervalSince1970: Double(instant))
                return AttendanceClockDraft(day: date, time: formatter.string(from: date), originalInstant: instant)
            }
            start = clock(first)
            end = clock(last)
            spans = editingDay.intervals.compactMap { interval in
                guard interval.kind != .work, let end = interval.end else { return nil }
                return AttendanceSpanDraft(
                    start: clock(interval.start), end: clock(end), isBreak: interval.kind == .rest
                )
            }
        }

        private func prepare() {
            proposal = nil
            notice = nil
            guard let draft else { return }
            do {
                proposal = try model.previewCompletedAttendance(draft, replacing: editingDay?.id)
            } catch {
                notice = "日時、休憩の重複、既存の勤務記録、保存容量を確認してください。"
            }
        }

        private func save(_ value: CompletedAttendanceIntent) {
            guard let draft, draft == value.draft else { return }
            proposal = nil
            do {
                try model.commitCompletedAttendance(value, matching: draft)
                notice = "勤務記録を保存しました。履歴を更新してください。"
            } catch {
                notice = "保存を確認できません。履歴を確認し、自動で再試行しないでください。"
            }
        }
    }
#endif
