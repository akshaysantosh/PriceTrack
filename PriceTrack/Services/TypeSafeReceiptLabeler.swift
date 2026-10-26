import Foundation

/// "Select instead of generate" receipt reading with TypeSafe's Jev — an alternative to
/// `ClaudeReceiptParser` that starts from on-device OCR lines instead of the photo.
///
/// 1. Code finds every candidate on each line with regexes: money amounts and pack sizes.
/// 2. One TypeSafe request judges every line (product? weight detail? discount?) and, where a line
///    has several candidates, picks which one plays the role. All wording is in
///    `TypeSafeReceiptQuestions`.
/// 3. `decide` turns those judgments into items. It copies picked spans and does all the
///    arithmetic itself, so every price is an amount printed on the receipt — never one the model
///    wrote. Item names are the cleaned-up receipt text, since Jev doesn't generate text.
enum TypeSafeReceiptLabeler {
    struct LabeledItem {
        let item: ParsedReceiptItem
        /// False when a judgment behind this item fell between the thresholds, or a candidate
        /// couldn't be settled. Show it for review, but don't pre-select it.
        let isConfident: Bool
        /// Indexes into the OCR lines this item was built from (product, detail, discount).
        let sourceLines: [Int]
    }

    struct Result {
        let items: [LabeledItem]
        let storeGuess: Store?
        /// Product lines with no amount on them or on a detail line below; the user prices these.
        let unpricedLines: [String]
        /// The versioned model that answered, for logging next to any tuning decision.
        let model: String

        /// Lets `SmartReceiptReviewView` show this result unchanged.
        var parseResult: ClaudeReceiptParser.ParseResult {
            .init(items: items.map(\.item), storeGuess: storeGuess)
        }
    }

    enum LabelError: LocalizedError {
        case noLines
        case invalidResponse
        case apiError(String)

        var errorDescription: String? {
            switch self {
            case .noLines: return "No text was found on this receipt."
            case .invalidResponse: return "Couldn't understand TypeSafe's response."
            case .apiError(let message): return message
            }
        }
    }

    static func label(lines: [String], apiKey: String) async throws -> Result {
        let receipt = lines.enumerated().map { OCRLine(index: $0.offset, text: $0.element, idWidth: String(lines.count).count) }
        guard !receipt.isEmpty else { throw LabelError.noLines }
        let body = try requestBody(for: receipt)
        return try label(lines: lines, responseData: try await send(body, apiKey: apiKey))
    }

    /// Re-runs the decisions on a saved response, so a logged request/response pair can be
    /// replayed without calling the API again.
    static func label(lines: [String], responseData: Data) throws -> Result {
        let receipt = lines.enumerated().map { OCRLine(index: $0.offset, text: $0.element, idWidth: String(lines.count).count) }
        guard let response = try? JSONDecoder().decode(Response.self, from: responseData) else { throw LabelError.invalidResponse }
        return try decide(receipt, response)
    }

    // MARK: - Candidates (code)

    struct OCRLine {
        let index: Int
        /// The line's key under `receipt_lines` in the state, e.g. "line_07".
        let id: String
        let text: String
        /// Amounts that could be what this line charges or takes off, in line order. Unit rates
        /// ("@ $3.90/kg", "$3.50 each") are left out — they're never a line's total.
        let amounts: [Amount]
        let packSizes: [PackSize]

        var path: String { "receipt_lines.\(id)" }

        init(index: Int, text: String, idWidth: Int) {
            self.index = index
            self.id = "line_" + String(repeating: "0", count: max(0, idWidth - String(index + 1).count)) + String(index + 1)
            self.text = text
            self.amounts = Amount.find(in: text)
            self.packSizes = PackSize.find(in: text)
        }
    }

    struct Amount {
        let span: String
        /// Always positive; whether it's charged or taken off comes from the line's role.
        let value: Decimal

