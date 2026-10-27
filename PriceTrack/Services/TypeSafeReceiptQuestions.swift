import Foundation

/// Every piece of wording `TypeSafeReceiptLabeler` sends to TypeSafe's Jev, kept in one place so
/// it can be read and tuned without touching the parsing code. Jev only makes judgments here
/// ("is this line a product?", "which of these amounts is the line's total?"); the decisions those
/// judgments feed — what becomes an item, its price, its quantity — live in the labeler.
enum TypeSafeReceiptQuestions {
    /// Pinned rather than `jev-latest`, so an alias move can't shift answers under tuned thresholds.
    static let model = "jev-1.14.0"

    /// TypeSafe's suggested starting thresholds — not yet tuned against real receipts. A Noul at or
    /// above `yes` reads as yes, at or below `no` as no, and the band between as "unsure".
    static let yes = 0.7
    static let no = 0.3

    // MARK: - Per-line judgments (asked for every OCR line)

    static func isProduct(path: String, text: String) -> [String: Any] {
        noul(
            "Does receipt line `\(path)` (\"\(text)\") name a product the shopper bought?",
            isTrue: "The line names one product that was bought, such as \"A2 MILK 2L 4.80\" or \"BANANAS CAVENDISH\".",
            isFalse: "The line is a total, subtotal, GST line, payment or card line, rewards points line, the shop's name or address, a bag fee, a weight line such as \"0.732 kg NET @ $3.90/kg 2.85\", or a discount line."
        )
    }

    static func isMeasureDetail(path: String, text: String, lineAbove: String) -> [String: Any] {
        noul(
            "Does receipt line `\(path)` (\"\(text)\") give the weight or number bought of the product on the line above it (\"\(lineAbove)\")?",
            isTrue: "The line only measures the product above it, such as \"0.732 kg NET @ $3.90/kg 2.85\" or \"2 @ $3.50 7.00\".",
            isFalse: "The line names a product of its own, or is a total, payment, discount, or shop line."
        )
    }

    static func isDiscount(path: String, text: String, lineAbove: String) -> [String: Any] {
        noul(
            "Does receipt line `\(path)` (\"\(text)\") take money off the product on the line above it (\"\(lineAbove)\")?",
            isTrue: "The line is a saving on that product, such as \"PRICE REDUCED -1.00\" or \"SPECIAL SAVING 0.80-\".",
            isFalse: "The line names another product, or is a total, payment, or shop line."
        )
    }

    // MARK: - Candidate picks (asked only when code found two or more candidates on a line)

    /// The options are the amount spans copied from the line, so the answer is always one of them.
    static func lineTotal(path: String, text: String, candidates: [String]) -> [String: Any] {
        choice(
            "On receipt line `\(path)` (\"\(text)\"), which amount is the price paid for the whole line?",
            criteria: Dictionary(uniqueKeysWithValues: candidates.map { ($0, NSNull() as Any) })
        )
    }

    static func packSize(path: String, text: String, candidates: [String]) -> [String: Any] {
        choice(
            "Which of these is the pack size of the product on receipt line `\(path)` (\"\(text)\")?",
            criteria: Dictionary(uniqueKeysWithValues: candidates.map { ($0, NSNull() as Any) })
        )
    }

    // MARK: - Whole-receipt judgments

    static let namesStore = noul(
        "Does `receipt_lines` name the shop that printed this receipt?",
        isTrue: "A shop name such as \"ALDI\", \"Coles\", or \"WW Metro\" appears on some line.",
        isFalse: "No line names the shop, as when the header was cut off the photo."
    )

    /// Asked alongside `namesStore` and only read when that says yes — a Choice always picks
    /// something, even when the receipt doesn't say.
    static let store: [String: Any] = choice(
        "Which shop printed the receipt in `receipt_lines`?",
        criteria: Dictionary(uniqueKeysWithValues: Store.allCases.map { ($0.displayName, storeDescription($0) as Any) })
    )

    private static func storeDescription(_ store: Store) -> String {
        switch store {
        case .aldi: return "An ALDI supermarket"
        case .coles: return "A Coles supermarket, including Coles Local and Coles Express"
        case .woolworths: return "A Woolworths supermarket, including Woolworths Metro, often printed as \"WW\""
        case .costco: return "A Costco warehouse"
        case .vegetableMarket: return "An independent fruit and vegetable shop or market stall"
        case .meatMarket: return "An independent butcher or meat market"
        case .asianStore: return "An Asian grocery store"
        }
    }

    // MARK: - Item matching (`TypeSafeItemMatcher`, one question per receipt item / tracked item pair)

    /// Both names arrive with pack sizes removed; sizes are compared in code, not by Jev.
    static func sameProduct(receiptItem: String, trackedItem: String) -> [String: Any] {
        noul(
            "Is the receipt item \"\(receiptItem)\" the same product as the tracked item \"\(trackedItem)\"?",
            isTrue: "They are the same product, such as \"A2 MILK LT\" and \"A2 Milk\", or \"BANANAS CAVENDISH\" and \"Bananas\".",
            isFalse: "They are different products or different varieties, such as \"LITE MILK\" and \"A2 Milk\", or \"OLIVE OIL SPRAY\" and \"Olive Oil\"."
        )
    }

    // MARK: - Request shapes

    private static func noul(_ instructions: String, isTrue: String, isFalse: String) -> [String: Any] {
        ["type": "noul", "instructions": instructions, "criteria": ["true": isTrue, "false": isFalse]]
    }

    private static func choice(_ instructions: String, criteria: [String: Any]) -> [String: Any] {
        ["type": "choice", "instructions": instructions, "criteria": criteria]
    }
}
