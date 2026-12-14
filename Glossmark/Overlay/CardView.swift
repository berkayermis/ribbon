import SwiftUI

/// Kartın durumu.
struct CardContent: Equatable {
    enum Status: Equatable {
        case loading
        case loaded(Gloss)
        case failed(String)
    }

    var id = UUID()
    /// Yüklenirken gösterilen başlık (sorudan çıkan ifade).
    var provisionalTitle: String
    var status: Status
    /// Yer sorusuysa Apple Haritalar'dan gelen konum (M5).
    var place: PlaceResult?
}

/// Açıklama kartı. Sakin, okunaklı; Kindle'ın koyu temasına uyar.
struct CardView: View {
    let content: CardContent
    var onClose: () -> Void

    static let width: CGFloat = 320

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            switch content.status {
            case .loading:
                LoadingLines()
            case .loaded(let gloss):
                loaded(gloss)
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(width: Self.width, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.regularMaterial)
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(.white.opacity(0.08), lineWidth: 1))
                .shadow(color: .black.opacity(0.35), radius: 18, y: 6)
        }
        .environment(\.colorScheme, .dark)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 5) {
                if case .loaded(let g) = content.status {
                    KindPill(kind: g.kind, notOnPage: !g.anchorFoundOnPage)
                }
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 20)
                    .background(.white.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)
        }
    }

    private var title: String {
        if case .loaded(let g) = content.status { return g.title }
        return content.provisionalTitle
    }

    @ViewBuilder
    private func loaded(_ g: Gloss) -> some View {
        if let place = content.place {
            MapCardView(place: place)
                .transition(.opacity)
        }
        Text(g.summary)
            .font(.system(size: 13))
            .foregroundStyle(.primary.opacity(0.92))
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
        if !g.inThisBook.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("BU KİTAPTA")
                    .font(.system(size: 9.5, weight: .semibold))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
                Text(g.inThisBook)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .lineSpacing(1.5)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 2)
        }
    }
}

private struct KindPill: View {
    let kind: Gloss.Kind
    let notOnPage: Bool

    var body: some View {
        HStack(spacing: 6) {
            Label(label, systemImage: icon)
                .font(.system(size: 10, weight: .medium))
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(.white.opacity(0.08), in: Capsule())
            if notOnPage {
                Text("Bu sayfada geçmiyor")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.orange.opacity(0.9))
            }
        }
        .foregroundStyle(.secondary)
    }

    private var label: String {
        switch kind {
        case .person: "Kişi"
        case .place: "Yer"
        case .org: "Kurum"
        case .concept: "Kavram"
        case .event: "Olay"
        case .work: "Eser"
        case .other: "Diğer"
        }
    }

    private var icon: String {
        switch kind {
        case .person: "person"
        case .place: "mappin.and.ellipse"
        case .org: "building.2"
        case .concept: "lightbulb"
        case .event: "calendar"
        case .work: "book.closed"
        case .other: "sparkle"
        }
    }
}

/// Yüklenirken sakin, nefes alan üç satır.
private struct LoadingLines: View {
    @State private var on = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach([1.0, 0.92, 0.6], id: \.self) { f in
                RoundedRectangle(cornerRadius: 3)
                    .fill(.white.opacity(on ? 0.14 : 0.07))
                    .frame(width: (CardView.width - 32) * f, height: 9)
            }
        }
        .padding(.vertical, 2)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { on = true }
        }
    }
}
