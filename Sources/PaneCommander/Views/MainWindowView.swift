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
            ToolbarItem(placement: .primaryAction) {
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
    }
}
