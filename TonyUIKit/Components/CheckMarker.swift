import SwiftUI

/// A ring, or a filled circle with a checkmark: something to check off, or checked off.
struct CheckMarker: View {
    let isChecked: Bool
    var diameter = TonySize.marker

    var body: some View {
        ZStack {
            if isChecked {
                Circle()
                    .fill(TonyColor.accentText)
                Image(systemName: "checkmark")
                    .resizable()
                    .scaledToFit()
                    .fontWeight(.bold)
                    .frame(width: TonySize.checkmark, height: TonySize.checkmark)
                    .foregroundStyle(TonyColor.canvas)
            } else {
                Circle()
                    .strokeBorder(TonyColor.ring, lineWidth: TonySize.border)
            }
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }
}
