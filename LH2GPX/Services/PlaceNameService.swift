import CoreLocation
import Foundation
import MapKit
import SwiftData

/// Gibt Aufenthalten ohne Namen einen Ortsnamen über Apple Karten (Reverse Geocoding).
/// Apple begrenzt das auf etwa 50 Anfragen pro Minute, deshalb nur für den geöffneten Tag
/// und mit Wiederverwendung bekannter Namen derselben Place-ID.
@MainActor
enum PlaceNameService {
    private static let maxRequestsPerDay = 15

    static func fillNames(for day: Day, in context: ModelContext) async {
        var requests = 0
        for visit in day.visits ?? [] where visit.name == nil {
            guard !Task.isCancelled,!DataResetCoordinator.shared.busy,!day.isDeleted,!ImportCoordinator.shared.busy else { return }
            if let known = knownName(for: visit.placeID, in: context) {
                visit.name = known
                continue
            }
            guard requests < maxRequestsPerDay,
                  let request = MKReverseGeocodingRequest(location: CLLocation(latitude: visit.latitude, longitude: visit.longitude))
            else { break }
            requests += 1
            guard let item = try? await request.mapItems.first else { continue }
            guard !Task.isCancelled,!DataResetCoordinator.shared.busy,!day.isDeleted,!ImportCoordinator.shared.busy else { return }
            visit.name = item.name ?? item.address?.shortAddress
        }
        try? context.save()
    }

    /// Titles must never substitute a street, POI or business name for a city.
    static func city(latitude: Double, longitude: Double) async -> String? {
        guard CLLocationCoordinate2DIsValid(.init(latitude: latitude, longitude: longitude)),
              latitude != 0 || longitude != 0,
              let request = MKReverseGeocodingRequest(location: CLLocation(latitude: latitude, longitude: longitude)),
              let items = try? await request.mapItems else { return nil }
        let cities = Set(items.compactMap { $0.addressRepresentations?.cityName })
        return cities.count == 1 ? cities.first : nil
    }

    /// Name eines Punktes (Ort oder Straße), für Titel und Assistent.
    static func name(latitude: Double, longitude: Double) async -> String? {
        guard let request = MKReverseGeocodingRequest(location: CLLocation(latitude: latitude, longitude: longitude)),
              let item = try? await request.mapItems.first else { return nil }
        return item.addressRepresentations?.cityName ?? item.name ?? item.address?.shortAddress
    }

    private static func knownName(for placeID: String?, in context: ModelContext) -> String? {
        guard let placeID else { return nil }
        var descriptor = FetchDescriptor<Visit>(predicate: #Predicate { $0.placeID == placeID && $0.name != nil })
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor).first)?.name
    }
}
