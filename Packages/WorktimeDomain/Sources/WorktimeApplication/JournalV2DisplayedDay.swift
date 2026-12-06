import Foundation
import WorktimeDomain

extension JournalV2WorktimeController {
    /// Preview must describe the record that was displayed, not silently adopt a newer version.
    /// Commit separately fences the entire session and storage generation.
    func requireDisplayedDay(_ displayed: Workday?, id: UUID) throws {
        guard let displayed, displayed.id == id,
              session.catalog.days.first(where: { $0.id == id }) == displayed
        else { throw JournalV2WorkActionError.staleContext }
    }
}
