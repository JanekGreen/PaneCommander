import AppKit
import SwiftUI

struct BreadcrumbsBar: View {
    @Bindable var appState: AppState
    let side: PaneSide

    private var pane: PaneState {
        appState.pane(side)
    }

    private var tab: TabState {
        pane.activeTab
    }

    private var isActivePane: Bool {
        appState.activePane == side
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                if pane.isEditingPath {
                    PathTextField(
                        initialText: pane.pathDraft,
                        onSubmit: { submitted in
                            appState.submitPathEdit(in: side, rawInput: submitted)
                        },
                        onCancel: {
                            appState.cancelEditingPath(in: side)
                        }
                    )
                    .padding(.horizontal, 7)
                    .frame(height: 22)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(Color(nsColor: .textBackgroundColor))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(
                                pane.pathValidationError != nil ? Color.orange : Color.accentColor,
                                lineWidth: 1.25
                            )
                    )
                } else {
                    breadcrumbDisplay
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background(Color(nsColor: .controlBackgroundColor).opacity(isActivePane ? 0.55 : 0.35))

            if pane.isEditingPath, let validationError = pane.pathValidationError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                    Text(validationError)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Text("Esc")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color.orange.opacity(0.10))
            }
        }
    }

    private var breadcrumbDisplay: some View {
        HStack(spacing: 4) {
            Button {
                appState.setActivePane(side)
                tab.navigateToParent()
                pane.requestTableFocus()
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 11, weight: .medium))
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.borderless)
            .disabled(!tab.isInsideArchive && !tab.hasActiveSearchQuery && FileSystemService.parentURL(of: tab.currentURL) == nil)
            .help(L10n.text("breadcrumbs.parent.help"))

            if let search = tab.searchResultsState, tab.hasActiveSearchQuery {
                searchBreadcrumbTrail(search)
            } else if let archiveLoc = tab.archiveLocation {
                archiveBreadcrumbTrail(archiveLoc)
            } else {
                diskBreadcrumbTrail
            }

            if tab.isLoading || (tab.searchResultsState?.isSearching == true) {
                ProgressView()
                    .controlSize(.mini)
                    .padding(.trailing, 2)
            }

            Button {
                appState.beginEditingPath(in: side)
            } label: {
                Image(systemName: "pencil")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L10n.text("breadcrumbs.edit.help"))
        }
    }

    @ViewBuilder
    private func searchBreadcrumbTrail(_ search: SearchResultsState) -> some View {
        let segments = PathResolver.segments(for: search.rootURL)
        let trimmedQuery = search.query.trimmingCharacters(in: .whitespacesAndNewlines)

        Text(L10n.text("search.results.badge"))
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .foregroundStyle(Color.accentColor)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color.accentColor.opacity(0.16))
            )

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(Array(segments.enumerated()), id: \.element.id) { index, segment in
                    if index > 1 {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 1)
                    }

                    Button {
                        appState.setActivePane(side)
                        tab.navigate(to: segment.url)
                        pane.requestTableFocus()
                    } label: {
                        Text(segment.title)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, segment.title == "/" ? 3 : 4)
                            .padding(.vertical, 2)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 1)

                Text("⌕ \(trimmedQuery)")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(isActivePane ? .primary : .secondary)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)

        Button {
            appState.cancelInlineSearch(in: side)
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L10n.text("search.inline.close.help"))
    }

    @ViewBuilder
    private func archiveBreadcrumbTrail(_ archiveLoc: ArchiveLocation) -> some View {
        let segments = PathResolver.archiveSegments(for: archiveLoc)
        let badgeColor = archiveAccentColor(for: archiveLoc.format)

        Text(archiveLoc.format.badgeLabel)
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .foregroundStyle(badgeColor)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(badgeColor.opacity(0.16))
            )

        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(Array(segments.enumerated()), id: \.element.id) { index, segment in
                        if index > 1 {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 1)
                        }

                        let isLast = index == segments.count - 1
                        Button {
                            appState.setActivePane(side)
                            if !isLast {
                                switch segment.target {
                                case .diskDirectory(let url):
                                    tab.navigate(to: url)
                                case .archive(let loc):
                                    tab.enterArchive(at: loc.archiveURL, innerPath: loc.innerPath)
                                }
                            }
                            pane.requestTableFocus()
                        } label: {
                            Text(segment.title)
                                .font(.system(size: 11.5, weight: (isLast || segment.isArchiveBoundary) ? .semibold : .regular))
                                .foregroundStyle(archiveSegmentColor(segment: segment, isLast: isLast, format: archiveLoc.format))
                                .padding(.horizontal, segment.title == "/" ? 3 : 4)
                                .padding(.vertical, 2)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(segment.id)
                    }
                }
            }
            .onChange(of: tab.archiveLocation) { _, newLoc in
                if let newLoc, let lastID = PathResolver.archiveSegments(for: newLoc).last?.id {
                    withAnimation(.easeOut(duration: 0.12)) {
                        proxy.scrollTo(lastID, anchor: .trailing)
                    }
                }
            }
            .onAppear {
                if let lastID = segments.last?.id {
                    proxy.scrollTo(lastID, anchor: .trailing)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func archiveSegmentColor(segment: ArchiveBreadcrumbSegment, isLast: Bool, format: ArchiveFormat) -> Color {
        if isLast {
            return isActivePane ? .primary : .secondary
        }
        return segment.isArchiveBoundary ? archiveAccentColor(for: format) : .secondary
    }

    private func archiveAccentColor(for format: ArchiveFormat) -> Color {
        switch format {
        case .zip: return .orange
        case .rar: return .purple
        case .sevenZip: return .teal
        case .tarGz: return .indigo
        }
    }

    private var diskBreadcrumbTrail: some View {
        let segments = PathResolver.segments(for: tab.currentURL)

        return ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(Array(segments.enumerated()), id: \.element.id) { index, segment in
                        if index > 1 {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 1)
                        }

                        let isLast = index == segments.count - 1
                        Button {
                            appState.setActivePane(side)
                            if !isLast {
                                tab.navigate(to: segment.url)
                            }
                            pane.requestTableFocus()
                        } label: {
                            Text(segment.title)
                                .font(.system(size: 11.5, weight: isLast ? .semibold : .regular))
                                .foregroundStyle(isLast ? (isActivePane ? .primary : .secondary) : .secondary)
                                .padding(.horizontal, segment.title == "/" ? 3 : 4)
                                .padding(.vertical, 2)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(segment.id)
                    }

                    Color.clear
                        .frame(width: 8, height: 20)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            appState.beginEditingPath(in: side)
                        }
                }
            }
            .onChange(of: tab.currentURL) { _, newURL in
                if let lastID = PathResolver.segments(for: newURL).last?.id {
                    withAnimation(.easeOut(duration: 0.12)) {
                        proxy.scrollTo(lastID, anchor: .trailing)
                    }
                }
            }
            .onAppear {
                if let lastID = segments.last?.id {
                    proxy.scrollTo(lastID, anchor: .trailing)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture {
            appState.beginEditingPath(in: side)
        }
    }
}

