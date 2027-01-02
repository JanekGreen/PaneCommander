import AppKit
import SwiftUI

struct ShortcutsSheetView: View {
    @Bindable var appState: AppState
    @State private var filterQuery: String = ""
    @State private var keyMonitor: Any?

    private let columns = [
        GridItem(.flexible(minimum: 260), spacing: 14, alignment: .top),
        GridItem(.flexible(minimum: 260), spacing: 14, alignment: .top)
    ]

    var body: some View {
        let sections = KeyboardShortcutCatalog.filteredSections(matching: filterQuery)
        let visibleCount = sections.reduce(0) { $0 + $1.items.count }

        VStack(spacing: 0) {
            // Header
            HStack(spacing: 10) {
                Image(systemName: "keyboard")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.accentColor)

                Text(L10n.text("shortcuts.title"))
                    .font(.system(size: 14, weight: .semibold))

                Spacer(minLength: 12)

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)

                    TextField(L10n.text("shortcuts.filter.placeholder"), text: $filterQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .frame(width: 210)

                    if !filterQuery.isEmpty {
                        Button {
                            filterQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.secondary.opacity(0.12))
                )

                Button {
                    appState.closeShortcutsSheet()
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
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider()

            // Body
            if sections.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 20))
                        .foregroundStyle(.tertiary)
                    Text(L10n.format("shortcuts.empty", filterQuery))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical) {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                        ForEach(sections) { section in
                            sectionCard(section)
                        }
                    }
                    .padding(16)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            Divider()

            // Footer
            HStack {
                Text(L10n.format("shortcuts.footer.count", visibleCount))
                    .font(.system(size: 11, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)

                Spacer()

                Text(L10n.text("shortcuts.footer.hint"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.65))
        }
        .frame(width: 720, height: 540)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            if keyMonitor == nil {
                keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                    let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
                    if mods.isEmpty && (event.keyCode == 122 || event.keyCode == 53) {
                        Task { @MainActor in
                            appState.closeShortcutsSheet()
                        }
                        return nil
                    }
                    return event
                }
            }
        }
        .onDisappear {
            if let monitor = keyMonitor {
                NSEvent.removeMonitor(monitor)
                keyMonitor = nil
            }
        }
        .onExitCommand {
            appState.closeShortcutsSheet()
        }
    }

    private func sectionCard(_ section: KeyboardShortcutSection) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(section.title.uppercased())
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .tracking(0.4)

            VStack(alignment: .leading, spacing: 6) {
                ForEach(section.items) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(item.keys)
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(Color.secondary.opacity(0.16))
                            )
                            .fixedSize(horizontal: true, vertical: false)

                        Text(item.description)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)

                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.7))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }
}
