import Foundation

/// The HTTP side of TypeSafe's System One endpoint, shared by every feature that asks Jev questions
/// (`TypeSafeReceiptLabeler`, `TypeSafeItemMatcher`). Builds nothing itself: callers send a
/// ready-made request body and read answers by question name.
enum TypeSafeClient {
    enum ClientError: LocalizedError {
        case invalidResponse
        case apiError(String)

        var errorDescription: String? {
            switch self {
            case .invalidResponse: return "Couldn't understand TypeSafe's response."
            case .apiError(let message): return message
            }
        }
    }

    static func send(_ body: Data, apiKey: String) async throws -> Data {
        var request = URLRequest(url: URL(string: "https://api.typesafe.ai/v1/systemone")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        #if DEBUG
        print("TypeSafe request:", String(decoding: body, as: UTF8.self))
        #endif

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else { throw ClientError.invalidResponse }
        guard httpResponse.statusCode == 200 else {
            // `detail` is `{"error_type", "message"}` on auth errors and a plain string on others.
            let detail = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["detail"]
            let message = (detail as? [String: Any])?["message"] as? String ?? detail as? String
            throw ClientError.apiError(message ?? "TypeSafe request failed (HTTP \(httpResponse.statusCode))")
        }
        return data
    }
}

/// A System One response, read by question name.
struct TypeSafeResponse: Decodable {
    let model: String
    let answers: [String: Answer]

    struct Answer: Decodable {
        let noul: Double?
        let choice: String?
    }

    static func decode(_ data: Data) throws -> TypeSafeResponse {
        guard let response = try? JSONDecoder().decode(TypeSafeResponse.self, from: data) else {
            throw TypeSafeClient.ClientError.invalidResponse
        }
        return response
    }

    /// A missing answer is an error, never a quiet "no".
    func noul(_ name: String) throws -> Double {
        guard let value = answers[name]?.noul else { throw TypeSafeClient.ClientError.invalidResponse }
        return value
    }

    func choice(_ name: String) throws -> String {
        guard let value = answers[name]?.choice else { throw TypeSafeClient.ClientError.invalidResponse }
        return value
    }
}
