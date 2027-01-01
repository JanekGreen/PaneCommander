import AppKit
import SwiftUI

struct BookmarksPopoverView: View {
    @Bindable var appState: AppState

    @State private var query: String = ""
    @State private var cursorIndex: Int = 0
    @State private var recentExpanded: Bool = true
    @State private var searchFocusToken: UInt64 = 1

    private var filtered: FilteredBookmarkItems {
        appState.filteredBookmarkItems(query: query)
    }

    private var selectableItems: [BookmarkDisplayItem] {
        filtered.selectable(includeRecents: recentExpanded)
    }

    var body: some View {
        VStack(spacing: 0) {
            tabSwitcher

            Divider()

            if appState.bookmarksPopoverTab == .search {
                searchView
            } else {
                organizeView
            }

            if let feedback = appState.bookmarksFeedbackMessage {
                Divider()
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                    Text(feedback)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.orange.opacity(0.10))
            }
        }
        .frame(width: 360)
        .frame(maxHeight: 470)
        .background(Color(nsColor: .windowBackgroundColor))
        .onExitCommand {
            appState.closeBookmarksPopover()
        }
        .onAppear {
            cursorIndex = 0
            searchFocusToken &+= 1
        }
        .onChange(of: appState.bookmarksPopoverTab) { _, newTab in
            appState.bookmarksFeedbackMessage = nil
            if newTab == .search {
                cursorIndex = 0
                searchFocusToken &+= 1
            }
        }
    }

    // MARK: - Tab Switcher

    private var tabSwitcher: some View {
        HStack(spacing: 0) {
            tabButton(title: L10n.text("bookmarks.tab.search"), tab: .search)
            tabButton(title: L10n.text("bookmarks.tab.organize"), tab: .organize)
        }
    }

    private func tabButton(title: String, tab: BookmarksPopoverTab) -> some View {
        let isSelected = appState.bookmarksPopoverTab == tab
        return Button {
            appState.bookmarksPopoverTab = tab
        } label: {
            VStack(spacing: 0) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 34)
                Rectangle()
                    .fill(isSelected ? Color.accentColor : Color.clear)
                    .frame(height: 2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Search View

    private var searchView: some View {
        let items = filtered
        let selectable = items.selectable(includeRecents: recentExpanded)
        let clampedCursor = selectable.isEmpty ? 0 : min(max(0, cursorIndex), selectable.count - 1)

        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)

                BookmarkSearchField(
                    text: $query,
                    focusToken: searchFocusToken,
                    onMoveUp: {
                        guard !selectable.isEmpty else { return }
                        cursorIndex = max(0, clampedCursor - 1)
                    },
                    onMoveDown: {
                        guard !selectable.isEmpty else { return }
                        cursorIndex = min(selectable.count - 1, clampedCursor + 1)
                    },
                    onSubmit: { forceNewTab in
                        let currentSelectable = appState.filteredBookmarkItems(query: query)
                            .selectable(includeRecents: recentExpanded)
                        guard !currentSelectable.isEmpty else { return }
                        let idx = min(max(0, cursorIndex), currentSelectable.count - 1)
                        appState.openBookmarkPath(currentSelectable[idx].path, forceNewTab: forceNewTab)
                    },
                    onClose: {
                        appState.closeBookmarksPopover()
                    }
                )
                .frame(height: 20)

                Text("⌘D")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)

            Divider()

            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        Text(L10n.format("bookmarks.section.favorites", items.favorites.count))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 12)
                            .padding(.top, 8)
                            .padding(.bottom, 4)

                        if items.favorites.isEmpty {
                            Text(L10n.text("bookmarks.empty.filtered"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                        } else {
                            ForEach(Array(items.favorites.enumerated()), id: \.element.id) { index, item in
                                bookmarkRow(item: item, flatIndex: index, isSelected: index == clampedCursor)
                            }
                        }

                        if !items.volumes.isEmpty {
                            Divider()
                                .padding(.top, 6)

                            Text(L10n.format("bookmarks.section.volumes", items.volumes.count))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 12)
                                .padding(.top, 6)
                                .padding(.bottom, 4)

                            let volumeBaseIndex = items.favorites.count
                            ForEach(Array(items.volumes.enumerated()), id: \.element.id) { offset, item in
                                let flatIdx = volumeBaseIndex + offset
                                bookmarkRow(item: item, flatIndex: flatIdx, isSelected: flatIdx == clampedCursor)
                            }
                        }

                        if !items.recents.isEmpty {
                            Divider()
                                .padding(.top, 6)

                            Button {
                                recentExpanded.toggle()
                                let maxIdx = max(0, filtered.selectable(includeRecents: recentExpanded).count - 1)
                                cursorIndex = min(cursorIndex, maxIdx)
                            } label: {
                                HStack {
                                    Text(L10n.text("bookmarks.section.recent"))
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Image(systemName: recentExpanded ? "chevron.up" : "chevron.down")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if recentExpanded {
                                let baseIndex = items.favorites.count + items.volumes.count
                                ForEach(Array(items.recents.enumerated()), id: \.element.id) { offset, item in
                                    let flatIdx = baseIndex + offset
                                    bookmarkRow(item: item, flatIndex: flatIdx, isSelected: flatIdx == clampedCursor)
                                }
                            }
                        }
                    }
                    .padding(.bottom, 8)
                }
                .onChange(of: query) { _, _ in
                    cursorIndex = 0
                }
                .onChange(of: clampedCursor) { _, newCursor in
                    let currentSelectable = selectable
                    if newCursor >= 0, newCursor < currentSelectable.count {
                        withAnimation(.easeOut(duration: 0.08)) {
                            proxy.scrollTo(currentSelectable[newCursor].id, anchor: .center)
                        }
                    }
                }
            }
            .frame(minHeight: 140, maxHeight: 340)

            Divider()

            HStack {
                Text("Enter")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                Text(L10n.text("bookmarks.hint.open"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                Spacer()
                Text("⌘Enter")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                Text(L10n.text("bookmarks.hint.new_tab"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.65))
        }
    }

    private func bookmarkRow(item: BookmarkDisplayItem, flatIndex: Int, isSelected: Bool) -> some View {
        let isOpen = item.badge != nil
        let isEjecting = item.kind == .volume && appState.ejectingVolumePaths.contains(item.path)

        return HStack(spacing: 4) {
            Button {
                let forceNewTab = NSEvent.modifierFlags.contains(.command)
                appState.openBookmarkPath(item.path, forceNewTab: forceNewTab)
            } label: {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isOpen ? Color.accentColor.opacity(0.16) : Color.secondary.opacity(0.12))
                            .frame(width: 28, height: 28)
                        Image(systemName: rowIconName(for: item))
                            .font(.system(size: 13))
                            .foregroundStyle(rowIconColor(for: item, isOpen: isOpen))
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(item.label)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)

                            if let badge = item.badge {
                                Text(badge.title)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(Color.accentColor)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(
                                        Capsule()
                                            .fill(Color.accentColor.opacity(0.14))
                                    )
                            }
                        }

                        Text(subtitle(for: item))
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }

                    Spacer(minLength: 4)

                    if isOpen && item.kind != .volume {
                        Text("↵")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color.accentColor.opacity(0.85))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .leading)

            if item.kind == .volume && item.isEjectable {
                if isEjecting {
                    ProgressView()
                        .controlSize(.mini)
                        .frame(width: 22, height: 22)
                } else {
                    Button {
                        appState.requestEjectVolume(path: item.path, name: item.label)
                    } label: {
                        Image(systemName: "eject.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 22, height: 22)
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(Color.secondary.opacity(0.12))
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(L10n.format("bookmarks.volume.eject.help", item.label))
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isSelected ? Color.primary.opacity(0.08) : Color.clear)
                .padding(.horizontal, 4)
        )
        .id(item.id)
        .onHover { hovering in
            if hovering {
                cursorIndex = flatIndex
            }
        }
    }

    private func rowIconName(for item: BookmarkDisplayItem) -> String {
        if item.kind == .volume {
            return item.isNetworkVolume
                ? "externaldrive.connected.to.line.below.fill"
                : "externaldrive.fill"
        }
        return "folder.fill"
    }

    private func rowIconColor(for item: BookmarkDisplayItem, isOpen: Bool) -> Color {
        switch item.kind {
        case .bookmark:
            return .cyan
        case .volume:
            return isOpen ? .accentColor : .green
        case .recent:
            return .secondary
        }
    }

    private func subtitle(for item: BookmarkDisplayItem) -> String {
        if item.kind == .volume, let avail = item.availableBytes {
            return "\(item.shortPath) · \(L10n.format("pane.status.free", FileFormatters.formatAvailableSpace(avail)))"
        }
        if let lastVisitedAt = item.lastVisitedAt {
            return "\(item.shortPath) · \(BookmarkFormatting.relativeTime(from: lastVisitedAt))"
        }
        return item.shortPath
    }

    // MARK: - Organize View

    private var organizeView: some View {
        let activeTab = appState.pane(appState.activePane).activeTab

        return VStack(spacing: 0) {
            Button {
                appState.addCurrentDirectoryToBookmarks()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text(L10n.text("bookmarks.organize.add"))
                        .font(.system(size: 12, weight: .medium))
                    Text("(\(activeTab.displayTitle))")
                        .font(.system(size: 11, design: .monospaced))
                        .opacity(0.85)
                        .lineLimit(1)
                }
                .foregroundStyle(Color.white)
                .frame(maxWidth: .infinity)
                .frame(height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.accentColor)
                )
            }
            .buttonStyle(.plain)
            .padding(10)

            Divider()

            ScrollView(.vertical) {
                LazyVStack(spacing: 6) {
                    if appState.bookmarks.isEmpty {
                        Text(L10n.text("bookmarks.organize.empty"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 24)
                    } else {
                        ForEach(Array(appState.bookmarks.enumerated()), id: \.element.id) { index, bookmark in
                            organizeRow(bookmark: bookmark, index: index)
                        }
                    }
                }
                .padding(10)
            }
            .frame(minHeight: 160, maxHeight: 340)
        }
    }

    private func organizeRow(bookmark: Bookmark, index: Int) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(bookmark.label)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(BookmarkFormatting.shortPath(bookmark.path))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 4)

            HStack(spacing: 4) {
                Button {
                    appState.moveBookmark(at: index, offset: -1)
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 10, weight: .medium))
                        .frame(width: 22, height: 22)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Color.secondary.opacity(0.12)))
                }
                .buttonStyle(.plain)
                .disabled(index == 0)
                .help(L10n.text("bookmarks.organize.move_up.help"))

                Button {
                    appState.moveBookmark(at: index, offset: 1)
                } label: {
                    Image(systemName: "arrow.down")
                        .font(.system(size: 10, weight: .medium))
                        .frame(width: 22, height: 22)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Color.secondary.opacity(0.12)))
                }
                .buttonStyle(.plain)
                .disabled(index == appState.bookmarks.count - 1)
                .help(L10n.text("bookmarks.organize.move_down.help"))

                Button {
                    appState.removeBookmark(at: index)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Color.secondary.opacity(0.12)))
                }
                .buttonStyle(.plain)
                .help(L10n.text("bookmarks.organize.remove.help"))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .textBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }
}

