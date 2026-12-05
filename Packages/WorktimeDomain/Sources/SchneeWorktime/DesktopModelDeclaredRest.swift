#if os(macOS)
    import Foundation
    import WorktimeApplication
    import WorktimeDomain

    extension DesktopModel {
        func previewDeclaredRest(dayID: UUID, total: Int64?) throws -> DeclaredRestIntent {
            guard schemaTwoCompletedAttendanceEnabled, let current = schemaTwoWorkSession else {
                throw JournalV2WorkActionError.staleContext
            }
            return try current.previewDeclaredRest(dayID: dayID, total: total, sample: Self.sample())
        }

        func commitDeclaredRest(_ intent: DeclaredRestIntent) throws {
            guard schemaTwoCompletedAttendanceEnabled, var current = schemaTwoWorkSession else {
                throw JournalV2WorkActionError.staleContext
            }
            do {
                let glance = try current.commitDeclaredRest(intent, sample: Self.sample())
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
