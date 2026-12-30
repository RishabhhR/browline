import NotchCore
import SwiftUI

struct ClipboardView: View {
    @ObservedObject var model: NotchModel
    @ObservedObject var store: ClipboardStore
    @ObservedObject var monitor: ClipboardMonitor
    @ObservedObject var prefs: Prefs
    @FocusState private var searching: Bool

    var body: some View {
        let clips = model.clips
        let selected = clips.first { $0.id == model.selection } ?? clips.first
        HStack(spacing: 16) {
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.55))
                    TextField("Search clipboard", text: $model.query, prompt: Text(""))
                        .textFieldStyle(.plain).focused($searching)
                        .background(alignment: .leading) {
                            if model.query.isEmpty { Text("Search clipboard").foregroundStyle(.white.opacity(0.6)).accessibilityHidden(true) }
                        }
                    if !prefs.recordClipboard { Text("Paused").foregroundStyle(.orange) }
                }
                .font(.system(size: 12))
                .padding(.horizontal, 9).frame(height: 26)
                .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                .overlay(alignment: .trailing) {
                    HStack(spacing: 0) {
                        ModeButton("Copy several, then paste them in order", "square.stack.3d.up", on: model.collecting) { model.collecting.toggle() }
                        ModeButton("Snippets", "bookmark", on: model.clipMode == .snippets) { model.clipMode = model.clipMode == .snippets ? .history : .snippets }
                    }
                    .padding(.trailing, 2)
                }
                list(clips, selected)
                if model.collecting || !model.queue.isEmpty { queueBar }
            }
            .frame(width: 372)
            if let selected, selected.name != nil { SnippetEditor(item: selected, model: model, store: store).id(selected.id) }
            else if let selected { ClipPreview(item: selected, model: model, store: store) } else { Spacer() }
        }
        .onAppear { if model.focusSearch { searching = true } }
        .onChange(of: model.focusSearch) { _, on in searching = on }
    }

    private var queueBar: some View {
        HStack(spacing: 6) {
            Text(model.queue.isEmpty ? "Copy things in the order you want to paste them"
                 : "\(model.queue.count) queued · ⌃⌘B \(ClipboardMonitor.canPaste ? "pastes the next" : "readies the next, then ⌘V")")
                .font(.system(size: 11)).lineLimit(1)
            Spacer(minLength: 4)
            Button(model.queue.isEmpty ? "Cancel" : "Clear") { model.queue = []; model.collecting = false }
                .buttonStyle(.plain).font(.system(size: 11, weight: .semibold))
        }
        .padding(.horizontal, 9).frame(height: 24)
        .background(.orange.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder private func list(_ clips: [ClipItem], _ selected: ClipItem?) -> some View {
        if !monitor.canRead {
            VStack(spacing: 8) {
                Text("macOS is blocking clipboard access").font(.system(size: 12, weight: .semibold))
                PillButton("Allow in System Settings") { SystemSettings.open("Privacy_Pasteboard") }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if clips.isEmpty {
            if model.query.isEmpty, model.clipMode == .snippets {
                VStack(spacing: 8) {
                    Text("Keep text you use often").font(.system(size: 12, weight: .semibold))
                    PillButton("New snippet", symbol: "plus") { model.newSnippet() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.query.isEmpty {
                EmptyNote(symbol: "doc.on.clipboard", title: "No clips yet", detail: "Copy something and it will be kept here.")
            } else {
                EmptyNote(symbol: "magnifyingglass", title: "No matches", detail: "Try fewer words.")
            }
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(Array(clips.enumerated()), id: \.element.id) { i, item in
                            ClipRow(item: item, number: i < 9 ? i + 1 : nil, selected: item.id == selected?.id, queued: model.queue.firstIndex(of: item.id).map { $0 + 1 }, image: store.imageURL(for: item))
                                .onTapGesture { model.use(item) }
                                .onHover { if $0, !model.typing, Date.now.timeIntervalSince(model.lastKeyMove) > 0.4 { model.selection = item.id } }
                                .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
                                .accessibilityAction { model.use(item) }
                        }
                        if model.clipMode == .snippets {
                            Button { model.newSnippet() } label: {
                                Label("New snippet", systemImage: "plus").font(.system(size: 12)).foregroundStyle(.white.opacity(0.7))
                                    .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 27, alignment: .leading).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).help("New snippet (⌘N)")
                        }
                    }
                }
                .scrollIndicators(.never)
                .onChange(of: model.selection) { _, id in
                    if let id, Date.now.timeIntervalSince(model.lastKeyMove) < 0.4 { proxy.scrollTo(id) }
                }
            }
        }
    }
}

private struct ClipRow: View {
    let item: ClipItem, number: Int?, selected: Bool, queued: Int?, image: URL?

    var body: some View {
        HStack(spacing: 8) {
            ClipIcon(item: item, image: image).frame(width: 18, height: 18)
            if let name = item.name {
                Text(name).font(.system(size: 12, weight: .medium)).lineLimit(1).layoutPriority(1)
                Text(item.title).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
            } else {
                Text(item.title).font(.system(size: 12)).lineLimit(1).truncationMode(.tail)
            }
            Spacer(minLength: 6)
            if let queued {
                Text("\(queued)").font(.system(size: 10, weight: .bold)).monospacedDigit().foregroundStyle(.black)
                    .frame(minWidth: 16, minHeight: 16).background(.orange, in: Circle()).accessibilityLabel("Number \(queued) in the queue")
            }
            if item.pinned { Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(.white.opacity(0.6)).accessibilityLabel("Pinned") }
            if let number { Text("⌘\(number)").font(.system(size: 10)).monospacedDigit().foregroundStyle(.white.opacity(0.5)).accessibilityHidden(true) }
        }
        .padding(.horizontal, 8).frame(height: 27)
        .background(.white.opacity(selected ? 0.15 : 0), in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle())
    }
}

private struct ModeButton: View {
    let title: String, symbol: String, on: Bool, action: () -> Void
    init(_ title: String, _ symbol: String, on: Bool, action: @escaping () -> Void) { (self.title, self.symbol, self.on, self.action) = (title, symbol, on, action) }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).symbolVariant(on ? .fill : .none).font(.system(size: 12, weight: .medium))
                .foregroundStyle(on ? .orange : .white.opacity(0.7)).frame(width: 28, height: 22).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(title).accessibilityLabel(title).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Saves as you type.
private struct SnippetEditor: View {
    let item: ClipItem
    let model: NotchModel
    let store: ClipboardStore
    @State private var name: String
    @State private var text: String
    @FocusState private var field: Field?
    private enum Field { case name, text }

    init(item: ClipItem, model: NotchModel, store: ClipboardStore) {
        (self.item, self.model, self.store) = (item, model, store)
        _name = State(initialValue: item.name ?? "")
        _text = State(initialValue: item.text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Name", text: $name).textFieldStyle(.plain).font(.system(size: 12, weight: .semibold)).focused($field, equals: .name)
                .onSubmit { field = .text }
                .padding(.horizontal, 8).frame(height: 26).background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 7))
            TextEditor(text: $text).font(.system(size: 12)).scrollContentBackground(.hidden).focused($field, equals: .text)
                .padding(.horizontal, 3).padding(.vertical, 6).background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 7))
                .accessibilityLabel("Snippet text")
            HStack(spacing: 2) {
                if model.confirmingDelete == item.id { Text("Press delete again").font(.system(size: 10)).foregroundStyle(.orange) }
                Spacer()
                IconButton("Delete (⌘⌫)", "trash", size: 12) { model.delete(item) }
                IconButton("Add to queue (⌘Return)", "text.badge.plus", size: 12) { model.toggleQueued(item) }
                IconButton("Copy (Return)", "doc.on.doc", size: 12) { if let now = store.item(item.id) { model.use(now) } }
            }
        }
        .onChange(of: field) { _, f in model.typing = f != nil }
        .onChange(of: name) { save() }
        .onChange(of: text) { save() }
        .onAppear { if item.text.isEmpty { field = .name } }
    }

    private func save() {
        var s = item
        s.name = name; s.text = text
        store.saveSnippet(s)
    }
}

