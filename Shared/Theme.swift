import SwiftUI
import UIKit

// MARK: - Adaptive „Gelände“ Design Tokens (aligned with LH2GPX_Webseite dist/tokens.css)

enum LHTheme {
    private static func adaptive(light: UIColor, dark: UIColor) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }

    static let bg = adaptive(
        light: UIColor(red: 0.965, green: 0.945, blue: 0.902, alpha: 1), // #f6f1e6
        dark: UIColor(red: 0.059, green: 0.086, blue: 0.067, alpha: 1)   // #0f1611
    )
    static let surface = adaptive(
        light: UIColor.white,                                            // #ffffff
        dark: UIColor(red: 0.094, green: 0.129, blue: 0.102, alpha: 1)   // #18211a
    )
    static let surface2 = adaptive(
        light: UIColor(red: 0.945, green: 0.914, blue: 0.847, alpha: 1), // #f1e9d8
        dark: UIColor(red: 0.129, green: 0.173, blue: 0.137, alpha: 1)   // #212c23
    )
    static let ink = adaptive(
        light: UIColor(red: 0.118, green: 0.165, blue: 0.110, alpha: 1), // #1e2a1c
        dark: UIColor(red: 0.933, green: 0.941, blue: 0.902, alpha: 1)   // #eef0e6
    )
    static let ink2 = adaptive(
        light: UIColor(red: 0.337, green: 0.376, blue: 0.310, alpha: 1), // #56604f
        dark: UIColor(red: 0.663, green: 0.702, blue: 0.635, alpha: 1)   // #a9b3a2
    )
    static let line = adaptive(
        light: UIColor(red: 0.890, green: 0.847, blue: 0.753, alpha: 1), // #e3d8c0
        dark: UIColor(red: 0.173, green: 0.227, blue: 0.180, alpha: 1)   // #2c3a2e
    )
    static let accent = adaptive(
        light: UIColor(red: 0.122, green: 0.369, blue: 0.227, alpha: 1), // #1f5e3a
        dark: UIColor(red: 0.435, green: 0.816, blue: 0.561, alpha: 1)   // #6fd08f
    )
    static let accent2 = adaptive(
        light: UIColor(red: 0.184, green: 0.490, blue: 0.314, alpha: 1), // #2f7d50
        dark: UIColor(red: 0.561, green: 0.878, blue: 0.659, alpha: 1)   // #8fe0a8
    )
    static let onAccent = adaptive(
        light: UIColor.white,                                            // #ffffff
        dark: UIColor(red: 0.031, green: 0.078, blue: 0.047, alpha: 1)   // #08140c
    )
    static let accentSoft = adaptive(
        light: UIColor(red: 0.863, green: 0.922, blue: 0.867, alpha: 1), // #dcebdd
        dark: UIColor(red: 0.122, green: 0.227, blue: 0.153, alpha: 1)   // #1f3a27
    )
    static let sync = adaptive(
        light: UIColor(red: 0.059, green: 0.431, blue: 0.478, alpha: 1), // #0f6e7a
        dark: UIColor(red: 0.361, green: 0.776, blue: 0.816, alpha: 1)   // #5cc6d0
    )
    static let danger = adaptive(
        light: UIColor(red: 0.639, green: 0.196, blue: 0.122, alpha: 1), // #a3321f
        dark: UIColor(red: 1.000, green: 0.604, blue: 0.522, alpha: 1)   // #ff9a85
    )
    static let dangerSoft = adaptive(
        light: UIColor(red: 0.984, green: 0.906, blue: 0.878, alpha: 1), // #fbe7e0
        dark: UIColor(red: 0.227, green: 0.114, blue: 0.090, alpha: 1)   // #3a1d17
    )
    static let heat = adaptive(
        light: UIColor(red: 0.824, green: 0.286, blue: 0.102, alpha: 1), // #d2491a
        dark: UIColor(red: 1.000, green: 0.541, blue: 0.298, alpha: 1)   // #ff8a4c
    )
    static let contour = adaptive(
        light: UIColor(red: 0.910, green: 0.639, blue: 0.478, alpha: 1), // #e8a37a
        dark: UIColor(red: 0.604, green: 0.361, blue: 0.220, alpha: 1)   // #9a5c38
    )
    static let weather = adaptive(
        light: UIColor(red: 0.114, green: 0.373, blue: 0.659, alpha: 1), // #1d5fa8
        dark: UIColor(red: 0.435, green: 0.690, blue: 0.941, alpha: 1)   // #6fb0f0
    )
    static let trackLine = accent

    enum Radius {
        static let control: CGFloat = 10
        static let card: CGFloat = 16
        static let sheet: CGFloat = 28
    }

    enum Spacing {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
    }
}

// MARK: - Formatting

enum LHFormat {
    static func distance(_ metres: Double, miles: Bool) -> String {
        if !miles && metres < 1000 {
            return "\(Int(metres.rounded())) m"
        }
        let val = miles ? metres / 1609.344 : metres / 1000
        return val.formatted(.number.precision(.fractionLength(0...2))) + (miles ? " mi" : " km")
    }

    /// For values that count up: always the same number of decimals, so nothing jumps.
    static func longDistance(_ metres: Double, miles: Bool) -> String {
        (metres / (miles ? 1609.344 : 1000)).formatted(.number.precision(.fractionLength(2))) + (miles ? " mi" : " km")
    }

    /// 0:07:31
    static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        return String(format: "%d:%02d:%02d", total / 3600, total % 3600 / 60, total % 60)
    }

    static func altitude(_ metres: Double, miles: Bool) -> String {
        if miles {
            let feet = metres * 3.28084
            return "\(Int(feet.rounded())) ft"
        }
        return "\(Int(metres.rounded())) m"
    }

    static func speed(_ kmh: Double, miles: Bool) -> String {
        let val = miles ? kmh / 1.609344 : kmh
        return val.formatted(.number.precision(.fractionLength(0...1))) + (miles ? " mph" : " km/h")
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return "\(h) h \(m) min" }
        if m > 0 { return "\(m) min \(s) s" }
        return "\(s) s"
    }

    static func modeName(_ raw: String) -> String {
        switch raw.uppercased() {
        case "WALKING", "ON_FOOT": return "Zu Fuß"
        case "RUNNING": return "Laufen"
        case "CYCLING", "ON_BICYCLE": return "Fahrrad"
        case "IN_PASSENGER_VEHICLE", "IN_VEHICLE", "DRIVING": return "Auto"
        case "IN_TRAIN", "TRAIN": return "Bahn"
        case "IN_BUS", "BUS": return "Bus"
        case "IN_TRAM", "IN_SUBWAY": return "ÖPNV"
        case "FLYING": return "Flugzeug"
        case "IN_FERRY", "BOATING": return "Boot"
        case "SKIING": return "Ski"
        case "HIKING": return "Wandern"
        default: return raw.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    static func sourceName(_ raw: String) -> String {
        switch raw.lowercased() {
        case "tracker": return "LH2GPX App"
        case "google": return "Google-Zeitachse"
        case "gpx": return "GPX-Import"
        case "mixed": return "Gemischt"
        default: return raw.capitalized
        }
    }
}
