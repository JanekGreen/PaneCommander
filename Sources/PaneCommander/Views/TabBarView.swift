import SwiftUI

struct TabBarView: View {
    @Bindable var appState: AppState
    let side: PaneSide

    private var pane: PaneState {
        appState.pane(side)
    }

    private var isActivePane: Bool {
        appState.activePane == side
    }

    var body: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(pane.tabs.enumerated()), id: \.element.id) { index, tab in
                        tabChip(tab: tab, index: index, isSelected: index == pane.activeTabIndex)
                    }
                }
                .padding(.vertical, 3)
            }

            Button {
                appState.addTab(in: side)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L10n.text("tab.new.help"))
        }
        .padding(.horizontal, 6)
        .frame(height: 28)
        .background(Color(nsColor: .controlBackgroundColor).opacity(isActivePane ? 1.0 : 0.72))
        .contentShape(Rectangle())
        .onTapGesture {
            appState.setActivePane(side)
            pane.requestTableFocus()
        }
    }

    private func tabChip(tab: TabState, index: Int, isSelected: Bool) -> some View {
        HStack(spacing: 5) {
            Text(tab.displayTitle)
                .font(.system(size: 11.5, weight: isSelected ? .medium : .regular))
                .foregroundStyle(isSelected ? .primary : .secondary)
                .lineLimit(1)
                .frame(maxWidth: 130, alignment: .leading)

            if pane.tabs.count > 1 {
                Button {
                    appState.closeTab(in: side, at: index)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 14, height: 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L10n.text("tab.close.help"))
            }
        }
        .padding(.leading, 9)
        .padding(.trailing, pane.tabs.count > 1 ? 5 : 9)
        .frame(height: 22)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isSelected ? Color(nsColor: .textBackgroundColor) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(
                    isSelected ? Color.primary.opacity(0.14) : Color.clear,
                    lineWidth: 1
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            appState.selectTab(in: side, at: index)
        }
    }
}
