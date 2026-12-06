#if os(macOS)
    import Foundation
    import WorktimeApplication
    import WorktimeDomain

    extension DesktopModel {
        var schemaTwoCompletedAttendanceEnabled: Bool {
            guard let expected = schemaTwoActionContext else { return false }
            return !ready && controller == nil && sessionLock != nil &&
                !schemaTwoWorkBusy && !maintenanceInProgress && !choosingBackupDestination &&
                expected.canAppend && (expected.day == nil || expected.day?.state == .ended)
        }

        func previewCompletedAttendance(
            _ draft: CompletedAttendanceDraft, replacing day: Workday? = nil
        ) throws -> CompletedAttendanceIntent {
            guard schemaTwoCompletedAttendanceEnabled, let current = schemaTwoWorkSession,
                  let context = schemaTwoActionContext
            else { throw JournalV2WorkActionError.staleContext }
            return try current.previewCompletedAttendance(
                id: day?.id ?? UUID(), draft: draft, matching: context, sample: Self.sample(),
                replacing: day != nil, displayedDay: day
            )
        }

        func commitCompletedAttendance(
            _ intent: CompletedAttendanceIntent, matching draft: CompletedAttendanceDraft
        ) throws {
            guard schemaTwoCompletedAttendanceEnabled, var current = schemaTwoWorkSession
            else { throw JournalV2WorkActionError.staleContext }
            do {
                let glance = try current.commitCompletedAttendance(intent, matching: draft, sample: Self.sample())
                schemaTwoWorkSession = current
                schemaTwoWorkGlance = glance
                schemaTwoWorkNotice = nil
                queueReminders(force: true)
            } catch JournalV2WorkActionError.staleContext {
                throw JournalV2WorkActionError.staleContext
            } catch {
                // The write may have committed before readback failed. Never retry it automatically.
                schemaTwoSessionFailed(error)
                throw error
            }
        }
    }
#endif
