import SwiftUI
import Security

/// Smart Scan settings (a Claude and/or TypeSafe API key), shown in a sheet from the gear button.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SmartScanEngine.preferenceKey) private var preferredEngine: SmartScanEngine = .claude
    /// Which engines have a key saved in the Keychain right now — drives the engine picker.
    @State private var savedEngines = Set(SmartScanEngine.allCases.filter(\.hasKey))

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.l) {
                Text("Add a Claude or TypeSafe API key and scanning reads item names, prices and quantities for you — you just confirm. Without a key, scanning still works using your phone's built-in text recognition.")
                    .font(AppFont.secondaryDetail())
                    .foregroundStyle(Color.textSecondary)

                APIKeyCard(
                    engine: .claude,
                    placeholder: "Claude API key (sk-ant-...)",
                    footnote: "Claude reads the receipt photo itself. Your key stays in this iPhone's secure Keychain and is only sent to Anthropic when you scan a receipt. Get one at console.anthropic.com (separate from a Claude subscription) — each scan costs a small fraction of a cent.",
                    onChange: refreshSavedEngines
                )

                APIKeyCard(
                    engine: .typeSafe,
                    placeholder: "TypeSafe API key",
                    footnote: "TypeSafe works from the text your phone reads off the receipt, picks out the items and prices, and leaves anything it's unsure of unticked for you to check. Your key stays in this iPhone's secure Keychain and only that text is sent to TypeSafe when you scan. Get one at console.typesafe.ai — a scan costs far less than a cent.",
                    onChange: refreshSavedEngines
                )

                if savedEngines.count > 1 {
                    CardView {
                        SectionLabel(text: "Read receipts with")
                        Picker("Read receipts with", selection: $preferredEngine) {
                            ForEach(SmartScanEngine.allCases) { engine in
                                Text(engine.displayName).tag(engine)
                            }
                        }
                        .pickerStyle(.segmented)
                        .padding(.top, 4)
                    }
                }
            }
            .padding(AppSpacing.l)
        }
        .background(PaperBackground())
        .navigationTitle("Smart Scan")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
    }

    private func refreshSavedEngines() {
        savedEngines = Set(SmartScanEngine.allCases.filter(\.hasKey))
    }
}

/// One API key's field, Save/Remove buttons and Keychain status.
private struct APIKeyCard: View {
    let engine: SmartScanEngine
    let placeholder: String
    let footnote: String
    /// Called after the key is saved or removed, so the parent can update what depends on it.
    let onChange: () -> Void

    @State private var apiKey: String
    @State private var savedConfirmation = false
    @State private var saveErrorStatus: OSStatus?

    init(engine: SmartScanEngine, placeholder: String, footnote: String, onChange: @escaping () -> Void) {
        self.engine = engine
        self.placeholder = placeholder
        self.footnote = footnote
        self.onChange = onChange
        _apiKey = State(initialValue: KeychainStore.load(engine.keychainKey) ?? "")
    }

    private var hasKey: Bool {
        !apiKey.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.m) {
            CardView {
                SectionLabel(text: engine.displayName)
                SecureField(placeholder, text: $apiKey)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .padding(.top, 4)
                    .onChange(of: apiKey) {
                        savedConfirmation = false
                        saveErrorStatus = nil
                    }
            }

            HStack(spacing: AppSpacing.m) {
                if hasKey {
                    Button(role: .destructive) {
                        apiKey = ""
                        KeychainStore.delete(engine.keychainKey)
                        savedConfirmation = false
                        onChange()
                    } label: {
                        Text("Remove")
                    }
                    .buttonStyle(.primary(.calloutWarnText))
                }
                Button {
                    let status = KeychainStore.save(apiKey.trimmingCharacters(in: .whitespacesAndNewlines), for: engine.keychainKey)
                    if status == errSecSuccess {
                        savedConfirmation = true
                        saveErrorStatus = nil
                    } else {
                        savedConfirmation = false
                        saveErrorStatus = status
                    }
                    onChange()
                } label: {
                    Text("Save")
                }
                .buttonStyle(.solidAccent)
                .disabled(!hasKey)
            }

            if savedConfirmation {
                Text("Saved to this device's Keychain.")
                    .font(AppFont.caption())
                    .foregroundStyle(Color.accentSuccess)
            }
            if let saveErrorStatus {
                Text("Couldn't save to Keychain (error \(saveErrorStatus)). Try again — if it keeps happening, that error code will help track down why.")
                    .font(AppFont.caption())
                    .foregroundStyle(Color.calloutWarnText)
            }

            Text(footnote)
                .font(AppFont.caption())
                .foregroundStyle(Color.textMuted)
        }
    }
}
