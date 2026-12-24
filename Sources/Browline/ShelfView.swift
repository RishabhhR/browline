import AppKit
import SwiftUI

/// A place to park files while moving between apps. It keeps references, never copies.
struct ShelfView: View {
    @ObservedObject var model: NotchModel
    @ObservedObject var prefs: Prefs

    private var files: [URL] { prefs.shelf.filter { FileManager.default.fileExists(atPath: $0) }.map { URL(filePath: $0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if files.isEmpty {
                EmptyNote(symbol: "tray.and.arrow.down", title: "Drop files here",
                          detail: "Drag files onto the notch to keep them handy, then drag them out or AirDrop them.")
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) { ForEach(files, id: \.path) { file in ShelfItem(url: file) { prefs.shelf.removeAll { $0 == file.path } } } }
                        .padding(8)
                }
                .scrollIndicators(.never).frame(maxHeight: .infinity)
            }
        }
        .background {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(.white.opacity(model.dropTargeted ? 0.8 : 0.2), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
        }
        .overlay(alignment: .bottomTrailing) {
            if !files.isEmpty {
                HStack(spacing: 6) {
                    PillButton("AirDrop", symbol: "airplay.audio") { airDrop() }
                    PillButton("Clear") { prefs.shelf = [] }
                }
                .padding(10)
            }
        }
    }

    private func airDrop() {
        let service = NSSharingService(named: .sendViaAirDrop)
        guard let service, service.canPerform(withItems: files) else { NSSound.beep(); return }
        let urls = files
        model.close()
        NSApp.activate(ignoringOtherApps: true)
        service.perform(withItems: urls)
    }
}

private struct ShelfItem: View {
    let url: URL, remove: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 5) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 56, height: 56)
            Text(url.lastPathComponent).font(.system(size: 11)).lineLimit(2).multilineTextAlignment(.center).truncationMode(.middle)
        }
        .frame(width: 86, height: 104, alignment: .top).padding(6)
        .background(.white.opacity(hovering ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 10))
        .overlay(alignment: .topTrailing) {
            if hovering { IconButton("Remove from shelf", "xmark.circle.fill", size: 13, action: remove) }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(url) }
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .help(url.path)
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Open") { NSWorkspace.shared.open(url) }
        .accessibilityAction(named: "Remove from shelf", remove)
    }
}
