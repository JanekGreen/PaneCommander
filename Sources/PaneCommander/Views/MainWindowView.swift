import SwiftUI

struct MainWindowView: View {
    @Bindable var appState: AppState

    var body: some View {
        VStack(spacing: 0) {
            HSplitView {
                PaneView(appState: appState, side: .left)
                    .frame(minWidth: 340, maxWidth: .infinity, maxHeight: .infinity)

                PaneView(appState: appState, side: .right)
                    .frame(minWidth: 340, maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            FunctionKeyBar(appState: appState)
        }
        .frame(minWidth: 700, minHeight: 420)
        .overlay(alignment: .bottom) {
            if let message = appState.toastMessage {
                Text(message)
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color(nsColor: .windowBackgroundColor))
                            .shadow(color: .black.opacity(0.28), radius: 10, y: 4)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                    )
                    .padding(.bottom, 44)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .animation(.easeOut(duration: 0.16), value: appState.toastMessage)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if !appState.visibleOperationJobs.isEmpty {
                    queueToolbarButton
                }

                Button {
                    appState.toggleBookmarksPopover()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "star.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.orange)
                        Text(L10n.text("toolbar.bookmarks"))
                            .font(.system(size: 11.5, weight: .medium))
                        Text("⌘D")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.secondary.opacity(appState.isBookmarksPopoverPresented ? 0.24 : 0.14))
                    )
                    .foregroundStyle(Color.primary)
                }
                .buttonStyle(.plain)
                .help(L10n.text("toolbar.bookmarks.help"))
                .popover(
                    isPresented: $appState.isBookmarksPopoverPresented,
                    arrowEdge: .bottom
                ) {
                    BookmarksPopoverView(appState: appState)
                }

                Button {
                    appState.openSearchPalette()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Text(L10n.text("toolbar.search"))
                            .font(.system(size: 11.5, weight: .medium))
                        Text("⌘F")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.secondary.opacity(appState.isSearchPalettePresented ? 0.24 : 0.14))
                    )
                    .foregroundStyle(Color.primary)
                }
                .buttonStyle(.plain)
                .help(L10n.text("toolbar.search.help"))

                Button {
                    appState.toggleShowHidden()
                } label: {
                    HStack(spacing: 4) {
                        Text(".dotfiles")
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        Text("⌘.")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(appState.showHidden ? Color.white.opacity(0.85) : .secondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(appState.showHidden ? Color.accentColor : Color.secondary.opacity(0.14))
                    )
                    .foregroundStyle(appState.showHidden ? Color.white : Color.primary)
                }
                .buttonStyle(.plain)
                .help(L10n.text("toolbar.dotfiles.help"))
            }
        }
        .onChange(of: appState.isBookmarksPopoverPresented) { _, isPresented in
            if !isPresented {
                appState.bookmarksFeedbackMessage = nil
                appState.pane(appState.activePane).requestTableFocus()
            }
        }
        .onChange(of: appState.isQueuePopoverPresented) { _, isPresented in
            if !isPresented {
                appState.pane(appState.activePane).requestTableFocus()
            }
        }
        .onChange(of: appState.isSearchPalettePresented) { _, isPresented in
            if !isPresented {
                appState.pane(appState.activePane).requestTableFocus()
            }
        }
        .onChange(of: appState.isShortcutsSheetPresented) { _, isPresented in
            if !isPresented {
                appState.pane(appState.activePane).requestTableFocus()
            }
        }
        .sheet(isPresented: $appState.isSearchPalettePresented) {
            SearchPaletteView(appState: appState)
        }
        .sheet(isPresented: $appState.isShortcutsSheetPresented) {
            ShortcutsSheetView(appState: appState)
        }
        .sheet(item: $appState.newItemPrompt) { prompt in
            NewItemSheet(
                prompt: prompt,
                onConfirm: { name in
                    appState.confirmNewItem(name: name)
                },
                onCancel: {
                    appState.cancelNewItemPrompt()
                }
            )
        }
        .sheet(item: $appState.deletePrompt) { prompt in
            DeleteConfirmationSheet(
                prompt: prompt,
                onTrash: {
                    appState.confirmDelete(permanent: false)
                },
                onDeletePermanently: {
                    appState.confirmDelete(permanent: true)
                },
                onCancel: {
                    appState.cancelDeletePrompt()
                }
            )
        }
        .sheet(item: $appState.transferConflictPrompt) { prompt in
            ConflictResolutionSheet(
                prompt: prompt,
                onResolve: { resolution in
                    appState.confirmTransferWithResolution(resolution)
                },
                onCancel: {
                    appState.cancelTransferConflictPrompt()
                }
            )
        }
        .sheet(item: $appState.packArchivePrompt) { prompt in
            PackArchiveSheet(
                prompt: prompt,
                onConfirm: { name, useOpposite in
                    appState.confirmPackZip(archiveName: name, useOppositePane: useOpposite)
                },
                onCancel: {
                    appState.cancelPackArchivePrompt()
                }
            )
        }
        .sheet(item: $appState.unpackArchivePrompt) { prompt in
            UnpackArchiveSheet(
                prompt: prompt,
                onConfirm: { intoSubfolder in
                    appState.confirmUnpackArchive(intoSubfolder: intoSubfolder)
                },
                onCancel: {
                    appState.cancelUnpackArchivePrompt()
                }
            )
        }
    }

    private var queueToolbarButton: some View {
        let active = appState.activeOperationJobs
        let failedCount = appState.visibleOperationJobs.filter {
            if case .failed = $0.status { return true }
            return false
        }.count
        let dotColor: Color = !active.isEmpty ? .accentColor : (failedCount > 0 ? .red : .green)
        let label: String
        if let first = active.first {
            label = "\(first.kind.shortPillTitle) \(first.percentInt)%"
        } else if failedCount > 0 {
            label = L10n.format("toolbar.queue.errors", failedCount)
        } else {
            label = L10n.format("toolbar.queue.done", appState.visibleOperationJobs.count)
        }

        return Button {
            appState.toggleQueuePopover()
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 7, height: 7)
                Text(label)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .monospacedDigit()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.secondary.opacity(appState.isQueuePopoverPresented ? 0.24 : 0.14))
            )
            .foregroundStyle(Color.primary)
        }
        .buttonStyle(.plain)
        .help(L10n.text("toolbar.queue.help"))
        .popover(
            isPresented: $appState.isQueuePopoverPresented,
            arrowEdge: .bottom
        ) {
            QueuePopoverView(appState: appState)
        }
    }
}
