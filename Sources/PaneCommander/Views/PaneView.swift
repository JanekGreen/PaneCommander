import SwiftUI

struct PaneView: View {
    @Bindable var appState: AppState
    let side: PaneSide

    private var pane: PaneState {
        appState.pane(side)
    }

    private var tab: TabState {
        pane.activeTab
    }

    private var isActive: Bool {
        appState.activePane == side
    }

    var body: some View {
        VStack(spacing: 0) {
            // Subtle top accent bar matching mockup.html
            Rectangle()
                .fill(isActive ? Color.accentColor : Color.clear)
                .frame(height: 2)

            // Tab bar (multiple tabs per pane)
            TabBarView(appState: appState, side: side)

            Divider()

            // Clickable / editable breadcrumbs bar
            BreadcrumbsBar(appState: appState, side: side)

            Divider()

            // Optional non-blocking error banner (keeps ".." entry accessible below)
            if let errorMessage = tab.errorMessage {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.system(size: 11))
                    Text(errorMessage)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.orange.opacity(0.10))

                Divider()
            }

            // Virtualized 120 Hz AppKit NSTableView
            FileTableView(
                side: side,
                tabID: tab.id,
                entries: tab.visibleEntries,
                entriesVersion: tab.visibleEntriesVersion,
                markedURLs: tab.markedURLs,
                cursorIndex: tab.cursorIndex,
                sortDescriptor: tab.sortDescriptor,
                isActive: isActive,
                isEditingPath: pane.isEditingPath,
                isModalOpen: appState.isAnyModalOpen,
                renamingURL: pane.renamingURL,
                isSearchFieldFocused: pane.isSearchFieldFocused,
                isSearchBarVisible: tab.isSearchBarVisible,
                searchRootURL: tab.hasActiveSearchQuery ? tab.searchResultsState?.rootURL : nil,
                currentDirectoryURL: tab.currentURL,
                isInsideArchive: tab.isInsideArchive,
                focusRequestID: pane.focusRequestID,
                onSelectionChange: { newIndex in
                    tab.cursorIndex = newIndex
                    appState.syncQuickLookIfVisible()
                },
                onSortChange: { descriptor in
                    tab.setSort(descriptor)
                },
                onActivateRow: {
                    appState.activateCurrentItem(in: side)
                },
                onNavigateParent: {
                    tab.navigateToParent()
                },
                onBackspace: {
                    tab.handleBackspace()
                },
                onToggleMark: {
                    tab.toggleMarkAtCursorAndAdvance()
                },
                onSelectAll: {
                    appState.setActivePane(side)
                    appState.selectAllInActivePane()
                },
                onDeselectAll: {
                    appState.setActivePane(side)
                    appState.deselectAllInActivePane()
                },
                onSwitchPane: {
                    appState.switchActivePane()
                },
                onSyncOppositePane: {
                    appState.setActivePane(side)
                    appState.matchOppositePaneToActive()
                },
                onToggleHidden: {
                    appState.toggleShowHidden()
                },
                onBecomeActive: {
                    appState.setActivePane(side)
                    if pane.isSearchFieldFocused {
                        pane.isSearchFieldFocused = false
                    }
                },
                onQuickFilterAppend: { text in
                    tab.appendQuickFilter(text)
                },
                onQuickFilterClear: {
                    if tab.isSearchBarVisible {
                        appState.cancelInlineSearch(in: side)
                    } else {
                        tab.clearQuickFilter()
                    }
                },
                onNewTab: {
                    appState.addTab(in: side)
                },
                onCloseTab: {
                    appState.closeTab(in: side, at: pane.activeTabIndex)
                },
                onEditPath: {
                    appState.beginEditingPath(in: side)
                },
                onCycleTab: { forward in
                    appState.setActivePane(side)
                    if forward {
                        pane.selectNextTab()
                    } else {
                        pane.selectPreviousTab()
                    }
                },
                onToggleBookmarks: {
                    appState.setActivePane(side)
                    appState.toggleBookmarksPopover()
                },
                onAddBookmark: {
                    appState.setActivePane(side)
                    appState.bookmarkCurrentDirectory()
                },
                onCopy: {
                    appState.setActivePane(side)
                    appState.requestTransfer(kind: .copy)
                },
                onMove: {
                    appState.setActivePane(side)
                    appState.requestTransfer(kind: .move)
                },
                onBeginRename: {
                    appState.setActivePane(side)
                    appState.requestInlineRename()
                },
                onCommitRename: { originalURL, newName in
                    appState.commitInlineRename(in: side, originalURL: originalURL, newName: newName)
                },
                onCancelRename: {
                    pane.cancelInlineRename(focusTable: true)
                },
                onNewFolder: {
                    appState.setActivePane(side)
                    appState.requestNewItem(isFile: false)
                },
                onNewFile: {
                    appState.setActivePane(side)
                    appState.requestNewItem(isFile: true)
                },
                onDelete: { permanent in
                    appState.setActivePane(side)
                    appState.requestDelete(permanentOnly: permanent)
                },
                onQuickLook: {
                    appState.setActivePane(side)
                    appState.toggleQuickLook()
                },
                onOpenTerminal: {
                    appState.setActivePane(side)
                    appState.openTerminalInActivePane()
                },
                onOpenSearch: {
                    appState.setActivePane(side)
                    appState.openSearchPalette()
                },
                onBeginInlineSearch: {
                    appState.setActivePane(side)
                    appState.beginInlineSearchInActivePane()
                },
                onRevealInFolder: {
                    appState.revealCurrentSearchResultInFolder(in: side)
                },
                onPackZip: {
                    appState.setActivePane(side)
                    appState.requestPackZip()
                },
                onUnpackArchive: {
                    appState.setActivePane(side)
                    appState.requestUnpackArchive()
                },
                onToggleShortcuts: {
                    appState.toggleShortcutsSheet()
                },
                onDropTransfer: { urls, destDir, kind, srcSide in
                    appState.requestDropTransfer(
                        sourceURLs: urls,
                        destinationDirectory: destDir,
                        kind: kind,
                        sourceSide: srcSide,
                        destinationSide: side
                    )
                },
                onExternalDragEnded: { operation in
                    appState.handleExternalDragEnded(in: side, operation: operation)
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Inline Search bar (⌥F7 Feed to Listbox) or Quick Filter bar
            if tab.isSearchBarVisible {
                inlineSearchBar
            } else if !tab.quickFilter.isEmpty {
                quickFilterBar
            }

            Divider()

            // Panel status bar
            statusBar
        }
        .background(Color(nsColor: isActive ? .textBackgroundColor : .underPageBackgroundColor))
        .contentShape(Rectangle())
    }

