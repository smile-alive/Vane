import SwiftUI

/// A menu-item row: title, shortcut, and the accent highlight menus show under the pointer.
struct MenuRow: View {
    let title: LocalizedStringKey
    let shortcut: Character
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                Text(verbatim: "⌘\(String(shortcut).uppercased())")
                    .foregroundStyle(isHovered ? AnyShapeStyle(.white.opacity(0.8)) : AnyShapeStyle(.tertiary))
            }
            .foregroundStyle(isHovered ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(isHovered ? Color.accentColor : .clear, in: .rect(cornerRadius: 6))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(KeyEquivalent(shortcut))
        .onHover { isHovered = $0 }
    }
}
