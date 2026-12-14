import Foundation
import Observation
import os

private let log = Logger(subsystem: "com.berkayermis.glossmark", category: "QueryCoordinator")

/// Soru akışı (PLAN §4). M3: yerel eşleştirme → anında alt çizgi. M4: Claude, M5: harita.
@MainActor @Observable
final class QueryCoordinator {
    struct Highlight: Equatable {
        var match: LocalMatcher.Match
        /// Hangi sayfaya ait. Sayfa değişince alt çizgi silinir.
        var pageHash: String
    }

    private(set) var highlight: Highlight?
    private(set) var lastMatchDuration: Duration?

    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private let pipeline: PagePipeline

    init(pipeline: PagePipeline) {
        self.pipeline = pipeline
    }

    /// keyUp sonrası çağrılır.
    func ask(_ question: String) {
        guard let page = pipeline.page, !page.containsSecrets else {
            clear()
            return
        }
        let start = ContinuousClock.now
        let match = LocalMatcher.match(question: question, in: page)
        lastMatchDuration = ContinuousClock.now - start
        log.info("local match: \(match == nil ? "none" : "\(match!.wordIndices.count) words", privacy: .public) in \(self.lastMatchDuration!.description, privacy: .public)")
        highlight = match.map { Highlight(match: $0, pageHash: page.hash) }
        onChange?()
    }

    func clear() {
        guard highlight != nil else { return }
        highlight = nil
        onChange?()
    }

    /// Sayfa değişince alt çizgiyi kaldır (PLAN §3 PageChangeDetector).
    func pageDidChange(to hash: String?) {
        if let h = highlight, h.pageHash != hash { clear() }
    }
}
