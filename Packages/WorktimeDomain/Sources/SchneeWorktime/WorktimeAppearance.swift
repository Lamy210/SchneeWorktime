#if os(macOS)
    import SwiftUI

    enum WorktimeAppearance {
        static func colorScheme(_ stored: String) -> ColorScheme? {
            switch stored {
            case "light": .light
            case "dark": .dark
            default: nil
            }
        }
    }
#endif
