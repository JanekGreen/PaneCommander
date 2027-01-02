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
                },
                onQuickFilterAppend: { text in
                    tab.appendQuickFilter(text)
                },
                onQuickFilterClear: {
                    tab.clearQuickFilter()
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
                onPackZip: {
                    appState.setActivePane(side)
                    appState.requestPackZip()
                },
                onUnpackArchive: {
                    appState.setActivePane(side)
                    appState.requestUnpackArchive()
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Quick Filter bar (appears automatically when typing in the active list)
            if !tab.quickFilter.isEmpty {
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

            if tab.quickFilter.isEmpty {
                Text(L10n.format("pane.status.items", tab.totalItemCount))
                    .foregroundStyle(.secondary)
            } else {
                Text(L10n.format("pane.status.items_filtered", tab.totalItemCount, tab.unfilteredItemCount))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text(L10n.format("pane.status.free", FileFormatters.formatAvailableSpace(tab.volumeAvailableBytes)))
                .foregroundStyle(.secondary)
        }
        .font(.system(size: 11, design: .monospaced))
        .monospacedDigit()
        .padding(.horizontal, 10)
        .frame(height: 24)
        .background(Color(nsColor: .controlBackgroundColor).opacity(isActive ? 1.0 : 0.7))
    }
}
