import SwiftUI

/// Designsystem „Gelände“: Wanderkarten-Farben, massive Inhaltskarten,
/// Liquid Glass nur für die Bedienebene (Tab-Leiste, Kartenknöpfe, Sheets).
enum Theme {
    static let background = Color("Background")
    static let surface = Color("Surface")
    static let surface2 = Color("Surface2")
    static let ink = Color("Ink")
    static let ink2 = Color("Ink2")
    static let line = Color("Line")
    static let accent = Color("AccentColor")
    static let onAccent = Color("OnAccent")
    static let accentSoft = Color("AccentSoft")
    static let weather = Color("Weather")
    static let sync = Color("Sync")
    static let contour = Color("Contour")

    enum Radius {
        static let control: CGFloat = 10
        static let card: CGFloat = 16
        static let sheet: CGFloat = 28
    }

    enum Spacing {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
    }
}

extension Font {
    /// Titel und Zahlen: SF Pro Expanded.
    static func display(_ style: Font.TextStyle, weight: Font.Weight = .semibold) -> Font {
        .system(style).weight(weight).width(.expanded)
    }
}

extension View {
    /// Massive Inhaltskarte (kein Glas).
    func cardStyle() -> some View {
        padding(Theme.Spacing.l)
            .background(Theme.surface, in: .rect(cornerRadius: Theme.Radius.card))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.card)
                    .strokeBorder(Theme.line, lineWidth: 1)
            }
    }

    /// Hintergrund für Listen und Formulare.
    func screenBackground() -> some View {
        scrollContentBackground(.hidden)
            .background(Theme.background)
    }
}

/// Kennzahl: kleine Beschriftung, große Zahl in Expanded.
struct StatValue: View {
    let title: LocalizedStringKey
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(Theme.ink2)
            Text(value)
                .font(.display(.headline))
                .foregroundStyle(Theme.ink)
                .monospacedDigit()
        }
    }
}
