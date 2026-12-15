import Foundation
import Observation
import os

private let log = Logger(subsystem: "com.berkayermis.ribbon", category: "QueryCoordinator")

/// Soru akışı (PLAN §4): (a) yerel eşleştirme → anında vurgu ve "yükleniyor" kartı,
/// (b) Claude → kartı doldur, anchor'ı doğrula/düzelt. (c) harita M5'te.
@MainActor @Observable
final class QueryCoordinator {
    struct Highlight: Equatable {
        var match: LocalMatcher.Match
        /// Hangi sayfaya ait. Sayfa değişince silinir.
        var pageHash: String
        /// `match.wordIndices` hangi OCR düzenine ait.
        var layoutID: UUID
        /// Yeni düzende bulunamadıysa (araç çubuğu üstünü örttü) geçici olarak gizli.
        var isVisible = true
    }

    /// Aynı sayfa yeniden okunduysa vurguyu yeni kelime indekslerine taşır. Sessizdir (onChange çağırmaz).
    func syncHighlight(to page: PageModel) {
        guard var h = highlight, h.pageHash == page.hash, h.layoutID != page.layoutID else { return }
        if let m = LocalMatcher.match(phrase: h.match.text, in: page) {
            h.match = m
            h.isVisible = true
        } else {
            h.isVisible = false
        }
        h.layoutID = page.layoutID
        highlight = h
    }

    private(set) var highlight: Highlight?
    private(set) var card: CardContent?
    private(set) var lastMatchDuration: Duration?
    private(set) var lastAnswerDuration: Duration?

    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private let pipeline: PagePipeline
    @ObservationIgnored private let bridge: ClaudeBridge
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var cardPageHash: String?
    @ObservationIgnored private var localIsExact = false

    init(pipeline: PagePipeline, bridge: ClaudeBridge) {
        self.pipeline = pipeline
        self.bridge = bridge
    }

    /// Konuşurken: kısmi transkriptten ifadeyi bul ve hemen vurgula. Kart açılmaz, Claude beklenmez.
    func preview(_ partial: String) {
        guard card == nil, let page = pipeline.page, !page.containsSecrets, !page.words.isEmpty else { return }
        let phrase = QuestionParser.phrase(from: partial)
        guard Self.isPreviewable(phrase), let match = LocalMatcher.match(phrase: phrase, in: page) else { return }
        guard highlight?.match.wordIndices != match.wordIndices else { return }
        highlight = Highlight(match: match, pageHash: page.hash, layoutID: page.layoutID)
        onChange?()
    }

    /// Yarım cümlede "the", "what" gibi sözcükler rastgele vurgulanmasın.
    nonisolated static func isPreviewable(_ phrase: String) -> Bool {
        let common: Set<String> = ["the", "and", "that", "this", "what", "where", "who", "when", "why",
                                   "how", "does", "mean", "about", "is", "are", "was", "of", "in", "a", "an"]
        let words = phrase.lowercased().split(separator: " ").map(String.init)
        return phrase.count >= 4 && words.contains { !common.contains($0) && $0.count >= 3 }
    }

