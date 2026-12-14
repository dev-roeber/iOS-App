import Foundation

/// Applies completeUnlessOpen on iOS-family platforms. Desktop systems
/// validate existence only. Hardware behavior requires a device test.
public enum LocalTimelineFileProtection {

    public enum ProtectionError: Error, Equatable, CustomStringConvertible {
        /// Pfad existiert nicht — `applyDefaultProtection` ist konservativ
        /// und akzeptiert nur existierende Dateien/Verzeichnisse.
        case fileNotFound(path: String)

        public var description: String {
            switch self {
            case let .fileNotFound(path):
                return "fileNotFound(path: \(path))"
            }
        }
    }

    /// Maschinenlesbare Beschreibung des Default-Protection-Targets.
    /// Wird in Diagnose-Logs und in Tests benutzt, damit der iOS-Rollout
    /// gegen einen stabilen Wert prüfen kann.
    public static var defaultProtectionDescription: String {
        #if canImport(Darwin)
        return "completeUnlessOpen"
        #else
        return "noop-linux"
        #endif
    }

    /// Reads the currently set protection class for `url`, if any.
    /// Darwin: returns the `FileProtectionType.rawValue` (e.g.
    /// `NSFileProtectionCompleteUnlessOpen`). Linux: always `nil`.
    public static func currentProtection(of url: URL) -> String? {
        #if canImport(Darwin)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) else {
            return nil
        }
        if let raw = attrs[.protectionKey] as? FileProtectionType {
            return raw.rawValue
        }
        if let str = attrs[.protectionKey] as? String {
            return str
        }
        return nil
        #else
        _ = url
        return nil
        #endif
    }

    /// Wendet die Default-FileProtection auf `url` an, soweit auf der
    /// Plattform sinnvoll möglich.
    ///
    /// - **Linux:** No-Op, wirft nur, wenn `url` nicht existiert.
    public static func applyDefaultProtection(to url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw ProtectionError.fileNotFound(path: url.path)
        }
        #if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
        try FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUnlessOpen],
            ofItemAtPath: url.path
        )
        #else
        // macOS / Linux: Data Protection is iOS-family only.
        _ = url
        #endif
    }

    /// Bequeme Variante für mehrere URLs. Nicht-existierende Pfade werden
    /// still übersprungen, damit die Factory den Helper nach
    /// `ensureDirectoriesExist` idempotent aufrufen kann.
    public static func applyDefaultProtectionIfPresent(urls: [URL]) throws {
        let fm = FileManager.default
        for url in urls where fm.fileExists(atPath: url.path) {
            try applyDefaultProtection(to: url)
        }
    }
}
