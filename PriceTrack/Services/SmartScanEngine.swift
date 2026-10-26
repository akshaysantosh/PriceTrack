import Foundation

/// Which service reads a receipt for Smart Scan. Claude reads the photo itself; TypeSafe judges
/// the lines on-device OCR already read (see `TypeSafeReceiptLabeler`). Without either key,
/// scanning uses on-device OCR alone.
enum SmartScanEngine: String, CaseIterable, Identifiable {
    case claude
    case typeSafe

    /// UserDefaults key for the engine picked in Settings, only consulted when both keys are saved.
    static let preferenceKey = "smartScanEngine"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .claude: return "Claude"
        case .typeSafe: return "TypeSafe"
        }
    }

    var keychainKey: KeychainStore.Key {
        switch self {
        case .claude: return .anthropic
        case .typeSafe: return .typeSafe
        }
    }

    var hasKey: Bool { !(KeychainStore.load(keychainKey) ?? "").isEmpty }

    /// The engine a scan will use: the only one with a saved key, or the one picked in Settings
    /// when both have keys (Claude until something else is picked). Nil when neither has a key.
    static var current: SmartScanEngine? {
        let available = allCases.filter(\.hasKey)
        guard available.count > 1 else { return available.first }
        return UserDefaults.standard.string(forKey: preferenceKey).flatMap(SmartScanEngine.init) ?? .claude
    }
}
