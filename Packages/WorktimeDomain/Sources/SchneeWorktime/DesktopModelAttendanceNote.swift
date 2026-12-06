#if os(macOS)
    import WorktimeApplication
    import WorktimeDomain

    extension DesktopModel {
        func attendanceNote(for day: Workday, matching expected: JournalV2WorkActionContext) throws -> String? {
            guard schemaTwoCompletedAttendanceEnabled, let current = schemaTwoWorkSession else {
                throw JournalV2WorkActionError.staleContext
            }
            return try current.attendanceNote(for: day, matching: expected)
        }

        func previewAttendanceNote(
            day: Workday, note: String?, matching expected: JournalV2WorkActionContext
        ) throws -> AttendanceNoteIntent {
            guard schemaTwoCompletedAttendanceEnabled, let current = schemaTwoWorkSession else {
                throw JournalV2WorkActionError.staleContext
            }
            return try current.previewAttendanceNote(day: day, note: note, matching: expected, sample: Self.sample())
        }

        func commitAttendanceNote(_ intent: AttendanceNoteIntent) throws {
            guard schemaTwoCompletedAttendanceEnabled, var current = schemaTwoWorkSession else {
                throw JournalV2WorkActionError.staleContext
            }
            do {
                let glance = try current.commitAttendanceNote(intent, sample: Self.sample())
                schemaTwoWorkSession = current
                schemaTwoWorkGlance = glance
                queueReminders(force: true)
            } catch JournalV2WorkActionError.staleContext {
                throw JournalV2WorkActionError.staleContext
            } catch {
                schemaTwoSessionFailed(error)
                throw error
            }
        }
    }
#endif
