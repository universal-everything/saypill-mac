import SwiftUI

/// Opens with a click anywhere on its title. By itself, macOS only takes the small arrow.
struct Disclosure<Content: View>: View {
    let title: LocalizedStringResource
    @State private var isOpen: Bool
    @ViewBuilder var content: Content
    init(_ title: LocalizedStringResource, isOpen: Bool = false, @ViewBuilder content: () -> Content) { self.title = title; _isOpen = State(initialValue: isOpen); self.content = content() }
    var body: some View {
        DisclosureGroup(isExpanded: $isOpen) { content } label: {
            Text(title).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()).onTapGesture { withAnimation { isOpen.toggle() } }
        }
    }
}
