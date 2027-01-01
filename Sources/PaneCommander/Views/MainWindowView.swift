import SwiftUI

struct MainWindowView: View {
    @Bindable var appState: AppState

    var body: some View {
        HSplitView {
            PaneView(appState: appState, side: .left)
                .frame(minWidth: 340, maxWidth: .infinity, maxHeight: .infinity)

            PaneView(appState: appState, side: .right)
                .frame(minWidth: 340, maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 700, minHeight: 420)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    appState.toggleBookmarksPopover()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "star.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.orange)
                        Text("Ulubione")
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
                .help("Ulubione katalogi (⌘D)")
                .popover(
                    isPresented: $appState.isBookmarksPopoverPresented,
                    arrowEdge: .bottom
                ) {
                    BookmarksPopoverView(appState: appState)
                }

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
                .help("Pokaż lub ukryj pliki ukryte (⌘.)")
            }
        }
        .onChange(of: appState.isBookmarksPopoverPresented) { _, isPresented in
            if !isPresented {
                appState.bookmarksFeedbackMessage = nil
                appState.pane(appState.activePane).requestTableFocus()
            }
        }
    }
}
