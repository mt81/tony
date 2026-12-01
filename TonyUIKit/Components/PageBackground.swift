import SwiftUI

/// The background of a tab: the surface, under the bars too.
public struct PageBackground: View {
    public init() {}

    public var body: some View {
        TonyColor.surface
            .ignoresSafeArea()
    }
}

#if DEBUG
#Preview("Page background") {
    PageBackground()
}
#endif
