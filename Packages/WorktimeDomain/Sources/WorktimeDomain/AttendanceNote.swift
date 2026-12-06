import Foundation

public enum AttendanceNoteError: Error, Equatable {
    case invalidNote
}

public enum AttendanceNote {
    public static let maxUTF8Bytes = 2048

    /// Empty text is not a note: clear explicitly with nil. Reject invisible controls.
    public static func isValid(_ note: String?) -> Bool {
        guard let note else { return true }
        guard note.utf8.count <= maxUTF8Bytes,
              !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return false }
        return note.unicodeScalars.allSatisfy { scalar in
            scalar.value == 10 || scalar.value == 9 || !CharacterSet.controlCharacters.contains(scalar)
        }
    }
}
