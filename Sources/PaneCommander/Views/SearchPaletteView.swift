import AppKit
import SwiftUI

struct SearchPaletteView: View {
    @Bindable var appState: AppState

    @State private var query: String = ""
    @State private var cursorIndex: Int = 0
    @State private var snapshot: SearchProgressSnapshot = .empty
    @State private var session = SpotlightSearchSession()
    @State private var debounceTask: Task<Void, Never>?
    @State private var focusToken: UInt64 = 1

    private var rootTab: TabState {
        appState.pane(appState.activePane).activeTab
    }

    private var rootURL: URL {
        rootTab.currentURL.standardizedFileURL
    }

    var body: some View {
        let items = snapshot.items
        let clampedCursor = items.isEmpty ? 0 : min(max(0, cursorIndex), items.count - 1)

        VStack(spacing: 0) {
            // Search input header
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)

                    SearchPaletteField(
                        text: $query,
                        placeholder: L10n.format("search.placeholder", BookmarkFormatting.shortPath(rootURL.path)),
                        focusToken: focusToken,
                        onMoveUp: {
                            guard !items.isEmpty else { return }
                            cursorIndex = max(0, clampedCursor - 1)
                        },
                        onMoveDown: {
                            guard !items.isEmpty else { return }
                            cursorIndex = min(items.count - 1, clampedCursor + 1)
                        },
                        onSubmit: {
                            guard !items.isEmpty else { return }
                            let idx = min(max(0, cursorIndex), items.count - 1)
                            appState.revealSearchResult(items[idx])
                        },
                        onFeedToListbox: {
                            feedCurrentResultsToPane()
                        },
                        onClose: {
                            appState.closeSearchPalette()
                        }
                    )
                    .frame(height: 22)

                    Button {
                        appState.closeSearchPalette()
                    } label: {
                        Text("Esc")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(Color.secondary.opacity(0.16))
                            )
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: 8) {
                    HStack(spacing: 2) {
                        ForEach(SearchMode.allCases, id: \.self) { mode in
                            let selected = appState.searchMode == mode
                            Button {
                                guard appState.searchMode != mode else { return }
                                appState.searchMode = mode
                                runSearchImmediately()
                                focusToken &+= 1
                            } label: {
                                Text(mode.title)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(selected ? Color.white : .secondary)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(selected ? Color.accentColor : Color.clear)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(2)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.secondary.opacity(0.12))
                    )

                    Spacer()

                    if snapshot.isSearching {
                        ProgressView()
                            .controlSize(.mini)
                    }

                    Text(L10n.format("search.scope", rootTab.hasActiveSearchQuery ? BookmarkFormatting.defaultLabel(for: rootURL) : rootTab.displayTitle))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            .padding(12)

            Divider()

            // Results list
            if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 22))
                        .foregroundStyle(.tertiary)
                    Text(L10n.text("search.empty.title"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Text(appState.searchMode == .spotlight
                         ? L10n.text("search.empty.spotlight")
                         : L10n.text("search.empty.disk_scan"))
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if items.isEmpty && !snapshot.isSearching {
                VStack(spacing: 6) {
                    Text(L10n.format("search.no_results", query))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    if appState.searchMode == .spotlight {
                        Button(L10n.text("search.try_disk_scan")) {
                            appState.searchMode = .diskScan
                            runSearchImmediately()
                        }
                        .buttonStyle(.link)
                        .font(.system(size: 11.5))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical) {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                resultRow(item: item, index: index, isSelected: index == clampedCursor)
                            }
                        }
                        .padding(8)
                    }
                    .onChange(of: clampedCursor) { _, newCursor in
                        if newCursor >= 0, newCursor < items.count {
                            withAnimation(.easeOut(duration: 0.08)) {
                                proxy.scrollTo(items[newCursor].id, anchor: .center)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            Divider()

            // Footer
            HStack {
                if !items.isEmpty {
                    Text(snapshot.reachedLimit
                         ? L10n.format("search.footer.limit", items.count)
                         : L10n.format("search.footer.count", items.count))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                } else {
                    Text(snapshot.isSearching ? L10n.text("search.footer.searching") : L10n.text("search.footer.ready"))
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }

                Spacer()

                if !items.isEmpty {
                    Button {
                        feedCurrentResultsToPane()
                    } label: {
                        Text(L10n.text("search.palette.feed_button"))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(Color.accentColor.opacity(0.14))
                            )
                    }
                    .buttonStyle(.plain)
                }

                Text(L10n.text("search.footer.hints"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.65))
        }
        .frame(width: 580, height: 440)
        .background(Color(nsColor: .windowBackgroundColor))
        .onChange(of: query) { _, _ in
            cursorIndex = 0
            scheduleSearch()
        }
        .onAppear {
            focusToken &+= 1
        }
        .onDisappear {
            debounceTask?.cancel()
            session.cancel()
        }
        .onExitCommand {
            appState.closeSearchPalette()
        }
    }

    private func resultRow(item: SearchResultItem, index: Int, isSelected: Bool) -> some View {
        Button {
            appState.revealSearchResult(item)
        } label: {
            HStack(spacing: 10) {
                Image(nsImage: icon(for: item))
                    .resizable()
                    .scaledToFit()
                    .frame(width: 16, height: 16)
                    .opacity(item.isHidden ? 0.65 : 1.0)

                Text(item.name)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(item.isHidden ? .secondary : .primary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer(minLength: 10)

                Text(item.relativeDirectory)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.head)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .id(item.id)
        .onHover { hovering in
            if hovering {
                cursorIndex = index
            }
        }
    }

    private func icon(for item: SearchResultItem) -> NSImage {
        let entry = FileEntry(
            url: item.url,
            name: item.name,
            ext: item.isDirectory ? "" : item.url.pathExtension,
            size: item.size,
            createdAt: nil,
            modifiedAt: nil,
            isDirectory: item.isDirectory,
            isHidden: item.isHidden,
            isArchive: !item.isDirectory && ArchiveFormat.detect(for: item.url) != nil,
            isParentLink: false,
            isSymlink: false,
            contentType: nil
        )
        return IconProvider.shared.icon(for: entry)
    }

    private func feedCurrentResultsToPane() {
        let items = snapshot.items
        guard !items.isEmpty else { return }
        debounceTask?.cancel()
        session.cancel()
        appState.feedSearchPaletteResultsToActivePane(
            rootURL: rootURL,
            query: query.trimmingCharacters(in: .whitespacesAndNewlines),
            items: items,
            reachedLimit: snapshot.reachedLimit
        )
    }

    private func scheduleSearch() {
        debounceTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            session.cancel()
            snapshot = .empty
            return
        }
        debounceTask = Task { @MainActor in
            do {
                try await Task.sleep(for: .milliseconds(120))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            runSearchImmediately()
        }
    }

    private func runSearchImmediately() {
        debounceTask?.cancel()
        let currentQuery = query
        let mode = appState.searchMode
        let targetRoot = rootURL
        session.start(in: targetRoot, query: currentQuery, mode: mode) { updated in
            snapshot = updated
            if cursorIndex >= updated.items.count {
                cursorIndex = max(0, updated.items.count - 1)
            }
        }
    }
}

// MARK: - AppKit Search Field

private struct SearchPaletteField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let focusToken: UInt64
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onSubmit: () -> Void
    let onFeedToListbox: () -> Void
    let onClose: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> SearchFocusableTextField {
        let field = SearchFocusableTextField()
        field.stringValue = text
        field.placeholderString = placeholder
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 13)
        field.cell?.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = context.coordinator
        field.onCommandEnter = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onFeedToListbox()
        }
        return field
    }

    func updateNSView(_ field: SearchFocusableTextField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text {
            field.stringValue = text
        }
        if field.placeholderString != placeholder {
            field.placeholderString = placeholder
        }
        if context.coordinator.lastFocusToken != focusToken {
            context.coordinator.lastFocusToken = focusToken
            field.requestFocus()
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: SearchPaletteField
        var lastFocusToken: UInt64 = 0

        init(parent: SearchPaletteField) {
            self.parent = parent
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            if parent.text != field.stringValue {
                parent.text = field.stringValue
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            switch commandSelector {
            case #selector(NSResponder.moveUp(_:)):
                parent.onMoveUp()
                return true
            case #selector(NSResponder.moveDown(_:)):
                parent.onMoveDown()
                return true
            case #selector(NSResponder.insertNewline(_:)):
                if NSApp.currentEvent?.modifierFlags.contains(.command) == true {
                    parent.onFeedToListbox()
                } else {
                    parent.onSubmit()
                }
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                parent.onClose()
                return true
            default:
                return false
            }
        }
    }
}

private final class SearchFocusableTextField: NSTextField {
    var onCommandEnter: (() -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        requestFocus()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if mods == .command && (event.keyCode == 36 || event.keyCode == 76) {
            onCommandEnter?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    func requestFocus() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window else { return }
            if window.firstResponder !== self && window.firstResponder !== self.currentEditor() {
                window.makeFirstResponder(self)
            }
        }
    }
}
