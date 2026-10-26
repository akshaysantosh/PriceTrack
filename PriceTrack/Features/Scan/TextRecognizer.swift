import Foundation
import Vision
import UIKit

enum TextRecognizer {
    /// Both readings of one OCR pass. Vision usually returns a receipt row's name and its price as
    /// separate observations, so `lines` keeps them apart (the manual review assigns each one by
    /// tap) while `rows` joins what sits on the same printed row ("FARMDALE EGGS 12PK 700G   6.49")
    /// for readers that need the whole row, like `TypeSafeReceiptLabeler`.
    struct RecognizedText {
        let lines: [String]
        let rows: [String]
    }

    /// Recognizes text in the image and returns lines ordered top-to-bottom, matching receipt reading order.
    static func recognizeLines(in image: UIImage) async -> [String] {
        await recognizeText(in: image).lines
    }

    static func recognizeText(in image: UIImage) async -> RecognizedText {
        guard let cgImage = image.cgImage else { return RecognizedText(lines: [], rows: []) }

        let observations: [TextObservation] = await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                guard let results = request.results as? [VNRecognizedTextObservation], error == nil else {
                    continuation.resume(returning: [])
                    return
                }
                continuation.resume(returning: results.compactMap { observation in
                    observation.topCandidates(1).first.map { TextObservation(text: $0.string, box: observation.boundingBox) }
                })
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false

            // A UIImage's pixel buffer is often stored sideways/rotated relative to how it's
            // displayed (that's what .imageOrientation encodes) — cgImage strips that tag off,
            // so it must be passed to Vision explicitly or it reads the raw, wrongly-oriented
            // pixels. Without this, recognition on real camera/photo-library images is unreliable:
            // it silently drops or garbles many lines instead of failing loudly.
            let orientation = CGImagePropertyOrientation(rawValue: UInt32(image.imageOrientation.rawValue)) ?? .up
            let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:])
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(returning: [])
            }
        }

        // Vision's coordinate origin is bottom-left; sort descending on y to read top-to-bottom.
        let lines = observations.sorted { $0.box.origin.y > $1.box.origin.y }.map(\.text)
        return RecognizedText(lines: lines, rows: groupIntoRows(observations))
    }

    struct TextObservation {
        let text: String
        /// Normalized, bottom-left origin (Vision's convention).
        let box: CGRect
    }

    /// Joins observations that sit on the same printed row, left to right, rows top to bottom.
    /// Two observations share a row when their vertical centres are closer than half the shorter
    /// one's height — tight enough that neighbouring receipt rows (a full line height apart)
    /// stay separate, loose enough for a slightly tilted photo.
    static func groupIntoRows(_ observations: [TextObservation]) -> [String] {
        var rows: [[TextObservation]] = []
        for observation in observations.sorted(by: { $0.box.midY > $1.box.midY }) {
            if let last = rows.last?.last,
               abs(last.box.midY - observation.box.midY) < min(last.box.height, observation.box.height) / 2 {
                rows[rows.count - 1].append(observation)
            } else {
                rows.append([observation])
            }
        }
        return rows.map { row in
            row.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: "   ")
        }
    }

    /// Best-effort guess at a trailing dollar amount on a receipt line, e.g. "MILK A2 2L   $5.50" -> 5.50.
    /// This only pre-fills a suggestion in the assign sheet — the user always confirms/edits it.
    static func guessedPrice(in line: String) -> Decimal? {
        let pattern = #"\$?\s?(\d+\.\d{2})\s*$"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(line.startIndex..., in: line)
        guard let match = regex.firstMatch(in: line, range: range),
              let valueRange = Range(match.range(at: 1), in: line) else { return nil }
        return Decimal(string: String(line[valueRange]))
    }
}