private struct PathTextField: NSViewRepresentable {
    let initialText: String
    let onSubmit: (String) -> Bool
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onSubmit: onSubmit, onCancel: onCancel)
    }

    func makeNSView(context: Context) -> FocusablePathTextField {
        let textField = FocusablePathTextField()
        textField.stringValue = initialText
        textField.isBordered = false
        textField.isBezeled = false
        textField.drawsBackground = false
        textField.focusRingType = .none
        textField.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        textField.lineBreakMode = .byTruncatingHead
        textField.cell?.usesSingleLineMode = true
        textField.cell?.isScrollable = true
        textField.delegate = context.coordinator
        textField.onCancel = { [weak coordinator = context.coordinator] in
            coordinator?.triggerCancel()
        }
        context.coordinator.textField = textField
        return textField
    }

    func updateNSView(_ textField: FocusablePathTextField, context: Context) {
        context.coordinator.onSubmit = onSubmit
        context.coordinator.onCancel = onCancel
        if context.coordinator.lastInitialText != initialText {
            context.coordinator.lastInitialText = initialText
            if textField.stringValue != initialText {
                textField.stringValue = initialText
            }
        }
        textField.focusAndSelectAllIfNeeded()
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var onSubmit: (String) -> Bool
        var onCancel: () -> Void
        var lastInitialText: String?
        weak var textField: FocusablePathTextField?

        private var isFinishing = false

        init(onSubmit: @escaping (String) -> Bool, onCancel: @escaping () -> Void) {
            self.onSubmit = onSubmit
            self.onCancel = onCancel
        }

        func triggerCancel() {
            guard !isFinishing else { return }
            isFinishing = true
            onCancel()
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                guard !isFinishing else { return true }
                isFinishing = true
                let succeeded = onSubmit(control.stringValue)
                if !succeeded {
                    isFinishing = false
                    DispatchQueue.main.async { [weak control] in
                        if let control, let window = control.window, window.firstResponder !== control.currentEditor() {
                            window.makeFirstResponder(control)
                        }
                    }
                }
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                triggerCancel()
                return true
            }
            return false
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            guard !isFinishing else { return }
            isFinishing = true
            onCancel()
        }
    }
}

private final class FocusablePathTextField: NSTextField {
    var onCancel: (() -> Void)?
    private var didFocusOnce = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        focusAndSelectAllIfNeeded()
    }

    func focusAndSelectAllIfNeeded() {
        guard !didFocusOnce, let window else { return }
        didFocusOnce = true
        DispatchQueue.main.async { [weak self, weak window] in
            guard let self, let window else { return }
            window.makeFirstResponder(self)
            self.currentEditor()?.selectAll(nil)
        }
    }
}
