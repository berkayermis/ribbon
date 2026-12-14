import Foundation

/// Claude'un döndürdüğü açıklama (PLAN §4b). Soru ve proaktif terimler (M6) aynı şemayı kullanır.
struct Gloss: Codable, Sendable, Equatable {
    enum Kind: String, Codable, Sendable, CaseIterable {
        case person, place, org, concept, event, work, other
    }

    var anchor: String
    var anchorFoundOnPage: Bool
    var kind: Kind
    var title: String
    var summary: String
    var inThisBook: String
    var placeQuery: String?

    enum CodingKeys: String, CodingKey {
        case anchor
        case anchorFoundOnPage = "anchor_found_on_page"
        case kind, title, summary
        case inThisBook = "in_this_book"
        case placeQuery = "place_query"
    }

    /// Şema doğrulaması (JSON çözülebildikten sonra).
    var isValid: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty
            && !summary.trimmingCharacters(in: .whitespaces).isEmpty
            && (!anchorFoundOnPage || !anchor.trimmingCharacters(in: .whitespaces).isEmpty)
    }
}

enum Schemas {
    /// `claude --json-schema` için.
    static let glossJSON: String = {
        let schema: [String: Any] = [
            "type": "object",
            "additionalProperties": false,
            "required": ["anchor", "anchor_found_on_page", "kind", "title", "summary", "in_this_book", "place_query"],
            "properties": [
                "anchor": [
                    "type": "string",
                    "description": "The shortest span copied verbatim from the page text that names the thing asked about (e.g. \"Nash equilibria\"). Empty string if it is not on the page.",
                ],
                "anchor_found_on_page": ["type": "boolean"],
                "kind": ["type": "string", "enum": Gloss.Kind.allCases.map(\.rawValue)],
                "title": ["type": "string", "description": "Short display name."],
                "summary": ["type": "string", "description": "2-4 plain sentences for a curious general reader."],
                "in_this_book": [
                    "type": "string",
                    "description": "1-2 sentences on why it appears on this page, using the page context.",
                ],
                "place_query": [
                    "type": ["string", "null"],
                    "description": "Only when kind is place: a geocodable query such as \"Las Vegas, Nevada, USA\". Otherwise null.",
                ],
            ],
        ]
        let data = try! JSONSerialization.data(withJSONObject: schema, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }()
}
