#if os(macOS)
    import SwiftUI
    import WorktimeApplication
    import WorktimeDomain

    @MainActor
    struct SchemaTwoAttendanceNoteView: View {
        @ObservedObject var model: DesktopModel
        let day: Workday
        var onSaved: (() -> Void)?
        @State private var expanded = false
        @State private var draft = ""
        @State private var expected: JournalV2WorkActionContext?
        @State private var intent: AttendanceNoteIntent?
        @State private var notice: String?

        private var current: Bool {
            expected != nil && expected == model.schemaTwoActionContext && model.schemaTwoCompletedAttendanceEnabled
        }

        var body: some View {
            DisclosureGroup("勤務メモ", isExpanded: $expanded) {
                Text("実働時間には影響しません。変更履歴はJSONバックアップに残り、CSVには含みません。")
                    .font(.caption)
                TextEditor(text: $draft)
                    .frame(minHeight: 70, maxHeight: 120)
                    .accessibilityLabel("勤務メモ")
                    .disabled(!current)
                Text("\(draft.utf8.count) / \(AttendanceNote.maxUTF8Bytes) bytes").font(.caption)
                Button("メモの保存を確認") { prepare(draft) }
                    .disabled(!current || !AttendanceNote.isValid(draft))
                Button("メモを解除") { prepare(nil) }
                    .disabled(!current)
                if let intent {
                    confirmation(intent)
                }
                if !current {
                    Button("最新のメモを読み込む") { load() }
                }
                if let notice {
                    Text(notice).font(.caption)
                }
            }
            .onChange(of: expanded) { _, open in
                if open {
                    load()
                }
            }
            .onChange(of: draft) { _, _ in intent = nil }
            .onChange(of: model.schemaTwoActionContext) { _, _ in intent = nil }
        }

        private func confirmation(_ value: AttendanceNoteIntent) -> some View {
            VStack(alignment: .leading, spacing: 3) {
                Text(value.proposal.after ?? "メモを解除します。")
                    .font(.caption)
                Button("確定して保存") { save(value) }
                    .disabled(!current)
                Button("取消") { intent = nil }
            }
        }

        private func load() {
            intent = nil
            expected = nil
            do {
                guard let context = model.schemaTwoActionContext else { throw JournalV2WorkActionError.staleContext }
                draft = try model.attendanceNote(for: day, matching: context) ?? ""
                expected = context
                notice = nil
            } catch {
                notice = "勤務記録を再読み込みしてください。"
            }
        }

        private func prepare(_ note: String?) {
            intent = nil
            guard let expected, current else { return }
            do {
                intent = try model.previewAttendanceNote(day: day, note: note, matching: expected)
                notice = nil
            } catch {
                notice = "入力内容や現在の勤務記録を確認してください。"
            }
        }

        private func save(_ value: AttendanceNoteIntent) {
            intent = nil
            guard current else { return }
            do {
                try model.commitAttendanceNote(value)
                onSaved?()
                if onSaved == nil {
                    load()
                }
            } catch {
                notice = "保存結果を確認できません。履歴を再読み込みしてください。"
            }
        }
    }
#endif
