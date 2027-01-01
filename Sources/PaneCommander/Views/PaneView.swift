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

            // Compact path bar (will expand into editable BreadcrumbsBar in Phase 2)
            pathBar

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
                entries: tab.visibleEntries,
                markedURLs: tab.markedURLs,
                cursorIndex: tab.cursorIndex,
                sortDescriptor: tab.sortDescriptor,
                isActive: isActive,
                onSelectionChange: { newIndex in
                    tab.cursorIndex = newIndex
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
                onToggleMark: {
                    tab.toggleMarkAtCursorAndAdvance()
                },
                onSwitchPane: {
                    appState.switchActivePane()
                },
                onToggleHidden: {
                    appState.toggleShowHidden()
                },
                onBecomeActive: {
                    appState.setActivePane(side)
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            // Panel status bar
            statusBar
        }
        .background(Color(nsColor: isActive ? .textBackgroundColor : .underPageBackgroundColor))
        .contentShape(Rectangle())
    }

    private var pathBar: some View {
        HStack(spacing: 6) {
            Button {
                appState.setActivePane(side)
                tab.navigateToParent()
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.borderless)
            .disabled(FileSystemService.parentURL(of: tab.currentURL) == nil)
            .help("Katalog nadrzędny (Backspace)")

            Text(displayPath(for: tab.currentURL))
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(isActive ? .primary : .secondary)
                .lineLimit(1)
                .truncationMode(.head)

            Spacer(minLength: 8)

            if tab.isLoading {
                ProgressView()
                    .controlSize(.mini)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(Color(nsColor: .controlBackgroundColor).opacity(isActive ? 1.0 : 0.7))
        .onTapGesture {
            appState.setActivePane(side)
        }
    }

    private var statusBar: some View {
        HStack(spacing: 8) {
            if tab.markedCount > 0 {
                Text("Zazn.: \(tab.markedCount) (\(FileFormatters.formatSize(tab.markedTotalBytes, isDirectory: false, isParentLink: false)))")
                    .fontWeight(.semibold)
                    .foregroundStyle(.orange)
                Text("·")
                    .foregroundStyle(.tertiary)
            }

            Text("\(tab.totalItemCount) elem.")
                .foregroundStyle(.secondary)

            Spacer()

            Text("Wolne: \(FileFormatters.formatAvailableSpace(tab.volumeAvailableBytes))")
                .foregroundStyle(.secondary)
        }
        .font(.system(size: 11, design: .monospaced))
        .monospacedDigit()
        .padding(.horizontal, 10)
        .frame(height: 24)
        .background(Color(nsColor: .controlBackgroundColor).opacity(isActive ? 1.0 : 0.7))
    }

    private func displayPath(for url: URL) -> String {
        let path = url.standardizedFileURL.path
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        if path == home {
            return "~"
        }
        if path.hasPrefix(home + "/") {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }
}
