import AppKit
import SwiftUI

/// Liquid Glass behind the panel, so it reads like the system menus.
struct GlassBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSGlassEffectView {
        let view = NSGlassEffectView()
        view.style = .regular
        view.cornerRadius = MenuPanel.cornerRadius
        return view
    }

    func updateNSView(_ view: NSGlassEffectView, context: Context) {}
}
