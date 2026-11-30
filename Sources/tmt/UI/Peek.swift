import AppKit
import SwiftUI

/// Shows more of a tab without selecting it, which would clear its mark. Clicks go through the panel to
/// the terminal underneath.
final class Peek {
    final class Target: ObservableObject { @Published var id: Session.ID? }

    static let delay = 0.4      // seconds the pointer rests on a card before the panel opens
    private let target = Target()
    private let top: NSLayoutConstraint
    private var waiting: (id: Session.ID, timer: Timer)?

    init(model: Model, ink: Color, paper: Color, in content: NSView, beside sidebar: NSView) {
        let panel = Glass(rootView: Panel(model: model, target: target, ink: ink, paper: paper))
        panel.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(panel)
        // Level with the card, as far as the window has room for that: near the bottom the panel
        // moves up, and must not be squeezed instead.
        top = panel.topAnchor.constraint(equalTo: content.topAnchor)
        top.priority = .defaultLow
        panel.setContentCompressionResistancePriority(.required, for: .vertical)
        NSLayoutConstraint.activate([
            top,
            panel.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: 8),
            panel.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -8),
            panel.topAnchor.constraint(greaterThanOrEqualTo: content.topAnchor, constant: 8),
            panel.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -8),
        ])
    }

    /// `y`: the card's top, in points below the window's. Opens after a moment, or at once when already open.
    func enter(_ id: Session.ID, at y: CGFloat) {
        waiting?.timer.invalidate()
        if target.id != nil { return show(id, at: y) }
        waiting = (id, Timer.scheduledTimer(withTimeInterval: Self.delay, repeats: false) { [weak self] _ in self?.show(id, at: y) })
    }

    /// A card the pointer has entered since then keeps the panel.
    func leave(_ id: Session.ID) {
        if waiting?.id == id { waiting?.timer.invalidate(); waiting = nil }
        if target.id == id { target.id = nil }
    }

    func show(_ id: Session.ID, at y: CGFloat) {
        waiting = nil
        top.constant = y
        target.id = id
    }

    static func ago(_ seconds: Int) -> String {
        switch seconds {
        case ..<5: "printing now"
        case ..<60: "printed \(seconds)s ago"
        case ..<3600: "printed \(seconds / 60)m ago"
        case ..<86400: "printed \(seconds / 3600)h ago"
        default: "printed \(seconds / 86400)d ago"
        }
    }

    /// Without the indentation the rows all share.
    static func rows(_ screen: [String]) -> [String] {
        let indent = screen.filter { !$0.isEmpty }.map { $0.prefix { $0 == " " }.count }.min() ?? 0
        return screen.map { String($0.dropFirst(indent)) }
    }
}

/// A view the pointer does not touch.
private final class Glass<Content: View>: NSHostingView<Content> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private struct Panel: View {
    @ObservedObject var model: Model
    @ObservedObject var target: Peek.Target
    let ink: Color, paper: Color

    var body: some View {
        // Nothing for the tab on screen: its terminal says more than the panel could.
        if let tab = model.tabs.first(where: { $0.id == target.id }), tab.id != model.selected,
           let screen = model.previews[tab.id], !screen.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(tab.name).font(.system(size: 12, weight: .semibold)).foregroundStyle(ink.opacity(0.9))
                    // Redrawn every second, because the time passes also while the session prints nothing.
                    if let printed = model.printed[tab.id] {
                        TimelineView(.periodic(from: .now, by: 1)) { clock in
                            Text(Peek.ago(Int(clock.date.timeIntervalSince1970) - printed))
                                .font(.system(size: 11)).foregroundStyle(ink.opacity(0.5))
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(Peek.rows(screen).enumerated()), id: \.offset) { Text($1.isEmpty ? " " : $1).lineLimit(1) }
                }
                .font(.system(size: 11, design: .monospaced)).foregroundStyle(ink.opacity(0.75))
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(paper, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(ink.opacity(0.3)))
        }
    }
}
