import Foundation

/// Matches scanned receipt items to items you already track, so a new price joins the right price
/// history instead of starting a near-duplicate ("A2 MILK LT 2L" vs your "A2 Milk 2L").
///
/// 1. Code shortlists up to `maxCandidates` tracked items per receipt item by shared words.
/// 2. One TypeSafe request asks a yes/no question per (receipt item, tracked item) pair — each
///    question names both items, so nothing has to be looked up in a shared list. Pack sizes are
///    removed from both names first: size is code's job (unit prices), and in live tests a size
///    difference ("500G" vs "1kg") pulled same-product answers down to ~0.6.
/// 3. `decide` picks the highest-scoring pair: yes links it, unsure suggests it, no makes a new item.
enum TypeSafeItemMatcher {
    static let maxCandidates = 5

    enum Match: Equatable {
        /// Log against this tracked item.
        case existing(String)
        /// Probably this tracked item, but not sure enough to link without asking.
        case suggested(String)
        /// No tracked item fits; save as a new item.
        case new
    }

    struct Result {
        /// One per receipt item, in order.
        let matches: [Match]
        /// The tracked items each receipt item was compared against, best first — what the
        /// review screen offers when you change a match by hand.
        let candidates: [[String]]
    }

    /// Names that are identical once pack sizes are removed ("Greek Yoghurt 500G" and
    /// "Greek Yoghurt 1kg") are linked in code without asking; only the rest go to TypeSafe.
    /// Makes no request when nothing needs judging.
    static func match(receiptItems: [String], trackedItems: [String], store: Store?, apiKey: String) async throws -> Result {
        let candidates = receiptItems.map { shortlist(for: $0, in: trackedItems) }
        let exact = receiptItems.map { name in
            trackedItems.first { withoutSizes($0).caseInsensitiveCompare(withoutSizes(name)) == .orderedSame }
        }

        let pairs = receiptItems.indices.flatMap { i in
            exact[i] == nil ? candidates[i].indices.map { (i, $0) } : []
        }
        var response: TypeSafeResponse?
        if !pairs.isEmpty {
            let body = try requestBody(receiptItems: receiptItems, candidates: candidates, pairs: pairs, store: store)
            response = try TypeSafeResponse.decode(try await TypeSafeClient.send(body, apiKey: apiKey))
        }

        let matches = try receiptItems.indices.map { i -> Match in
            if let exact = exact[i] { return .existing(exact) }
            guard let response else { return .new }
            return try decide(candidates: candidates[i], scores: candidates[i].indices.map { try response.noul(questionName(i, $0)) })
        }
        return Result(matches: matches, candidates: candidates)
    }

    // MARK: - Shortlist (code)

    /// Tracked items sharing at least one word with the receipt item, most shared words first.
    /// A shortened receipt word counts when it starts a tracked word ("CHOC" -> "Chocolate").
    /// Pack sizes and numbers are left out, since a size difference doesn't make a different product.
    static func shortlist(for receiptItem: String, in trackedItems: [String]) -> [String] {
        let receiptWords = words(receiptItem)
        guard !receiptWords.isEmpty else { return [] }
        let scored: [(name: String, score: Int)] = trackedItems.map { tracked in
            let trackedWords = words(tracked)
            let score = receiptWords.filter { word in
                trackedWords.contains { $0 == word || (word.count >= 3 && $0.hasPrefix(word)) || (word.count >= 3 && word.hasPrefix($0) && $0.count >= 3) }
            }.count
            return (tracked, score)
        }
        return scored.filter { $0.score > 0 }
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.name < $1.name }
            .prefix(maxCandidates)
            .map(\.name)
    }

    /// The name with pack sizes and counts dropped: "A2 Milk Lt 2L" -> "A2 Milk Lt". Tokens mixing
    /// letters and digits are kept unless they look like a size, so "A2" survives.
    static func withoutSizes(_ name: String) -> String {
        name.split(separator: " ")
            .filter { $0.range(of: #"^\d+(\.\d+)?(ml|l|lt|ltr|g|gm|kg|pk|pack|x)?$"#, options: [.regularExpression, .caseInsensitive]) == nil }
            .joined(separator: " ")
    }

    private static func words(_ text: String) -> Set<String> {
        Set(text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 2 && !$0.contains(where: \.isNumber) })
    }

    // MARK: - Request

    private static func questionName(_ item: Int, _ candidate: Int) -> String {
        "same_item\(item)_candidate\(candidate)"
    }

    static func requestBody(receiptItems: [String], candidates: [[String]], pairs: [(Int, Int)], store: Store?) throws -> Data {
        var questions: [String: Any] = [:]
        for (i, c) in pairs {
            questions[questionName(i, c)] = TypeSafeReceiptQuestions.sameProduct(
                receiptItem: withoutSizes(receiptItems[i]), trackedItem: withoutSizes(candidates[i][c]))
        }
        // The shop helps with house brands ("KS" is Costco's, "WW" Woolworths').
        let state: [String: Any] = ["shop": store?.displayName ?? "unknown"]
        return try JSONSerialization.data(
            withJSONObject: ["model": TypeSafeReceiptQuestions.model, "state": state, "questions": questions],
            options: [.sortedKeys]
        )
    }

    // MARK: - Decision (code)

    /// | best pair         | outcome      |
    /// |-------------------|--------------|
    /// | ≥ yes             | `.existing`  |
    /// | between no and yes| `.suggested` |
    /// | ≤ no, or no pairs | `.new`       |
    private static func decide(candidates: [String], scores: [Double]) throws -> Match {
        guard let best = scores.indices.max(by: { scores[$0] < scores[$1] }) else { return .new }
        if scores[best] >= TypeSafeReceiptQuestions.yes { return .existing(candidates[best]) }
        if scores[best] > TypeSafeReceiptQuestions.no { return .suggested(candidates[best]) }
        return .new
    }
}
