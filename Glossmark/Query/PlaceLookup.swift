import MapKit
import os

private let log = Logger(subsystem: "com.berkayermis.glossmark", category: "PlaceLookup")

/// Haritada gösterilecek yer. Koordinat LLM'den değil, Apple Haritalar'dan gelir (PLAN §4c).
struct PlaceResult: Equatable, Sendable {
    var name: String
    var detail: String?
    var latitude: Double
    var longitude: Double
    /// Haritada görünecek alanın genişliği (metre).
    var spanMeters: Double

    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
}

/// `place_query` → Apple Haritalar araması. Sadece yer adı gönderilir; sayfa metni gönderilmez.
@MainActor
enum PlaceLookup {
    private static var cache: [String: PlaceResult] = [:]

    static func find(_ query: String) async -> PlaceResult? {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, q.count <= 120 else { return nil }
        if let hit = cache[q.lowercased()] { return hit }

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = q
        request.resultTypes = [.address, .pointOfInterest]
        do {
            let response = try await MKLocalSearch(request: request).start()
            guard let item = response.mapItems.first else { return nil }
            let place = item.placemark
            let radius = (place.region as? CLCircularRegion)?.radius
            let result = PlaceResult(
                name: item.name ?? q,
                detail: detail(for: place),
                latitude: place.coordinate.latitude,
                longitude: place.coordinate.longitude,
                spanMeters: span(radius: radius, isPOI: item.pointOfInterestCategory != nil))
            cache[q.lowercased()] = result
            log.info("place found (radius \(Int(radius ?? -1)) m)")
            return result
        } catch {
            log.info("place lookup failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// Şehir için ~50 km, ülke için daha geniş, mekân için dar.
    nonisolated static func span(radius: Double?, isPOI: Bool) -> Double {
        if isPOI { return 3_000 }
        guard let radius, radius > 0 else { return 50_000 }
        return min(max(radius * 3, 30_000), 4_000_000)
    }

    private static func detail(for p: MKPlacemark) -> String? {
        let parts = [p.administrativeArea, p.country].compactMap { $0 }.filter { $0 != p.name }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}
