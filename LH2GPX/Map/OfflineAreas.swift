import CoreLocation
import Foundation
import MapKit
import Observation

/// Lokal gespeicherte Höhenkacheln (Terrarium-PNG) für Gebiete ohne Netz.
/// Die Höhenlinien werden daraus wie online berechnet.
nonisolated enum OfflineTiles {
    static let minZoom = 11
    static let maxZoom = 15
    /// Obergrenze je Gebiet, damit niemand aus Versehen Gigabytes lädt.
    static let maxTilesPerArea = 1_500

    static var directory: URL {
        URL.applicationSupportDirectory.appending(path: "terrain", directoryHint: .isDirectory)
    }

    static func url(z: Int, x: Int, y: Int) -> URL {
        directory.appending(path: "\(z)/\(x)/\(y).png")
    }

    static func localData(z: Int, x: Int, y: Int) -> Data? {
        try? Data(contentsOf: url(z: z, x: x, y: y))
    }

    static func remoteURL(z: Int, x: Int, y: Int) -> URL {
        URL(string: "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/\(z)/\(x)/\(y).png")!
    }

    struct TileID: Hashable, Sendable {
        let z: Int, x: Int, y: Int
    }

    /// Alle Kacheln, die ein Gebiet in den Zoomstufen 11 bis 15 abdecken.
    static func tiles(minLat: Double, maxLat: Double, minLon: Double, maxLon: Double) -> [TileID] {
        var result: [TileID] = []
        for z in minZoom...maxZoom {
            let (x1, y1) = tile(lat: maxLat, lon: minLon, z: z)
            let (x2, y2) = tile(lat: minLat, lon: maxLon, z: z)
            for x in min(x1, x2)...max(x1, x2) {
                for y in min(y1, y2)...max(y1, y2) {
                    result.append(TileID(z: z, x: x, y: y))
                }
            }
        }
        return result
    }

    static func tile(lat: Double, lon: Double, z: Int) -> (Int, Int) {
        let n = Double(1 << z)
        let clampedLat = max(-85.05, min(85.05, lat))
        let x = Int((lon + 180) / 360 * n)
        let rad = clampedLat * .pi / 180
        let y = Int((1 - log(tan(rad) + 1 / cos(rad)) / .pi) / 2 * n)
        return (max(0, min(Int(n) - 1, x)), max(0, min(Int(n) - 1, y)))
    }

    static func diskUsage() -> Int64 {
        guard let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return total
    }
}

/// Ein gespeichertes Gebiet.
nonisolated struct OfflineArea: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var minLat: Double, maxLat: Double, minLon: Double, maxLon: Double
    var tileCount: Int
    var bytes: Int64
    var savedAt: Date

    var center: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2)
    }
}

/// Verwaltet Offline-Gebiete: anlegen, laden, löschen.
@Observable
final class OfflineAreaStore {
    static let shared = OfflineAreaStore()

    private(set) var areas: [OfflineArea] = []
    private(set) var progress: Double?
    private(set) var lastError: String?
    @ObservationIgnored private var task: Task<Void, Never>?
    /// Zuletzt sichtbarer Kartenausschnitt.
    var visibleRect: MKMapRect?

    private static var indexURL: URL {
        OfflineTiles.directory.appending(path: "areas.json")
    }

    init() {
        areas = (try? JSONDecoder().decode([OfflineArea].self, from: Data(contentsOf: Self.indexURL))) ?? []
    }

    var isDownloading: Bool { progress != nil }

    static func bounds(of rect: MKMapRect) -> (minLat: Double, maxLat: Double, minLon: Double, maxLon: Double) {
        let region = MKCoordinateRegion(rect)
        let c = region.center, s = region.span
        return (c.latitude - s.latitudeDelta / 2, c.latitude + s.latitudeDelta / 2,
                c.longitude - s.longitudeDelta / 2, c.longitude + s.longitudeDelta / 2)
    }

    static func tileCount(for rect: MKMapRect) -> Int {
        let b = bounds(of: rect)
        return OfflineTiles.tiles(minLat: b.minLat, maxLat: b.maxLat, minLon: b.minLon, maxLon: b.maxLon).count
    }

    func download(rect: MKMapRect, name: String) {
        guard task == nil else { return }
        let b = Self.bounds(of: rect)
        let tiles = OfflineTiles.tiles(minLat: b.minLat, maxLat: b.maxLat, minLon: b.minLon, maxLon: b.maxLon)
        guard tiles.count <= OfflineTiles.maxTilesPerArea else {
            lastError = String(localized: "Das Gebiet ist zu groß. Zoome weiter hinein.")
            return
        }
        lastError = nil
        progress = 0
        task = Task {
            let total = tiles.count
            var done = 0, failed = 0
            var bytes: Int64 = 0
            // In kleinen Gruppen parallel laden.
            for chunk in stride(from: 0, to: total, by: 8).map({ Array(tiles[$0..<min($0 + 8, total)]) }) {
                if Task.isCancelled { break }
                let results = await withTaskGroup(of: Int64?.self) { group in
                    for tile in chunk { group.addTask { await Self.fetch(tile) } }
                    var collected: [Int64?] = []
                    for await result in group { collected.append(result) }
                    return collected
                }
                for result in results {
                    if let size = result { bytes += size } else { failed += 1 }
                }
                done += chunk.count
                progress = Double(done) / Double(total)
            }
            if !Task.isCancelled {
                if failed > total / 10 {
                    lastError = String(localized: "\(failed) Kacheln konnten nicht geladen werden. Prüfe die Verbindung und versuche es erneut.")
                }
                areas.insert(OfflineArea(name: name, minLat: b.minLat, maxLat: b.maxLat, minLon: b.minLon, maxLon: b.maxLon,
                                         tileCount: total - failed, bytes: bytes, savedAt: .now), at: 0)
                save()
            }
            progress = nil
            task = nil
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        progress = nil
    }

    /// Löscht ein Gebiet. Kacheln, die ein anderes Gebiet noch braucht, bleiben.
    func delete(_ area: OfflineArea) {
        areas.removeAll { $0.id == area.id }
        save()
        let keep = Set(areas.flatMap { OfflineTiles.tiles(minLat: $0.minLat, maxLat: $0.maxLat, minLon: $0.minLon, maxLon: $0.maxLon) })
        for tile in OfflineTiles.tiles(minLat: area.minLat, maxLat: area.maxLat, minLon: area.minLon, maxLon: area.maxLon)
        where !keep.contains(tile) {
            try? FileManager.default.removeItem(at: OfflineTiles.url(z: tile.z, x: tile.x, y: tile.y))
        }
    }

    private func save() {
        try? FileManager.default.createDirectory(at: OfflineTiles.directory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(areas).write(to: Self.indexURL, options: .atomic)
    }

    /// Lädt eine Kachel, falls sie noch fehlt. Gibt die Größe zurück oder nil bei Fehler.
    private nonisolated static func fetch(_ tile: OfflineTiles.TileID) async -> Int64? {
        let url = OfflineTiles.url(z: tile.z, x: tile.x, y: tile.y)
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize { return Int64(size) }
        do {
            let (data, response) = try await URLSession.shared.data(from: OfflineTiles.remoteURL(z: tile.z, x: tile.x, y: tile.y))
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            return Int64(data.count)
        } catch {
            return nil
        }
    }
}