    private var quickFilterBar: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(Color.accentColor)
                .frame(height: 1.5)

            HStack(spacing: 8) {
                Text(L10n.text("pane.filter.label"))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.accentColor)

                Text(tab.quickFilter)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.head)

                Spacer(minLength: 8)

                if tab.totalItemCount == 0 {
                    Text(L10n.text("pane.filter.no_matches"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                } else {
                    Text("\(tab.totalItemCount) / \(tab.unfilteredItemCount)")
                        .font(.system(size: 11, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                Button {
                    appState.setActivePane(side)
                    tab.clearQuickFilter()
                    pane.requestTableFocus()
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
                .help(L10n.text("pane.filter.clear.help"))
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(Color(nsColor: .controlBackgroundColor))
        }
    }

    private var inlineSearchBar: some View {
        let searchState = tab.searchResultsState
        let queryText = searchState?.query ?? ""
        let isSearching = searchState?.isSearching ?? false
        let reachedLimit = searchState?.reachedLimit ?? false
        let hasQuery = !queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return VStack(spacing: 0) {
            Rectangle()
                .fill(Color.accentColor)
                .frame(height: 1.5)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.accentColor)

                InlineSearchTextField(
                    text: Binding(
                        get: { tab.searchResultsState?.query ?? "" },
                        set: { newValue in tab.updateInlineSearchQuery(newValue, immediate: false) }
                    ),
                    placeholder: L10n.text("search.inline.placeholder"),
                    shouldFocus: isActive && pane.isSearchFieldFocused && !appState.isAnyModalOpen,
                    focusToken: tab.searchBarFocusToken,
                    onFocusField: {
                        appState.setActivePane(side)
                        if !pane.isSearchFieldFocused {
                            pane.isSearchFieldFocused = true
                        }
                    },
                    onFocusList: {
                        appState.focusSearchResultsList(in: side)
                    },
                    onSubmit: { currentQuery in
                        tab.updateInlineSearchQuery(currentQuery, immediate: true)
                        appState.focusSearchResultsList(in: side)
                    },
                    onCancel: {
                        appState.cancelInlineSearch(in: side)
                    }
                )
                .frame(height: 20)

                if isSearching {
                    ProgressView()
                        .controlSize(.mini)
                }

                if hasQuery {
                    if tab.totalItemCount == 0 && !isSearching {
                        Text(L10n.text("pane.filter.no_matches"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    } else if tab.totalItemCount > 0 {
                        Text(reachedLimit ? "\(tab.totalItemCount)+" : "\(tab.totalItemCount)")
                            .font(.system(size: 11, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }

                Button {
                    appState.cancelInlineSearch(in: side)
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
                .help(L10n.text("search.inline.close.help"))
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(Color(nsColor: .controlBackgroundColor))
        }
    }

    private var statusBar: some View {
        HStack(spacing: 8) {
            if tab.markedCount > 0 {
                Text(L10n.format(
                    "pane.status.selected",
                    tab.markedCount,
                    FileFormatters.formatSize(tab.markedTotalBytes, isDirectory: false, isParentLink: false)
                ))
                    .fontWeight(.semibold)
                    .foregroundStyle(.orange)
                Text("·")
                    .foregroundStyle(.tertiary)
            }

            if tab.hasActiveSearchQuery || tab.quickFilter.isEmpty {
                Text(L10n.format("pane.status.items", tab.totalItemCount))
                    .foregroundStyle(.secondary)
            } else {
                Text(L10n.format("pane.status.items_filtered", tab.totalItemCount, tab.unfilteredItemCount))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            if tab.hasActiveSearchQuery,
               let entry = tab.currentEntry,
               !entry.isParentLink,
               let rootURL = tab.searchResultsState?.rootURL {
                let relDir = SpotlightSearchSession.relativeDirectoryPath(
                    of: entry.url.deletingLastPathComponent(),
                    relativeTo: rootURL
                )
                HStack(spacing: 6) {
                    Text(relDir)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Text(L10n.text("search.inline.reveal_hint"))
                        .foregroundStyle(.tertiary)
                }
            } else {
                Text(L10n.format("pane.status.free", FileFormatters.formatAvailableSpace(tab.volumeAvailableBytes)))
                    .foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 11, design: .monospaced))
        .monospacedDigit()
        .padding(.horizontal, 10)
        .frame(height: 24)
        .background(Color(nsColor: .controlBackgroundColor).opacity(isActive ? 1.0 : 0.7))
    }
}

// MARK: - AppKit Inline Search Field (⌥F7)

private struct InlineSearchTextField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let shouldFocus: Bool
    let focusToken: UInt64
    let onFocusField: () -> Void
    let onFocusList: () -> Void
    let onSubmit: (String) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> InlineSearchFocusableTextField {
        let field = InlineSearchFocusableTextField()
        field.stringValue = text
        field.placeholderString = placeholder
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .monospacedSystemFont(ofSize: 11.5, weight: .regular)
        field.cell?.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = context.coordinator
        field.onFocusField = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onFocusField()
        }
        return field
    }

    func updateNSView(_ field: InlineSearchFocusableTextField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text {
            field.stringValue = text
        }
        if field.placeholderString != placeholder {
            field.placeholderString = placeholder
        }
        if shouldFocus && context.coordinator.lastFocusToken != focusToken {
            context.coordinator.lastFocusToken = focusToken
            field.requestFocusAndSelectAll()
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: InlineSearchTextField
        var lastFocusToken: UInt64 = 0

        init(parent: InlineSearchTextField) {
            self.parent = parent
        }

        func controlTextDidBeginEditing(_ obj: Notification) {
            parent.onFocusField()
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            if parent.text != field.stringValue {
                parent.text = field.stringValue
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            switch commandSelector {
            case #selector(NSResponder.insertNewline(_:)):
                parent.onSubmit(control.stringValue)
                return true
            case #selector(NSResponder.moveDown(_:)):
                parent.onFocusList()
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                parent.onCancel()
                return true
            default:
                return false
            }
        }
    }
}

private final class InlineSearchFocusableTextField: NSTextField {
    var onFocusField: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        onFocusField?()
        super.mouseDown(with: event)
    }

    func requestFocusAndSelectAll() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window else { return }
            if window.firstResponder !== self && window.firstResponder !== self.currentEditor() {
                window.makeFirstResponder(self)
            }
            self.currentEditor()?.selectAll(nil)
        }
    }
}
