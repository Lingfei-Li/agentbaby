import SwiftUI

struct CareGlassSurface<Outline: InsettableShape>: ViewModifier {
    let outline: Outline
    let tint: Color
    let solidFill: Color
    let rim: Color
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        surface(content)
            .overlay { outline.strokeBorder(rim, lineWidth: 1).allowsHitTesting(false) }
    }

    @ViewBuilder private func surface(_ content: Content) -> some View {
        if reduceTransparency {
            content.background(solidFill, in: outline)
        } else if #available(iOS 26, *) {
            content.glassEffect(.regular.tint(tint), in: outline)
        } else {
            content.background {
                outline.fill(.ultraThinMaterial).overlay { outline.fill(tint) }
            }
        }
    }
}
