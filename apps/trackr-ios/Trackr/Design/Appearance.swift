//
//  Light / dark: the user's choice in Einstellungen ("System" follows the
//  device). Applied to the window itself (`overrideUserInterfaceStyle`), so
//  SwiftUI, UIKit text views and the Palette's dynamic colors all follow —
//  and switching back to "System" works without a relaunch, which
//  `.preferredColorScheme(nil)` doesn't reliably do.
//

import SwiftUI

enum Appearance: String, CaseIterable {
    case system, light, dark

    static let storageKey = "appearance"

    var label: String {
        switch self {
        case .system: "System"
        case .light: "Hell"
        case .dark: "Dunkel"
        }
    }

    var style: UIUserInterfaceStyle {
        switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }
}

extension View {
    /// Puts the stored appearance on the window this view lives in.
    func appliesAppearance() -> some View {
        modifier(AppearanceModifier())
    }
}

private struct AppearanceModifier: ViewModifier {
    @AppStorage(Appearance.storageKey) private var appearance: Appearance = .system

    func body(content: Content) -> some View {
        content.background(WindowStyle(style: appearance.style).frame(width: 0, height: 0))
    }
}

private struct WindowStyle: UIViewRepresentable {
    let style: UIUserInterfaceStyle

    func makeUIView(context: Context) -> Probe {
        let view = Probe()
        view.style = style
        return view
    }

    func updateUIView(_ view: Probe, context: Context) {
        view.style = style
        view.apply(animated: true)
    }

    final class Probe: UIView {
        var style: UIUserInterfaceStyle = .unspecified

        override func didMoveToWindow() {
            super.didMoveToWindow()
            apply(animated: false)
        }

        func apply(animated: Bool) {
            guard let window, window.overrideUserInterfaceStyle != style else { return }
            guard animated else { return window.overrideUserInterfaceStyle = style }
            UIView.transition(with: window, duration: 0.25, options: .transitionCrossDissolve) {
                window.overrideUserInterfaceStyle = self.style
            }
        }
    }
}