private struct ClipIcon: View {
    let item: ClipItem, image: URL?

    var body: some View {
        switch item.kind {
        case .color:
            RoundedRectangle(cornerRadius: 5).fill(Color(clip: item)).strokeBorder(.white.opacity(0.25))
        case .image:
            Thumbnail(url: image, points: 18).frame(width: 18, height: 18).clipShape(RoundedRectangle(cornerRadius: 4))
        case .files:
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.paths.first ?? "")).resizable()
        case .link: Image(systemName: "link").font(.system(size: 11)).foregroundStyle(.white.opacity(0.65))
        case .text: Image(systemName: "text.alignleft").font(.system(size: 11)).foregroundStyle(.white.opacity(0.65))
        }
    }
}

/// Decodes a small version off the main thread, so large screenshots don't slow the list.
private struct Thumbnail: View {
    let url: URL?, points: CGFloat
    var fit = false
    @State private var image: CGImage?

    var body: some View {
        Group {
            if let image { Image(image, scale: 2, label: Text("Image")).resizable().aspectRatio(contentMode: fit ? .fit : .fill) }
            else { Color.white.opacity(0.08) }
        }
        .task(id: url) {
            guard let url else { return }
            let size = points * 2
            image = await Task.detached {
                guard let s = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
                return CGImageSourceCreateThumbnailAtIndex(s, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: size,
                ] as CFDictionary)
            }.value
        }
    }
}

