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
                .shadow(color: Color.ink, radius: 0, x: 2, y: 2)
        }
        .accessibilityLabel("Add link")
    }
}