// MARK: - AppKit Search Field for Instant Keyboard Handling

private struct BookmarkSearchField: NSViewRepresentable {
    @Binding var text: String
    let focusToken: UInt64
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onSubmit: (Bool) -> Void
    let onClose: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> BookmarkFocusableTextField {
        let field = BookmarkFocusableTextField()
        field.stringValue = text
        field.placeholderString = L10n.text("bookmarks.search.placeholder")
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 12.5)
        field.cell?.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = context.coordinator
        field.onCommandEnter = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onSubmit(true)
        }
        field.onToggleClose = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onClose()
        }
        return field
    }

    func updateNSView(_ field: BookmarkFocusableTextField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text {
            field.stringValue = text
        }
        if context.coordinator.lastFocusToken != focusToken {
            context.coordinator.lastFocusToken = focusToken
            field.requestFocus()
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: BookmarkSearchField
        var lastFocusToken: UInt64 = 0

        init(parent: BookmarkSearchField) {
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
                let forceNewTab = NSApp.currentEvent?.modifierFlags.contains(.command) ?? false
                parent.onSubmit(forceNewTab)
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

private final class BookmarkFocusableTextField: NSTextField {
    var onCommandEnter: (() -> Void)?
    var onToggleClose: (() -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        requestFocus()
    }

    func requestFocus() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window else { return }
            if window.firstResponder !== self && window.firstResponder !== self.currentEditor() {
                window.makeFirstResponder(self)
            }
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if mods == .command {
            if event.keyCode == 36 || event.keyCode == 76 {
                onCommandEnter?()
                return true
            }
            if event.charactersIgnoringModifiers?.lowercased() == "d" {
                onToggleClose?()
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}