private struct ClipPreview: View {
    let item: ClipItem
    let model: NotchModel
    @ObservedObject var store: ClipboardStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            HStack(spacing: 2) {
                VStack(alignment: .leading, spacing: 1) {
                    if let s = item.sourceName { Text(s).fontWeight(.medium).lineLimit(1) }
                    Text(item.date, format: .relative(presentation: .named, unitsStyle: .abbreviated)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                }
                .font(.system(size: 10))
                Spacer()
                if item.kind == .link, let url = URL(string: item.text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                    IconButton("Open link", "arrow.up.right", size: 12) { NSWorkspace.shared.open(url); model.close() }
                }
                IconButton(item.pinned ? "Unpin (⌘P)" : "Pin (⌘P)", item.pinned ? "pin.slash" : "pin", size: 12) { store.togglePin(item.id) }
                IconButton("Delete (⌘⌫)", "trash", size: 12) { model.delete(item) }
                if item.kind == .text || item.kind == .link { IconButton("Save as snippet", "bookmark", size: 12) { model.newSnippet(from: item) } }
                if let words = item.imageText, !words.isEmpty { IconButton("Copy the text in this image", "text.viewfinder", size: 12) { model.use(.text(words)) } }
                IconButton("Add to queue (⌘Return)", "text.badge.plus", size: 12) { model.toggleQueued(item) }
                IconButton("Copy (Return)", "doc.on.doc", size: 12) { model.use(item) }
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch item.kind {
        case .image:
            Thumbnail(url: store.imageURL(for: item), points: 260, fit: true)
                .clipShape(RoundedRectangle(cornerRadius: 6)).frame(maxWidth: .infinity, maxHeight: .infinity)
        case .color:
            RoundedRectangle(cornerRadius: 8).fill(Color(clip: item))
                .overlay(alignment: .bottomLeading) {
                    Text(item.title).font(.system(size: 11, design: .monospaced)).padding(.horizontal, 6).padding(.vertical, 3)
                        .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 5)).padding(6)
                }
        case .files:
            ScrollView { Text(item.paths.joined(separator: "\n")).font(.system(size: 11)).frame(maxWidth: .infinity, alignment: .leading) }
        case .text, .link:
            ScrollView {
                Text(item.text.prefix(5000)).font(.system(size: 12)).lineSpacing(2).frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.never)
        }
    }
}

private extension Color {
    init(clip: ClipItem) {
        let c = clip.rgb ?? (0, 0, 0)
        self.init(red: c.0, green: c.1, blue: c.2)
    }
}