    /// keyUp sonrası çağrılır.
    func ask(_ question: String) {
        task?.cancel()
        let phrase = QuestionParser.phrase(from: question)

        guard let page = pipeline.page, !page.words.isEmpty || page.containsSecrets else {
            highlight = nil
            showCard(title: phrase, status: .failed(L("Couldn't read the Kindle page.")), pageHash: nil)
            return
        }
        guard !page.containsSecrets else {
            highlight = nil
            showCard(title: phrase, status: .failed(ClaudeError.sensitiveContent.userMessage), pageHash: page.hash)
            return
        }

        // (a) Yerel eşleştirme: < 300 ms.
        let start = ContinuousClock.now
        let match = LocalMatcher.match(phrase: phrase, in: page)
        lastMatchDuration = ContinuousClock.now - start
        localIsExact = match.map {
            TextNormalizer.normalize($0.text).contains(TextNormalizer.normalize(phrase))
        } ?? false
        highlight = match.map { Highlight(match: $0, pageHash: page.hash, layoutID: page.layoutID) }
        showCard(title: match?.text ?? phrase, status: .loading, pageHash: page.hash)

        // (b) Claude.
        let prompt = Prompts.question(question, page: page)
        let cardID = card?.id
        let hash = page.hash
        task = Task { [weak self, bridge] in
            let asked = ContinuousClock.now
            let result: Result<Gloss, ClaudeError>
            do {
                result = .success(try await bridge.ask(prompt))
            } catch let e as ClaudeError {
                result = .failure(e)
            } catch {
                result = .failure(.failed(error.localizedDescription))
            }
            guard let self, !Task.isCancelled, self.card?.id == cardID, self.pipeline.page?.hash == hash else { return }
            self.lastAnswerDuration = ContinuousClock.now - asked
            log.info("answer in \(self.lastAnswerDuration!.description, privacy: .public)")
            switch result {
            case .success(let gloss):
                self.applyAnchor(gloss, page: self.pipeline.page ?? page)
                self.card?.status = .loaded(gloss)
                if gloss.kind == .place, let q = gloss.placeQuery {
                    self.onChange?()
                    if let place = await PlaceLookup.find(q),
                       !Task.isCancelled, self.card?.id == cardID {
                        self.card?.place = place
                    }
                }
            case .failure(let error):
                self.card?.status = .failed(error.userMessage)
            }
            self.onChange?()
        }
    }

    /// Claude'un anchor'ı yerel eşleşmeden farklıysa Claude'unkini kullan (PLAN §4b).
    private func applyAnchor(_ gloss: Gloss, page: PageModel) {
        let resolved = Self.resolveAnchor(local: highlight?.match, localIsExact: localIsExact, gloss: gloss, page: page)
        highlight = resolved.map { Highlight(match: $0, pageHash: page.hash, layoutID: page.layoutID) }
    }

    /// Son vurgu kararı (birim testli).
    /// - Claude "sayfada yok" derse: vurgu yok.
    /// - Claude'un anchor'ı sayfada bulunursa onu kullan; ama yerel eşleşme sorulan ifadenin kendisiyse
    ///   ve Claude'un anchor'ı onu kapsamıyorsa ("Oxford" ⊂ "Oxford philosophers") yerelde kal.
    nonisolated static func resolveAnchor(local: LocalMatcher.Match?, localIsExact: Bool,
                                          gloss: Gloss, page: PageModel) -> LocalMatcher.Match? {
        guard gloss.anchorFoundOnPage else { return nil }
        guard let claude = LocalMatcher.match(phrase: gloss.anchor, in: page) else { return local }
        if let local, localIsExact, !Set(claude.wordIndices).isSuperset(of: local.wordIndices) { return local }
        return claude
    }

    private func showCard(title: String, status: CardContent.Status, pageHash: String?) {
        let t = title.prefix(1).uppercased() + title.dropFirst()
        card = CardContent(provisionalTitle: t.isEmpty ? "…" : t, status: status)
        cardPageHash = pageHash
        onChange?()
    }

    /// Esc, dışarı tıklama veya ×.
    func closeCard() {
        task?.cancel()
        guard card != nil || highlight != nil else { return }
        card = nil
        highlight = nil
        onChange?()
    }

    /// Yeni soru başlarken.
    func clear() { closeCard() }

    /// Sayfa değişince vurguyu ve kartı kapat, Claude bağlamını sıfırla (PLAN §3, §5.4).
    func pageDidChange(to hash: String?) {
        var changed = false
        if let h = highlight, h.pageHash != hash { highlight = nil; changed = true }
        if card != nil, cardPageHash != nil, cardPageHash != hash {
            Logger(subsystem: "com.berkayermis.ribbon", category: "QueryCoordinator").info("card dropped: page changed")
            task?.cancel()
            card = nil
            changed = true
        }
        if changed { onChange?() }
    }

    func resetClaudeContext() {
        Task { [bridge] in await bridge.resetContext() }
    }
}
