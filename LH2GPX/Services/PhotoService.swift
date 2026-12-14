import CoreLocation
import Foundation
import Photos
import UIKit

/// Fotos aus der Mediathek, die an einem Tag entstanden sind. Nichts wird kopiert
/// oder synchronisiert: die App liest nur, was die Mediathek freigibt.
@MainActor
enum PhotoService {
    struct Photo: Identifiable, Hashable {
        let id: String
        let date: Date?
        let coordinate: CLLocationCoordinate2D?

        static func == (lhs: Photo, rhs: Photo) -> Bool { lhs.id == rhs.id }
        func hash(into hasher: inout Hasher) { hasher.combine(id) }
    }

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: AppSettings.photosKey) as? Bool ?? true
    }

    static var status: PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    static var canRead: Bool {
        status == .authorized || status == .limited
    }

    static func requestAccess() async -> Bool {
        let result = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        return result == .authorized || result == .limited
    }

    /// Fotos und Videos eines Tages, älteste zuerst.
    static func photos(for day: Day) -> [Photo] {
        guard isEnabled, canRead,
              let end = Calendar.current.date(byAdding: .day, value: 1, to: day.date) else { return [] }
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "creationDate >= %@ AND creationDate < %@", day.date as NSDate, end as NSDate)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        options.fetchLimit = 200
        let result = PHAsset.fetchAssets(with: .image, options: options)
        var photos: [Photo] = []
        result.enumerateObjects { asset, _, _ in
            photos.append(Photo(id: asset.localIdentifier, date: asset.creationDate, coordinate: asset.location?.coordinate))
        }
        return photos
    }

    private static let manager = PHCachingImageManager()

    /// Lädt ein Bild in der gewünschten Größe (auch aus iCloud-Fotos).
    static func image(for id: String, size: CGSize, contentMode: PHImageContentMode = .aspectFill) async -> UIImage? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = true
        options.resizeMode = .fast
        let scale = UITraitCollection.current.displayScale > 0 ? UITraitCollection.current.displayScale : 3
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        return await withCheckedContinuation { continuation in
            manager.requestImage(for: asset, targetSize: target, contentMode: contentMode, options: options) { image, _ in
                continuation.resume(returning: image)
            }
        }
    }
}
