import SwiftUI
import UIKit

extension Notification.Name {
    fileprivate static let deviceDidShake = Notification.Name("TonyDebug.deviceDidShake")
}

extension UIWindow {
    // SwiftUI offers no shake event: the window, first in the responder chain, is where UIKit reports it.
    override open func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        super.motionEnded(motion, with: event)
        guard motion == .motionShake else { return }
        NotificationCenter.default.post(name: .deviceDidShake, object: nil)
    }
}

public struct ShakeGate: ViewModifier {
    let action: () -> Void

    public func body(content: Content) -> some View {
        content.onReceive(NotificationCenter.default.publisher(for: .deviceDidShake)) { _ in action() }
    }
}

extension View {
    public func onShake(perform action: @escaping () -> Void) -> some View {
        modifier(ShakeGate(action: action))
    }
}
