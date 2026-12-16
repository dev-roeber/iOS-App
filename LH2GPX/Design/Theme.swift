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
                .fixedSize(horizontal:false,vertical:true)
        }.accessibilityElement(children:.combine)
    }
}

/// Map controls must remain readable above satellite imagery and the dark map.
/// Keep the app's glass tab bar; use neutral, high-contrast map surfaces.
enum MapChrome {
    static func surface(_ scheme:ColorScheme) -> Color {
        scheme == .dark ? Color(red:0.105,green:0.13,blue:0.16) : Color(red:0.98,green:0.985,blue:0.99)
    }
    static func ink(_ scheme:ColorScheme) -> Color { scheme == .dark ? .white : Color(red:0.09,green:0.13,blue:0.17) }
    static func muted(_ scheme:ColorScheme) -> Color {
        scheme == .dark ? Color(red:0.72,green:0.76,blue:0.8) : Color(red:0.32,green:0.37,blue:0.42)
    }
    static func action(_ scheme:ColorScheme) -> Color {
        scheme == .dark ? Color(red:0.49,green:0.89,blue:0.73) : Color(red:0.04,green:0.34,blue:0.24)
    }
    static func actionInk(_ scheme:ColorScheme) -> Color {
        scheme == .dark ? Color(red:0.04,green:0.16,blue:0.12) : .white
    }
    static func heat(_ scheme:ColorScheme) -> Color {
        scheme == .dark ? Color(red:1,green:0.76,blue:0.36) : Color(red:0.63,green:0.29,blue:0.03)
    }
}

extension View {
    func mapChrome<S:InsettableShape>(in shape:S) -> some View {
        modifier(MapChromeSurface(shape:shape))
    }
}
private struct MapChromeSurface<S:InsettableShape>: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    let shape:S
    func body(content:Content) -> some View {
        content
            .background(MapChrome.surface(scheme),in:shape)
            .overlay { shape.strokeBorder(MapChrome.ink(scheme).opacity(0.12),lineWidth:1) }
            .shadow(color:.black.opacity(scheme == .dark ? 0.3 : 0.13),radius:7,x:0,y:3)
    }
}
