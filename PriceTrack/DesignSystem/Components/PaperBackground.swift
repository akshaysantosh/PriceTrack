import SwiftUI

/// The page background: flat pale sage (`Color.bgPage`). The old paper grain was retired with
/// the tea-green design system; the type is kept so existing call sites don't change.
struct PaperBackground: View {
    /// Optional per-screen tint (e.g. a per-character menu colour). Defaults to the page tone.
    var base: Color = PaperGrain.base

    var body: some View {
        base.ignoresSafeArea().allowsHitTesting(false)
    }
}

enum PaperGrain {
    static let base = Color.bgPage

    /// Kept for call sites that tint the page; with no grain there is nothing to compensate for.
    static func lifted(red: Double, green: Double, blue: Double) -> Color {
        Color(red: red, green: green, blue: blue)
    }
}
