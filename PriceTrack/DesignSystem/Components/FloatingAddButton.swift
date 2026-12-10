import SwiftUI

/// The one solid-accent control on the list screens: a floating "add" button. Floating surfaces
/// get a soft shadow for elevation, per the design system.
struct FloatingAddButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Color.accentOn)
                .frame(width: 58, height: 58)
                .background(Circle().fill(Color.hueMarigold))
                .overlay(Circle().stroke(Color.ink, lineWidth: 1.5))
                // Hard shadow is its own shape behind the button, so it doesn't also shadow the icon.
                .background(Circle().fill(Color.ink).offset(x: 2, y: 2))
        }
        .accessibilityLabel("Add link")
    }
}
