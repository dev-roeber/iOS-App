import Foundation

/// Atomic protected point files; no silent eviction.
final class PointQueue {
    private let directory: URL
    private let fm = FileManager.default
    /// Cached: listing the folder for every point gets slow with thousands of files.
    private var known: Int?
    init() throws {
        let support = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                 appropriateFor: nil, create: true)
        var folder = support.appendingPathComponent("TrackerPendingV1", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true,
                               attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        directory = folder
    }
    private func paths() throws -> [URL] {
        try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil,
                                   options: [.skipsHiddenFiles]).filter { $0.pathExtension == "json" }
    }
    func count() throws -> Int {
        if let known { return known }
        let value = try paths().count
        known = value
        return value
    }
    func append(_ point: GPSPoint) throws {
        guard point.isValid else { throw TrackerError.invalidPoint }
        guard try count() < TrackerPolicy.capacity else { throw TrackerError.queueFull }
        let target = directory.appendingPathComponent(point.id.uuidString).appendingPathExtension("json")
        try TrackerPolicy.encoder().encode(point).write(to: target,
                    options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        known = known.map { $0 + 1 }
    }
    func batch() throws -> [GPSPoint] {
        // UUID order is deterministic; v0.1 does not guarantee chronological delivery.
        try paths().sorted { $0.lastPathComponent < $1.lastPathComponent }
            .prefix(TrackerPolicy.batchSize).map { path in
                let point = try TrackerPolicy.decoder().decode(GPSPoint.self, from: Data(contentsOf: path))
                guard point.isValid, path.deletingPathExtension().lastPathComponent == point.id.uuidString
                else { throw TrackerError.invalidPoint }
                return point
            }
    }
    func acknowledge(_ ids: Set<UUID>) throws {
        known = nil
        for id in ids {
            try fm.removeItem(at: directory.appendingPathComponent(id.uuidString).appendingPathExtension("json"))
        }
    }
    func clear() throws {
        known = nil
        for path in try paths() { try fm.removeItem(at: path) }
    }
}
