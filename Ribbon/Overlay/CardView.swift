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

/// Açıklama kartı: çentikteki sarı ayraç uzar, kart onun ucunda açılır (2026-12-15 kullanıcı kararı: "Ayraçtan inen").
struct CardView: View {
    let content: CardContent
    var onClose: () -> Void

    static let width: CGFloat = 340
    /// Kartı çentiğe bağlayan ayraç parçası.
    static let stubHeight: CGFloat = 26
    /// Gölge için çevrede bırakılan boşluk.
    static let shadowInset: CGFloat = 18

    static let yellow = BookmarkRibbon.yellow
    static let ink = BookmarkRibbon.ink

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(Self.yellow)
                .frame(width: NotchModel.ribbonSize.width, height: Self.stubHeight)
            card
        }
        .padding(.horizontal, Self.shadowInset)
        .padding(.bottom, Self.shadowInset + 6)
        .environment(\.colorScheme, .light)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            switch content.status {
            case .loading:
                LoadingLines()
            case .loaded(let gloss):
                loaded(gloss)
            case .failed(let message):
                Text(message)
                    .font(.system(size: 13, design: .serif))
                    .foregroundStyle(Self.ink.opacity(0.75))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(Self.ink)
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .padding(.bottom, 16)
        .frame(width: Self.width, alignment: .leading)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: 14,
                                   bottomTrailingRadius: 14, topTrailingRadius: 3, style: .continuous)
                .fill(Self.yellow)
                .shadow(color: .black.opacity(0.4), radius: 16, y: 8)
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(kicker)
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .tracking(1)
                    .opacity(0.6)
                    .lineLimit(1)
                Text(title)
                    .font(.system(size: 21, weight: .semibold, design: .serif))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .frame(width: 20, height: 20)
                    .background(Self.ink.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)
        }
    }

    /// "YER · NV, UNITED STATES" gibi üst satır.
    private var kicker: String {
        guard case .loaded(let g) = content.status else { return content.status == .loading ? L("LOOKING…") : "RIBBON" }
        var parts = [KindPill.label(for: g.kind).uppercased(with: .current)]
        if let d = content.place?.detail { parts.append(d.uppercased()) }
        if !g.anchorFoundOnPage { parts.append(L("NOT ON THIS PAGE")) }
        return parts.joined(separator: " · ")
    }

    private var title: String {
        if case .loaded(let g) = content.status { return g.title }
        return content.provisionalTitle
    }

    @ViewBuilder
    private func loaded(_ g: Gloss) -> some View {
        Text(g.summary)
            .font(.system(size: 13.5, design: .serif))
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
        if !g.inThisBook.isEmpty {
            (Text(L("In this book: ")).fontWeight(.semibold) + Text(g.inThisBook))
                .font(.system(size: 13, design: .serif))
                .opacity(0.8)
                .lineSpacing(1.5)
                .fixedSize(horizontal: false, vertical: true)
        }
        if let place = content.place {
            MapCardView(place: place)
                .padding(.top, 4)
                .transition(.opacity)
        }
    }
}

struct KindPill: View {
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
                Text(L("Not on this page"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.orange.opacity(0.9))
            }
        }
        .foregroundStyle(.secondary)
    }

    private var label: String { Self.label(for: kind) }

    static func label(for kind: Gloss.Kind) -> String {
        switch kind {
        case .person: L("Person")
        case .place: L("Place")
        case .org: L("Organization")
        case .concept: L("Concept")
        case .event: L("Event")
        case .work: L("Work")
        case .other: L("Other")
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
                    .fill(CardView.ink.opacity(on ? 0.16 : 0.07))
                    .frame(width: (CardView.width - 36) * f, height: 9)
            }
        }
        .padding(.vertical, 2)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { on = true }
        }
    }
}
