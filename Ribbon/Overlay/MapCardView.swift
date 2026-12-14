import MapKit
import SwiftUI

/// Karttaki küçük harita (PLAN §4c): 288×180, yere iğne.
struct MapCardView: View {
    let place: PlaceResult

    static let height: CGFloat = 160

    var body: some View {
        Map(initialPosition: .region(MKCoordinateRegion(center: place.coordinate,
                                                        latitudinalMeters: place.spanMeters,
                                                        longitudinalMeters: place.spanMeters)),
            interactionModes: [.pan, .zoom]) {
            Marker(place.name, coordinate: place.coordinate)
                .tint(Color(red: 0.23, green: 0.18, blue: 0))
        }
        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
        .mapControlVisibility(.hidden)
        .frame(height: Self.height)
        .environment(\.colorScheme, .light)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(alignment: .bottomLeading) {
            if let detail = place.detail {
                Text(detail)
                    .font(.system(size: 10.5, weight: .medium))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(8)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(.black.opacity(0.08), lineWidth: 1))
        .id(place)
    }
}

extension PlaceResult: Hashable {
    func hash(into h: inout Hasher) {
        h.combine(latitude); h.combine(longitude); h.combine(spanMeters)
    }
}
