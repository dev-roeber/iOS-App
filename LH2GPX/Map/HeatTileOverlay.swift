import LH2GPXCore
import MapKit
import UIKit

/// One immutable index per screen. Only rendered PNGs live in the bounded RAM cache.
nonisolated final class HeatTileOverlay: MKTileOverlay, @unchecked Sendable {
    let index: HeatmapIndex
    let dark: Bool
    private let cache = NSCache<NSString, NSData>()
    private let queue = OperationQueue()

    init(index: HeatmapIndex, dark: Bool) {
        self.index = index
        self.dark = dark
        super.init(urlTemplate: nil)
        queue.maxConcurrentOperationCount = 2
        queue.qualityOfService = .userInitiated
        cache.totalCostLimit = 8 << 20
        cache.countLimit = 160
        canReplaceMapContent = false
        tileSize = CGSize(width: 256, height: 256)
        minimumZ = 0
        maximumZ = 24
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
            let png = autoreleasepool { self.png(self.index.raster(x: x, y: y, zoom: z)) }
            if let png { self.cache.setObject(png as NSData, forKey: key, cost: png.count) }
            reply.finish(png)
        }
    }

    private func png(_ raster: HeatmapIndex.Raster) -> Data? {
        var pixels = [UInt8](repeating: 0, count: 256 * 256 * 4)
        // Fixed palette per appearance: amber → orange → red/magenta.
        let palette: [(Double,Double,Double)] = dark ? [(255,190,75),(255,104,30),(255,66,133)] :
            [(208,133,16),(222,66,17),(163,19,88)]
        for i in raster.alpha.indices where raster.alpha[i] != 0 {
            let offset = i * 4
            let t = Double(raster.intensity[i])/255*2
            let k = min(1,Int(t)), f = t-Double(k)
            let a = palette[k], b = palette[k+1]
            pixels[offset] = UInt8((a.0+(b.0-a.0)*f).rounded())
            pixels[offset+1] = UInt8((a.1+(b.1-a.1)*f).rounded())
            pixels[offset+2] = UInt8((a.2+(b.2-a.2)*f).rounded())
            pixels[offset+3] = raster.alpha[i]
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
