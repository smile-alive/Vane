import AppKit
import SwiftUI

// SwiftUI 的 glassEffect 会把 .secondary 文字也画成主文字的颜色，面板失去层级。
struct GlassBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSGlassEffectView {
        let view = NSGlassEffectView()
        view.style = .regular
        view.cornerRadius = MenuPanel.cornerRadius
        return view
    }

    func updateNSView(_ view: NSGlassEffectView, context: Context) {}
}