        private static let pattern = try! NSRegularExpression(pattern: #"(?<![\d.])-?\$?\s?(\d{1,4}\.\d{2})(?![\d.])-?"#)
        private static let ratePrefix = try! NSRegularExpression(pattern: #"@\s*$"#)
        private static let rateSuffix = try! NSRegularExpression(pattern: #"^\s*(/|each\b|ea\b|per\b)"#, options: .caseInsensitive)

        static func find(in text: String) -> [Amount] {
            let ns = text as NSString
            var seen = Set<String>()
            return pattern.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { match in
                let before = ns.substring(to: match.range.location)
                let after = ns.substring(from: match.range.location + match.range.length)
                let isRate = ratePrefix.firstMatch(in: before, range: NSRange(location: 0, length: (before as NSString).length)) != nil
                    || rateSuffix.firstMatch(in: after, range: NSRange(location: 0, length: (after as NSString).length)) != nil
                let span = ns.substring(with: match.range).trimmingCharacters(in: .whitespaces)
                guard !isRate, seen.insert(span).inserted,
                      let value = Decimal(string: ns.substring(with: match.range(at: 1))) else { return nil }
                return Amount(span: span, value: value)
            }
        }
    }

    struct PackSize {
        let span: String
        let quantity: Double
        let unit: UnitType

        private static let measure = try! NSRegularExpression(
            pattern: #"(?<![\d.])(\d+(?:\.\d+)?)\s?(ml|ltr|lt|l|kg|gm|g)\b"#, options: .caseInsensitive)
        private static let pack = try! NSRegularExpression(pattern: #"\b(\d+)\s?(pk|pack)\b"#, options: .caseInsensitive)
        private static let dozen = try! NSRegularExpression(pattern: #"\bdoz(en)?\b"#, options: .caseInsensitive)

        static func find(in text: String) -> [PackSize] {
            let ns = text as NSString
            let range = NSRange(location: 0, length: ns.length)
            var sizes: [PackSize] = measure.matches(in: text, range: range).compactMap { match in
                guard let quantity = Double(ns.substring(with: match.range(at: 1))) else { return nil }
                let unit: UnitType
                switch ns.substring(with: match.range(at: 2)).lowercased() {
                case "ml": unit = .millilitre
                case "l", "lt", "ltr": unit = .litre
                case "kg": unit = .kilogram
                default: unit = .gram
                }
                return PackSize(span: ns.substring(with: match.range), quantity: quantity, unit: unit)
            }
            sizes += pack.matches(in: text, range: range).compactMap { match in
                Double(ns.substring(with: match.range(at: 1))).map {
                    PackSize(span: ns.substring(with: match.range), quantity: $0, unit: .each)
                }
            }
            sizes += dozen.matches(in: text, range: range).map {
                PackSize(span: ns.substring(with: $0.range), quantity: 1, unit: .dozen)
            }
            var seen = Set<String>()
            return sizes.filter { seen.insert($0.span).inserted }
        }
    }

    /// Weight bought on a weight line, e.g. "0.732 kg NET @ $3.90/kg" -> 0.732. The "/kg" in the
    /// rate has no number directly before it, so it isn't matched.
    private static let weight = try! NSRegularExpression(pattern: #"(\d+\.\d+)\s?kg\b"#, options: .caseInsensitive)
    /// Count bought, on its own line or after the product name: "2 @ $3.50", "AVOCADO 3 @ $1.50",
    /// "QTY 3 x" -> 2 / 3 / 3. The digit lookbehind keeps "1.100 kg @" from matching.
    private static let multibuy = try! NSRegularExpression(
        pattern: #"(?:^\s*(?:qty\s*)?(\d{1,2})\s*x\b|(?<![\d.])(\d{1,2})\s*@)"#, options: .caseInsensitive)
    /// The "3 @ $1.50" part of a product line, dropped from its display name.
    private static let multibuyRate = try! NSRegularExpression(pattern: #"(?<![\d.])\d{1,2}\s*@\s*\$?\d+\.\d{2}(\s*(each|ea))?"#, options: .caseInsensitive)

    private static func firstNumber(_ regex: NSRegularExpression, in text: String) -> Double? {
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              let group = (1..<match.numberOfRanges).first(where: { match.range(at: $0).location != NSNotFound }) else { return nil }
        return Double(ns.substring(with: match.range(at: group)))
    }

    // MARK: - Request

    /// Exposed so the exact payload can be logged or replayed when an answer looks wrong.
    static func requestBody(for receipt: [OCRLine]) throws -> Data {
        var questions: [String: Any] = [
            "store_named": TypeSafeReceiptQuestions.namesStore,
            "store": TypeSafeReceiptQuestions.store
        ]
        for line in receipt {
            questions["product_\(line.id)"] = TypeSafeReceiptQuestions.isProduct(path: line.path, text: line.text)
            if line.index > 0 {
                let above = receipt[line.index - 1].text
                questions["detail_\(line.id)"] = TypeSafeReceiptQuestions.isMeasureDetail(path: line.path, text: line.text, lineAbove: above)
                questions["discount_\(line.id)"] = TypeSafeReceiptQuestions.isDiscount(path: line.path, text: line.text, lineAbove: above)
            }
            // Asked speculatively: only read if `decide` ends up needing this line's total or size.
            if line.amounts.count > 1 {
                questions["total_\(line.id)"] = TypeSafeReceiptQuestions.lineTotal(path: line.path, text: line.text, candidates: line.amounts.map(\.span))
            }
            if line.packSizes.count > 1 {
                questions["size_\(line.id)"] = TypeSafeReceiptQuestions.packSize(path: line.path, text: line.text, candidates: line.packSizes.map(\.span))
            }
        }
        let state = ["receipt_lines": Dictionary(uniqueKeysWithValues: receipt.map { ($0.id, $0.text) })]
        return try JSONSerialization.data(
            withJSONObject: ["model": TypeSafeReceiptQuestions.model, "state": state, "questions": questions],
            options: [.sortedKeys]
        )
    }

    private struct Response: Decodable {
        let model: String
        let answers: [String: Answer]

        struct Answer: Decodable {
            let noul: Double?
            let choice: String?
        }

        /// A missing answer is an error, never a quiet "no".
        func noul(_ name: String) throws -> Double {
            guard let value = answers[name]?.noul else { throw LabelError.invalidResponse }
            return value
        }

        func choice(_ name: String) throws -> String {
            guard let value = answers[name]?.choice else { throw LabelError.invalidResponse }
            return value
        }
    }

    private static func send(_ body: Data, apiKey: String) async throws -> Data {
        var request = URLRequest(url: URL(string: "https://api.typesafe.ai/v1/systemone")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        #if DEBUG
        print("TypeSafe request:", String(decoding: body, as: UTF8.self))
        #endif

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else { throw LabelError.invalidResponse }
        guard httpResponse.statusCode == 200 else {
            // `detail` is `{"error_type", "message"}` on auth errors and a plain string on others.
            let detail = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["detail"]
            let message = (detail as? [String: Any])?["message"] as? String ?? detail as? String
            throw LabelError.apiError(message ?? "TypeSafe request failed (HTTP \(httpResponse.statusCode))")
        }
        return data
    }

    // MARK: - Decisions (code)

    private enum Reading { case yes, unsure, no }

    private static func reading(_ p: Double) -> Reading {
        p >= TypeSafeReceiptQuestions.yes ? .yes : (p <= TypeSafeReceiptQuestions.no ? .no : .unsure)
    }

    /// The truth table, line by line:
    ///
    /// | product? | line below is…          | outcome                                                    |
    /// |----------|-------------------------|------------------------------------------------------------|
    /// | no       | —                       | skipped                                                    |
    /// | unsure   | —                       | item, not pre-selected                                     |
    /// | yes      | weight/qty detail (yes) | price from the detail line if it has one; weight/count from it |
    /// | yes      | detail (unsure)         | detail ignored, item not pre-selected                      |
    /// | yes      | discount (yes), 1 amount| amount subtracted from the price                           |
    /// | yes      | discount (unsure, or ≠1 amount) | not subtracted, item not pre-selected              |
    /// | any      | no amount anywhere      | listed in `unpricedLines`, no item                         |
    ///
    /// Lines consumed as another item's detail or discount aren't read as products themselves.
    private static func decide(_ receipt: [OCRLine], _ response: Response) throws -> Result {
        var items: [LabeledItem] = []
        var unpriced: [String] = []
        var consumed = Set<Int>()

        for line in receipt where !consumed.contains(line.index) {
            let product = reading(try response.noul("product_\(line.id)"))
            guard product != .no else { continue }
            var confident = product == .yes
            var used = [line.index]

            var detail: OCRLine?
            if let below = receipt[safe: line.index + 1] {
                switch reading(try response.noul("detail_\(below.id)")) {
                case .yes: detail = below; used.append(below.index)
                case .unsure: confident = false
                case .no: break
                }
            }

            let priceLine = (detail?.amounts.isEmpty == false) ? detail! : line
            guard var price = try lineTotal(of: priceLine, response) else {
                unpriced.append(line.text)
                continue
            }

            if let below = receipt[safe: (detail ?? line).index + 1] {
                switch reading(try response.noul("discount_\(below.id)")) {
                case .yes where below.amounts.count == 1:
                    price -= below.amounts[0].value
                    used.append(below.index)
                case .yes, .unsure: confident = false
                case .no: break
                }
            }
            if price <= 0 { confident = false; price = max(price, 0) }

            var quantity = 1.0
            var unit = UnitType.each
            if let weighed = detail.flatMap({ firstNumber(weight, in: $0.text) }) {
                quantity = weighed
                unit = .kilogram
            } else if let size = try packSize(of: line, response) {
                quantity = size.quantity
                unit = size.unit
            }
            if let count = firstNumber(multibuy, in: detail?.text ?? line.text), unit != .kilogram {
                quantity *= count
            }

            consumed.formUnion(used)
            items.append(LabeledItem(
                item: ParsedReceiptItem(name: displayName(line.text), price: price, quantity: quantity, unit: unit),
                isConfident: confident,
                sourceLines: used
            ))
        }

        let storeGuess: Store? = reading(try response.noul("store_named")) == .yes
            ? Store.allCases.first { $0.displayName == (try? response.choice("store")) }
            : nil

        return Result(items: items, storeGuess: storeGuess, unpricedLines: unpriced, model: response.model)
    }

    private static func lineTotal(of line: OCRLine, _ response: Response) throws -> Decimal? {
        switch line.amounts.count {
        case 0: return nil
        case 1: return line.amounts[0].value
        default:
            let picked = try response.choice("total_\(line.id)")
            return line.amounts.first { $0.span == picked }?.value
        }
    }

    private static func packSize(of line: OCRLine, _ response: Response) throws -> PackSize? {
        switch line.packSizes.count {
        case 0: return nil
        case 1: return line.packSizes[0]
        default:
            let picked = try response.choice("size_\(line.id)")
            return line.packSizes.first { $0.span == picked }
        }
    }

    /// The receipt's own words, tidied: amounts dropped, ALL-CAPS words title-cased, and tokens
    /// with digits ("A2", "2L") left as printed. "A2 MILK 2L   $4.80" -> "A2 Milk 2L".
    private static func displayName(_ text: String) -> String {
        var cleaned = multibuyRate.stringByReplacingMatches(
            in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: " ")
        for amount in Amount.find(in: text) { cleaned = cleaned.replacingOccurrences(of: amount.span, with: " ") }
        return cleaned
            .split(separator: " ")
            .map { word in word.contains(where: \.isNumber) ? String(word) : word.capitalized }
            .joined(separator: " ")
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
