import LH2GPXCore
import MapKit
import UIKit

/// Kachel-Overlay mit Höhenlinien. Die Linien werden auf dem Gerät aus den freien
/// Höhenkacheln „Terrain Tiles on AWS“ (Terrarium-PNG) berechnet und als
/// transparente Kachel über die Apple-Karte gelegt.
nonisolated final class ContourTileOverlay: MKTileOverlay, @unchecked Sendable {
    /// Terrain Tiles liefern Daten bis Zoom 15; darüber wird hochskaliert.
    private static let maxSourceZoom = 15
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        // Großer Plattencache: einmal angesehene Gebiete funktionieren auch offline.
        configuration.urlCache = URLCache(memoryCapacity: 16 << 20, diskCapacity: 300 << 20)
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        return URLSession(configuration: configuration)
    }()

    let lineColor: UIColor
    let isDark: Bool
    private let cache = NSCache<NSString, NSData>()

    init(lineColor: UIColor, isDark: Bool) {
        self.lineColor = lineColor
        self.isDark = isDark
        super.init(urlTemplate: nil)
        canReplaceMapContent = false
        minimumZ = 11
        maximumZ = 20
        tileSize = CGSize(width: 256, height: 256)
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, (any Error)?) -> Void) {
        let reply = ResultBox(result)
        let key = "\(path.z)/\(path.x)/\(path.y)" as NSString
        if let cached = cache.object(forKey: key) {
            reply.send(cached as Data, nil)
            return
        }
        Task.detached(priority: .utility) { [self] in
            do {
                let data = try await self.renderTile(at: path)
                self.cache.setObject(data as NSData, forKey: key)
                reply.send(data, nil)
            } catch {
                // Ohne Netz und ohne Cache bleibt die Kachel einfach leer.
                reply.send(nil, error)
            }
        }
    }

    private func renderTile(at path: MKTileOverlayPath) async throws -> Data {
        let sourceZoom = min(path.z, Self.maxSourceZoom)
        let scale = 1 << (path.z - sourceZoom)
        let sourceX = path.x / scale, sourceY = path.y / scale

        // Offline-Gebiete zuerst, sonst aus dem Netz (mit Plattencache).
        let data: Data
        if let local = OfflineTiles.localData(z: sourceZoom, x: sourceX, y: sourceY) {
            data = local
        } else {
            data = try await Self.session.data(from: OfflineTiles.remoteURL(z: sourceZoom, x: sourceX, y: sourceY)).0
        }
        guard let grid = Self.decodeTerrarium(data) else { throw URLError(.cannotDecodeContentData) }

        let interval = ContourBuilder.interval(forZoom: path.z)
        let segments = ContourBuilder.segments(in: grid.smoothed(), interval: interval)

        // Ausschnitt der Quellkachel, der zu dieser Kachel gehört, in Pixeln der Quelle.
        let span = CGFloat(grid.width) / CGFloat(scale)
        let originX = CGFloat(path.x % scale) * span
        let originY = CGFloat(path.y % scale) * span
        let factor = 256 / span

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: 256, height: 256), format: format).image { context in
            let cg = context.cgContext
            cg.setLineCap(.round)
            cg.setLineJoin(.round)
            for isIndex in [false, true] {
                cg.beginPath()
                for segment in segments where Self.isIndexLine(segment.level, interval: interval) == isIndex {
                    cg.move(to: CGPoint(x: (CGFloat(segment.x1) - originX) * factor, y: (CGFloat(segment.y1) - originY) * factor))
                    cg.addLine(to: CGPoint(x: (CGFloat(segment.x2) - originX) * factor, y: (CGFloat(segment.y2) - originY) * factor))
                }
                cg.setStrokeColor(lineColor.withAlphaComponent(isIndex ? 0.95 : 0.6).cgColor)
                cg.setLineWidth(isIndex ? 1.4 : 0.8)
                cg.strokePath()
            }
        }
        guard let png = image.pngData() else { throw URLError(.cannotDecodeContentData) }
        return png
    }

    /// Jede fünfte Linie ist eine dickere Zähllinie.
    private static func isIndexLine(_ level: Float, interval: Float) -> Bool {
        (level / interval).truncatingRemainder(dividingBy: 5) == 0
    }

    /// Liest die Pixel ohne Farbumrechnung: schon ein Schritt im Rotkanal wären 256 m.
    private static func decodeTerrarium(_ data: Data) -> ElevationGrid? {
        guard let image = UIImage(data: data)?.cgImage,
              image.bitsPerComponent == 8,
              let raw = image.dataProvider?.data,
              let source = CFDataGetBytePtr(raw) else { return nil }

        let width = image.width, height = image.height
        let bytesPerPixel = image.bitsPerPixel / 8
        guard bytesPerPixel == 3 || bytesPerPixel == 4 else { return nil }

        // Lage von R, G, B im Pixel bestimmen.
        var offsets = (r: 0, g: 1, b: 2)
        if bytesPerPixel == 4 {
            let alphaFirst = [.first, .premultipliedFirst, .noneSkipFirst].contains(image.alphaInfo)
            let littleEndian = image.byteOrderInfo == .order32Little
            switch (alphaFirst, littleEndian) {
            case (true, false): offsets = (1, 2, 3)   // ARGB
            case (true, true): offsets = (2, 1, 0)    // BGRA
            case (false, true): offsets = (3, 2, 1)   // ABGR
            case (false, false): offsets = (0, 1, 2)  // RGBA
            }
        }

        var rgba = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let s = y * image.bytesPerRow + x * bytesPerPixel
                let d = (y * width + x) * 4
                rgba[d] = source[s + offsets.r]
                rgba[d + 1] = source[s + offsets.g]
                rgba[d + 2] = source[s + offsets.b]
            }
        }
        return ElevationGrid.terrarium(rgba: rgba, width: width, height: height, bytesPerRow: width * 4)
    }
}

/// Reicht das Ergebnis aus dem Hintergrund-Task an MapKit zurück.
private nonisolated final class ResultBox: @unchecked Sendable {
    private let result: (Data?, (any Error)?) -> Void
    init(_ result: @escaping (Data?, (any Error)?) -> Void) { self.result = result }
    func send(_ data: Data?, _ error: (any Error)?) { result(data, error) }
}
