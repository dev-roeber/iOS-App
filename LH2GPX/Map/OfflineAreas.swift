import CoreLocation
import ImageIO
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

    /// Compute the count before allocating any tile list. Reject wrapped or
    /// invalid bounds rather than silently downloading the entire world.
    private static func ranges(minLat: Double, maxLat: Double, minLon: Double, maxLon: Double) -> [(Int, ClosedRange<Int>, ClosedRange<Int>)] {
        guard [minLat,maxLat,minLon,maxLon].allSatisfy(\.isFinite),
              minLat <= maxLat, minLon <= maxLon, minLon >= -180, maxLon <= 180 else { return [] }
        return (minZoom...maxZoom).map { z in
            let (x1,y1) = tile(lat:maxLat,lon:minLon,z:z)
            let (x2,y2) = tile(lat:minLat,lon:maxLon,z:z)
            return (z,min(x1,x2)...max(x1,x2),min(y1,y2)...max(y1,y2))
        }
    }
    static func count(minLat: Double,maxLat: Double,minLon: Double,maxLon: Double) -> Int {
        let spans = ranges(minLat:minLat,maxLat:maxLat,minLon:minLon,maxLon:maxLon)
        guard !spans.isEmpty else { return maxTilesPerArea + 1 }
        return spans.reduce(0) { $0 + $1.1.count * $1.2.count }
    }
    static func tiles(minLat: Double, maxLat: Double, minLon: Double, maxLon: Double) -> [TileID] {
        let spans = ranges(minLat:minLat,maxLat:maxLat,minLon:minLon,maxLon:maxLon)
        guard !spans.isEmpty, spans.reduce(0,{ $0 + $1.1.count * $1.2.count }) <= maxTilesPerArea else { return [] }
        return spans.flatMap { z,xs,ys in xs.flatMap { x in ys.map { y in TileID(z:z,x:x,y:y) } } }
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
    private(set) var indexValid = true
    private(set) var lastError: String?
    @ObservationIgnored private var task: Task<Void, Never>?
    /// Zuletzt sichtbarer Kartenausschnitt.
    var visibleRect: MKMapRect?

    private static var indexURL: URL {
        OfflineTiles.directory.appending(path: "areas.json")
    }

    init() {
        if FileManager.default.fileExists(atPath:Self.indexURL.path) {
            do {
                let loaded = try JSONDecoder().decode([OfflineArea].self,from:Data(contentsOf:Self.indexURL))
                guard loaded.allSatisfy({ OfflineTiles.count(minLat:$0.minLat,maxLat:$0.maxLat,minLon:$0.minLon,maxLon:$0.maxLon) <= OfflineTiles.maxTilesPerArea }) else { throw CocoaError(.fileReadCorruptFile) }
                areas = loaded
            } catch { lastError = String(localized:"Offline-Index beschädigt. Vorhandene Dateien bleiben erhalten."); indexValid = false }
        }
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
        return OfflineTiles.count(minLat: b.minLat, maxLat: b.maxLat, minLon: b.minLon, maxLon: b.maxLon)
    }

    func download(rect: MKMapRect, name: String) {
        guard task == nil, indexValid else { return }
        let b = Self.bounds(of: rect)
        let tiles = OfflineTiles.tiles(minLat: b.minLat, maxLat: b.maxLat, minLon: b.minLon, maxLon: b.maxLon)
        guard !tiles.isEmpty else {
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
                if failed > 0 {
                    lastError = String(localized: "\(failed) Kacheln konnten nicht geladen werden. Prüfe die Verbindung und versuche es erneut.")
                }
                if failed == 0 { areas.insert(OfflineArea(name: name, minLat: b.minLat, maxLat: b.maxLat, minLon: b.minLon, maxLon: b.maxLon,
                                         tileCount: total - failed, bytes: bytes, savedAt: .now), at: 0)
                do { try save() } catch { areas.removeFirst(); lastError = String(localized: "Offline-Index konnte nicht gespeichert werden.") } }
            }
            progress = nil
            task = nil
        }
    }

    func cancel() {
        task?.cancel()
        // Keep ownership until the original task has actually stopped.
    }

    /// Löscht ein Gebiet. Kacheln, die ein anderes Gebiet noch braucht, bleiben.
    func delete(_ area: OfflineArea) {
        guard task == nil, indexValid else { return }
        let previous = areas
        areas.removeAll { $0.id == area.id }
        do { try save() } catch { areas = previous; lastError = String(localized: "Offline-Index konnte nicht gespeichert werden."); return }
        let keep = Set(areas.flatMap { OfflineTiles.tiles(minLat: $0.minLat, maxLat: $0.maxLat, minLon: $0.minLon, maxLon: $0.maxLon) })
        var failures = 0
        for tile in OfflineTiles.tiles(minLat: area.minLat, maxLat: area.maxLat, minLon: area.minLon, maxLon: area.maxLon)
        where !keep.contains(tile) {
            let url = OfflineTiles.url(z:tile.z,x:tile.x,y:tile.y)
            if FileManager.default.fileExists(atPath:url.path) {
                do { try FileManager.default.removeItem(at:url) } catch { failures += 1 }
            }
        }
        if failures > 0 { lastError = String(localized:"Einige Kacheldateien konnten nicht gelöscht werden.") }
    }

    private func save() throws {
        try FileManager.default.createDirectory(at: OfflineTiles.directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(areas).write(to: Self.indexURL, options:[.atomic,.completeFileProtection])
    }

    private nonisolated static func validPNG(_ data: Data) -> Bool {
        guard data.count >= 33, data.count <= 4_194_304,
              data.prefix(8).elementsEqual([137,80,78,71,13,10,26,10]),
              let source = CGImageSourceCreateWithData(data as CFData,nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              properties[kCGImagePropertyPixelWidth] as? Int == 256,
              properties[kCGImagePropertyPixelHeight] as? Int == 256 else { return false }
        return CGImageSourceCreateImageAtIndex(source,0,nil) != nil
    }

    /// Lädt eine Kachel, falls sie noch fehlt. Gibt die Größe zurück oder nil bei Fehler.
    private nonisolated static func fetch(_ tile: OfflineTiles.TileID) async -> Int64? {
        let url = OfflineTiles.url(z: tile.z, x: tile.x, y: tile.y)
        if let data = try? Data(contentsOf: url), validPNG(data) { return Int64(data.count) }
        do {
            let (bytes,response) = try await URLSession.shared.bytes(from:OfflineTiles.remoteURL(z:tile.z,x:tile.x,y:tile.y))
            guard (response as? HTTPURLResponse)?.statusCode == 200,response.expectedContentLength <= 4_194_304 else { return nil }
            var data = Data()
            for try await byte in bytes {
                guard data.count < 4_194_304 else { return nil }
                if data.count.isMultiple(of:4096) { try Task.checkCancellation() }
                data.append(byte)
            }
            guard validPNG(data), !Task.isCancelled else { return nil }
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options:[.atomic,.completeFileProtection])
            return Int64(data.count)
        } catch {
            return nil
        }
    }
}
