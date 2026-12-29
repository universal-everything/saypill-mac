import AppKit
import SwiftUI

/// A text in which `keys` and `buttons` between backticks look like little keys. **Bold** works too. It stays one Text, so it wraps and fits into any form.
/// The keys are as clear as a key in the settings, also in a sentence in grey. `tint` nil: they take the colour of the sentence.
func keyText(_ text: LocalizedStringResource, size: CGFloat = NSFont.systemFontSize, tint: Color? = .primary) -> Text { keyText(verbatim: String(localized: text), size: size, tint: tint) }
func keyText(verbatim text: String, size: CGFloat = NSFont.systemFontSize, tint: Color? = .primary) -> Text {
    guard let parts = try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else { return Text(verbatim: text) }
    return parts.runs.reduce(Text(verbatim: "")) { all, run in
        guard run.inlinePresentationIntent?.contains(.code) == true else { return all + Text(AttributedString(parts[run.range])) }
        let key = keyImage(String(parts[run.range].characters), size: size)
        return all + Text(Image(nsImage: key.image)).foregroundColor(tint).baselineOffset(-key.below)
    }
}

/// Drawn as a template, so it takes the colour of the text, in light and dark. `below`: how far it reaches below the line.
private func keyImage(_ name: String, size: CGFloat) -> (image: NSImage, below: CGFloat) {
    let font = NSFont.systemFont(ofSize: size * 0.88, weight: .medium), text = NSAttributedString(string: name, attributes: [.font: font, .foregroundColor: NSColor.black])
    let line = text.size(), sides = size * 0.42, below = (size * 0.28).rounded()
    let height = (font.capHeight + 2 * below + 1).rounded(), width = max(line.width + 2 * sides, height).rounded(.up)
    let image = NSImage(size: CGSize(width: width, height: height), flipped: false) { frame in
        let shape = NSBezierPath(roundedRect: frame.insetBy(dx: 0.5, dy: 0.5), xRadius: size * 0.3, yRadius: size * 0.3)
        NSColor.black.withAlphaComponent(0.1).setFill(); shape.fill()
        NSColor.black.withAlphaComponent(0.28).setStroke(); shape.stroke()
        text.draw(with: CGRect(x: (width - line.width) / 2, y: below + 0.5, width: line.width + 1, height: height), options: [])
        return true
    }
    image.isTemplate = true; image.accessibilityDescription = name
    return (image, below)
}

/// Keys to choose from, all in view: a click picks one.
struct KeyChoice<Key: Hashable>: View {
    let title: LocalizedStringResource, keys: [(key: Key, name: String)]
    @Binding var chosen: Key
    /// A key that always goes with it.
    var with: String?
    var body: some View {
        LabeledContent { KeyCaps(keys: keys, chosen: $chosen, with: with) } label: { Text(title) }
    }
}

struct KeyCaps<Key: Hashable>: View {
    let keys: [(key: Key, name: String)]
    @Binding var chosen: Key
    var with: String?
    var body: some View {
        HStack(spacing: 6) {
            ForEach(keys, id: \.key) { item in
                let on = item.key == chosen
                Button { chosen = item.key } label: { cap(item.name).foregroundStyle(on ? .white : .primary).background(on ? Color.accentColor : .primary.opacity(0.07), in: shape).overlay(shape.strokeBorder(.primary.opacity(on ? 0 : 0.18))) }
                    .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
            if let with { Text(verbatim: "+").foregroundStyle(.secondary); cap(with).foregroundStyle(.white).background(Color.accentColor, in: shape) }
        }.environment(\.layoutDirection, .leftToRight)
    }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 6, style: .continuous) }
    private func cap(_ name: String) -> some View { Text(verbatim: name).font(.system(size: 12, weight: .medium)).lineLimit(1).fixedSize().padding(.horizontal, 8).frame(minWidth: 28, minHeight: 24).contentShape(Rectangle()) }
}
