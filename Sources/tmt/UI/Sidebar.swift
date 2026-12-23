import SwiftUI

struct Sidebar: View {
    @ObservedObject var model: Model
    let notice: Notice  // says what a click or a drag here was refused
    let ink: Color      // the terminal's foreground color; the sidebar is drawn in tints of it
    let paper: Color    // and its background, for what has to cover a line
    /// The pointer is on a tab's card, whose top is that many points below the window's, or with nil it left.
    var onHover: (Session.ID, CGFloat?) -> Void = { _, _ in }
    @AppStorage(Prefs.Key.previewRows) private var storedRows = Prefs.defaultRows    // read here so that a change redraws
    @AppStorage(Prefs.Key.groupBy) private var groupBy = ""             // these two as well
    @AppStorage(Prefs.Key.groupsFirst) private var groupsFirst = ""

    @Environment(\.accessibilityReduceMotion) private var still

    // The system accent color says "look here": the selection, a tab's mark, and the switches that are on.
    private let accent = Color(nsColor: .controlAccentColor)

    var body: some View {
        VStack(spacing: 0) {
            // The top row belongs to the title bar: the traffic lights and the buttons (see MainWindow).
            Color.clear.frame(height: 32 - Self.fade + 4)

            ScrollView {
                VStack(spacing: 10) {
                    ForEach(model.clusters) { cluster in
                        if let group = cluster.group { frame(group, cluster.tabs) } else { card(cluster.tabs[0], alone: true) }
                    }
                }
                // A card slides to its new place when the order changes. What a card shows changes at once.
                .animation(still ? nil : .easeInOut(duration: 0.25), value: model.shown.map(\.id))
                // More room on the right, for the scroll bar that floats there (see MainWindow).
                .padding(.leading, 8).padding(.trailing, 13).padding(.vertical, Self.fade)
            }
            // Cards fade out at both ends of the list, so that none runs on under the title bar's
            // buttons or is cut off by the window's edge. A list at rest starts below the fade.
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: Self.fade)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: Self.fade)
                }
            }
        }
        .overlay(alignment: .bottom) { Refused(notice: notice, ink: ink, paper: paper) }
        .ignoresSafeArea()
    }

    private static let fade: CGFloat = 10

    /// Always the same number of rows, so a card keeps its height while its session scrolls.
    private func rows(_ tab: Session) -> [String] {
        let count = Prefs.rows(storedRows)
        let lines = model.rows(of: tab.id).suffix(count)      // the setting may be ahead of the view's copy of it
        return lines + Array(repeating: " ", count: count - lines.count)
    }

    /// Where each card's top is, in points below the window's. Not view state: noting it must not redraw.
    private final class Tops { var y: [Session.ID: CGFloat] = [:] }
    @State private var tops = Tops()

    private func place(_ tab: Session) -> some View {
        GeometryReader { place in
            let _ = tops.y[tab.id] = place.frame(in: .global).minY
            Color.clear
        }
    }

    /// This goes on the card itself, last: a clear view behind it is told where the pointer is only once.
    private func hovered(_ tab: Session, _ inside: Bool) { onHover(tab.id, inside ? tops.y[tab.id] ?? 40 : nil) }

    /// Folded, a group lists its tabs' names, and a click anywhere opens it. These are buttons because a
    /// plain tap area does not see the clicks a debug copy is sent.
    private func frame(_ group: String, _ tabs: [Session]) -> some View {
        let folded = model.folded.contains(group)
        return Group {
            if folded {
                Button { model.fold(group, false) } label: {
                    VStack(spacing: 0) { ForEach(tabs) { row($0) } }.contentShape(Rectangle())
                }
            } else {
                VStack(spacing: 2) { ForEach(tabs) { card($0, alone: false) } }
            }
        }
        .padding(.horizontal, 4).padding(.bottom, 4).padding(.top, 10)
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(ink.opacity(0.18)))
        .overlay(alignment: .topLeading) {
            Button { model.fold(group, !folded) } label: {
                HStack(spacing: 4) {
                    Image(systemName: folded ? "chevron.right" : "chevron.down").font(.system(size: 8, weight: .bold))
                    Text(group).font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(ink.opacity(0.55))
                .padding(.horizontal, 5).padding(.vertical, 2)
                .background(paper)
                .contentShape(Rectangle())
            }
            .contextMenu { Button("Remove group from sidebar") { notice.attempt { () throws(Refusal) in try model.remove(group: group) } } }
            .offset(x: 8, y: -9)
        }
        .buttonStyle(.plain)
        .padding(.top, 8)       // room for the name, which sits half above the frame
    }

    private func outline(_ on: Bool, alone: Bool = false, radius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius).strokeBorder(on ? accent.opacity(0.9) : ink.opacity(alone ? 0.18 : 0))
    }

    /// A pulsing ring while the session prints, a dot once it has news. The ring is the thinner, so that
    /// news stands out more than work.
    private func title(_ tab: Session, _ name: Text) -> some View {
        HStack(spacing: 5) {
            name.lineLimit(1)
            switch model.marks[tab.id] {
            case .working: Image(systemName: "circle").font(.system(size: 7, weight: .bold)).foregroundStyle(accent).symbolEffect(.pulse, isActive: !still)
            case .unread: Image(systemName: "circle.fill").font(.system(size: 8)).foregroundStyle(accent)
            case nil: EmptyView()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A tab in a folded group.
    private func row(_ tab: Session) -> some View {
        let on = model.selected == tab.id
        return title(tab, Text(tab.name)).font(.system(size: 12, weight: on ? .semibold : .regular)).foregroundStyle(ink.opacity(on ? 1 : 0.6))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(ink.opacity(on ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 5))
            .background(place(tab))
            .overlay(outline(on, radius: 5))
            .onHover { hovered(tab, $0) }
    }

    private func card(_ tab: Session, alone: Bool) -> some View {
        let on = model.selected == tab.id, radius: CGFloat = alone ? 9 : 6
        return VStack(alignment: .leading, spacing: 4) {
            title(tab, Text(tab.name)).font(.system(size: 13, weight: .semibold)).foregroundStyle(ink.opacity(on ? 1 : 0.75))
            if let pin = model.pins[tab.id] { Pin(text: pin) }
            // One Text per screen row, so a long row is cut off instead of wrapping into the next.
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(rows(tab).enumerated()), id: \.offset) { Text($1).lineLimit(1) }
            }
            .font(.system(size: 10, design: .monospaced)).foregroundStyle(ink.opacity(on ? 0.6 : 0.42))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, alone ? 12 : 8).padding(.vertical, 7)     // names line up with those in a frame
        .background(ink.opacity(on ? 0.06 : 0), in: RoundedRectangle(cornerRadius: radius))
        .background(place(tab))
        .overlay(outline(on, alone: alone, radius: radius))
        .contentShape(Rectangle())
        .onTapGesture { notice.attempt { () throws(Refusal) in try model.select(tab.name) } }
        .contextMenu {
            if model.order == .input {
                Button("Send to Back") { notice.attempt { () throws(Refusal) in try model.sendToBack(tab.name) } }
                Divider()
            }
            Button("Rename…") { Dialogs.rename(tab.name, in: model) }
            Button("Remove from sidebar") { notice.attempt { () throws(Refusal) in try model.remove(tab.name) } }
            Divider()
            Button("Kill session…") { notice.attempt { () throws(Refusal) in try Dialogs.kill(tab.name, in: model) } }
        }
        // Dropping a card on another one puts it in that one's place.
        .draggable(tab.name)
        .dropDestination(for: String.self) { names, _ in
            guard let name = names.first, let position = model.tabs.firstIndex(of: tab) else { return false }
            return notice.attempt { () throws(Refusal) in try model.move(name, to: position) }
        }
        .onHover { hovered(tab, $0) }
    }
}

private struct Refused: View {
    @ObservedObject var notice: Notice
    let ink: Color, paper: Color

    var body: some View {
        if let text = notice.text {
            Text(text).font(.system(size: 11)).foregroundStyle(ink.opacity(0.85))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 9).padding(.vertical, 7)
                .background(paper, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(ink.opacity(0.3)))
                .padding(8)
        }
    }
}

/// The line a tab shows under its name, on its card and in its panel.
struct Pin: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(Color(nsColor: .controlAccentColor)).lineLimit(1)
    }
}
