import SwiftUI
import AppKit

/// DeepSeek Harness inspired centralized design tokens.
/// Light mode matches the crisp #F3F5F9 sidebar + #FFFFFF main canvas aesthetic;
/// Dark mode adapts cleanly to native macOS dark surfaces.
enum TauTheme {
    enum Colors {
        static let sidebarBackground = Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(calibratedRed: 0.11, green: 0.12, blue: 0.14, alpha: 1.0)
                : NSColor(calibratedRed: 0.953, green: 0.961, blue: 0.976, alpha: 1.0) // #F3F5F9
        })

        static let canvasBackground = Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.10, alpha: 1.0)
                : NSColor.white
        })

        static let cardBackground = Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(calibratedRed: 0.14, green: 0.15, blue: 0.18, alpha: 1.0)
                : NSColor.white
        })

        static let subtleSurface = Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(calibratedRed: 0.16, green: 0.18, blue: 0.21, alpha: 1.0)
                : NSColor(calibratedRed: 0.965, green: 0.970, blue: 0.980, alpha: 1.0)
        })

        static let sidebarHover = Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor.white.withAlphaComponent(0.06)
                : NSColor.black.withAlphaComponent(0.045)
        })

        static let sidebarSelected = Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor.white.withAlphaComponent(0.11)
                : NSColor.white
        })

        static let border = Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor.white.withAlphaComponent(0.10)
                : NSColor.black.withAlphaComponent(0.08)
        })

        static let primaryText = Color.primary
        static let secondaryText = Color.secondary
        static let tertiaryText = Color(nsColor: .tertiaryLabelColor)

        static let accent = Color(red: 0.29, green: 0.48, blue: 0.96) // #4A7AF5
        static let accentSoft = Color(red: 0.29, green: 0.48, blue: 0.96).opacity(0.12)
        static let sendDisabled = Color(red: 0.67, green: 0.76, blue: 0.96)

        static let badgeBackground = Color(red: 0.89, green: 0.93, blue: 0.99)
        static let badgeText = Color(red: 0.24, green: 0.42, blue: 0.86)

        static let success = Color(red: 0.16, green: 0.68, blue: 0.42)
        static let warning = Color(red: 0.90, green: 0.56, blue: 0.14)
        static let danger = Color(red: 0.88, green: 0.28, blue: 0.28)
    }

    enum Layout {
        static let sidebarWidth: CGFloat = 264
        static let sidebarMinWidth: CGFloat = 220
        static let sidebarMaxWidth: CGFloat = 340
        static let composerMaxWidth: CGFloat = 740
        static let messageMaxWidth: CGFloat = 780
        static let cornerRadiusSmall: CGFloat = 8
        static let cornerRadiusMedium: CGFloat = 12
        static let cornerRadiusLarge: CGFloat = 18
    }
}
