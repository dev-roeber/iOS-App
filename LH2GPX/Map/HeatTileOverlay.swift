import LH2GPXCore
import MapKit
import UIKit

/// One immutable index per screen. Only rendered PNGs live in the bounded RAM cache.
nonisolated final class HeatTileOverlay: MKTileOverlay, @unchecked Sendable {
    let index: HeatmapIndex
    let dark: Bool
    private let color: [UInt8]
    private let cache = NSCache<NSString, NSData>()
    private let queue = OperationQueue()

    init(index: HeatmapIndex, dark: Bool, color: [UInt8]) {
        self.index = index
        self.dark = dark
        self.color = color
        super.init(urlTemplate: nil)
        queue.maxConcurrentOperationCount = 2
        queue.qualityOfService = .userInitiated
        cache.totalCostLimit = 8 << 20
        cache.countLimit = 160
        canReplaceMapContent = false
        tileSize = CGSize(width: 256, height: 256)
        maximumZ = 22
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, (any Error)?) -> Void) {
        let reply = HeatReply(result)
        let x = path.x, y = path.y, z = path.z
        queue.addOperation { [weak self] in
            guard let self else { reply.finish(nil); return }
            let key = "\(z)/\(x)/\(y)" as NSString
            if let data = self.cache.object(forKey: key) {
                reply.finish(data as Data)
                return
            }
            let png = autoreleasepool { self.png(self.index.tile(x: x, y: y, zoom: z)) }
            if let png { self.cache.setObject(png as NSData, forKey: key, cost: png.count) }
            reply.finish(png)
        }
    }

    private func png(_ alpha: [UInt8]) -> Data? {
        var pixels = [UInt8](repeating: 0, count: 256 * 256 * 4)
        for i in alpha.indices where alpha[i] != 0 {
            let offset = i * 4
            pixels[offset] = color[0]
            pixels[offset+1] = color[1]
            pixels[offset+2] = color[2]
            pixels[offset+3] = alpha[i]
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(width: 256, height: 256, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: 1024, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return nil }
        return UIImage(cgImage: image).pngData()
    }
}

private nonisolated final class HeatReply: @unchecked Sendable {
    private let result: (Data?, (any Error)?) -> Void
    init(_ result: @escaping (Data?, (any Error)?) -> Void) { self.result = result }
    func finish(_ data: Data?) { result(data, nil) }
}
