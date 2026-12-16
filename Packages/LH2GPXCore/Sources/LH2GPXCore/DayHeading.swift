import Foundation

/// Only a locality from reverse geocoding belongs in the location slot.
/// The visible format distinguishes current headings from legacy free text.
public enum DayHeading {
    private static let prefixes = ["Unterwegs", "Aufenthalt", "On the move", "Stay"]

    public static func make(city: String?, moving: Bool, german: Bool, fallback: String) -> String {
        let prefix = prefixes[(german ? 0 : 2) + (moving ? 0 : 1)]
        return prefix + " · " + (locality(city) ?? fallback)
    }

    public static func locality(_ value: String?) -> String? {
        guard let value else { return nil }
        let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 80,
              name.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        return name
    }

    public static func current(_ value: String) -> Bool {
        prefixes.contains { value.hasPrefix($0 + " · ") }
    }
}
