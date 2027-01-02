import AppKit
@preconcurrency import QuickLookUI
import SwiftUI

struct FileTableView: NSViewRepresentable {
    let side: PaneSide
    let tabID: UUID
    let entries: [FileEntry]
    let entriesVersion: UInt64
    let markedURLs: Set<URL>
    let cursorIndex: Int
    let sortDescriptor: FileSortDescriptor
    let isActive: Bool
    let isEditingPath: Bool
    let isModalOpen: Bool
    let renamingURL: URL?
    let isSearchFieldFocused: Bool
    let isSearchBarVisible: Bool
    let searchRootURL: URL?
    let currentDirectoryURL: URL
    let isInsideArchive: Bool
    let focusRequestID: UInt64

    let onSelectionChange: (Int) -> Void
    let onSortChange: (FileSortDescriptor) -> Void
    let onActivateRow: () -> Void
    let onNavigateParent: () -> Void
    let onBackspace: () -> Void
    let onToggleMark: () -> Void
    let onSelectAll: () -> Void
    let onDeselectAll: () -> Void
    let onSwitchPane: () -> Void
    let onSyncOppositePane: () -> Void
    let onToggleHidden: () -> Void
    let onBecomeActive: () -> Void
    let onQuickFilterAppend: (String) -> Void
    let onQuickFilterClear: () -> Void
    let onNewTab: () -> Void
    let onCloseTab: () -> Void
    let onEditPath: () -> Void
    let onCycleTab: (Bool) -> Void
    let onToggleBookmarks: () -> Void
    let onAddBookmark: () -> Void
    let onCopy: () -> Void
    let onMove: () -> Void
    let onBeginRename: () -> Void
    let onCommitRename: (URL, String) -> Void
    let onCancelRename: () -> Void
    let onNewFolder: () -> Void
    let onNewFile: () -> Void
    let onDelete: (Bool) -> Void
    let onQuickLook: () -> Void
    let onOpenTerminal: () -> Void
    let onOpenSearch: () -> Void
    let onBeginInlineSearch: () -> Void
    let onRevealInFolder: () -> Void
    let onPackZip: () -> Void
    let onUnpackArchive: () -> Void
    let onToggleShortcuts: () -> Void
    let onDropTransfer: ([URL], URL, FileOperationKind, PaneSide?) -> Bool
    let onExternalDragEnded: (NSDragOperation) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor

        let tableView = CommanderTableView()
        tableView.style = .fullWidth
        tableView.rowHeight = 24
        tableView.intercellSpacing = NSSize(width: 6, height: 0)
        tableView.usesAlternatingRowBackgroundColors = false
        tableView.allowsMultipleSelection = false
        tableView.allowsEmptySelection = true
        tableView.allowsColumnReordering = false
        tableView.allowsColumnResizing = true
        tableView.allowsColumnSelection = false
        tableView.focusRingType = .none
        tableView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        tableView.gridStyleMask = []
        tableView.backgroundColor = isActive
            ? .textBackgroundColor
            : .underPageBackgroundColor

        Self.configureColumns(for: tableView)

        tableView.delegate = context.coordinator
        tableView.dataSource = context.coordinator
        tableView.target = context.coordinator
        tableView.doubleAction = #selector(Coordinator.handleDoubleClick(_:))
        tableView.registerForDraggedTypes([.fileURL])
        tableView.setDraggingSourceOperationMask([.copy, .move], forLocal: true)
        tableView.setDraggingSourceOperationMask([.copy, .move], forLocal: false)
        tableView.draggingDestinationFeedbackStyle = .regular

        let coordinator = context.coordinator
        tableView.paneSide = side
        tableView.isPaneActive = isActive
        tableView.isSearchBarVisible = isSearchBarVisible
        tableView.shouldFocusOnAttach = isActive && !isEditingPath && !isModalOpen && renamingURL == nil && !isSearchFieldFocused
        tableView.onSwitchPane = { [weak coordinator] in coordinator?.parent.onSwitchPane() }
        tableView.onSyncOppositePane = { [weak coordinator] in coordinator?.parent.onSyncOppositePane() }
        tableView.onActivateRow = { [weak coordinator] in coordinator?.parent.onActivateRow() }
        tableView.onNavigateParent = { [weak coordinator] in coordinator?.parent.onNavigateParent() }
        tableView.onBackspace = { [weak coordinator] in coordinator?.parent.onBackspace() }
        tableView.onToggleMark = { [weak coordinator] in coordinator?.parent.onToggleMark() }
        tableView.onSelectAll = { [weak coordinator] in coordinator?.parent.onSelectAll() }
        tableView.onDeselectAll = { [weak coordinator] in coordinator?.parent.onDeselectAll() }
        tableView.onToggleHidden = { [weak coordinator] in coordinator?.parent.onToggleHidden() }
        tableView.onBecomeActive = { [weak coordinator] in coordinator?.parent.onBecomeActive() }
        tableView.onQuickFilterAppend = { [weak coordinator] text in coordinator?.parent.onQuickFilterAppend(text) }
        tableView.onQuickFilterClear = { [weak coordinator] in coordinator?.parent.onQuickFilterClear() }
        tableView.onNewTab = { [weak coordinator] in coordinator?.parent.onNewTab() }
        tableView.onCloseTab = { [weak coordinator] in coordinator?.parent.onCloseTab() }
        tableView.onEditPath = { [weak coordinator] in coordinator?.parent.onEditPath() }
        tableView.onCycleTab = { [weak coordinator] forward in coordinator?.parent.onCycleTab(forward) }
        tableView.onToggleBookmarks = { [weak coordinator] in coordinator?.parent.onToggleBookmarks() }
        tableView.onAddBookmark = { [weak coordinator] in coordinator?.parent.onAddBookmark() }
        tableView.onCopy = { [weak coordinator] in coordinator?.parent.onCopy() }
        tableView.onMove = { [weak coordinator] in coordinator?.parent.onMove() }
        tableView.onBeginRename = { [weak coordinator] in coordinator?.parent.onBeginRename() }
        tableView.onNewFolder = { [weak coordinator] in coordinator?.parent.onNewFolder() }
        tableView.onNewFile = { [weak coordinator] in coordinator?.parent.onNewFile() }
        tableView.onDelete = { [weak coordinator] permanent in coordinator?.parent.onDelete(permanent) }
        tableView.onQuickLook = { [weak coordinator] in coordinator?.parent.onQuickLook() }
        tableView.onOpenTerminal = { [weak coordinator] in coordinator?.parent.onOpenTerminal() }
        tableView.onOpenSearch = { [weak coordinator] in coordinator?.parent.onOpenSearch() }
        tableView.onBeginInlineSearch = { [weak coordinator] in coordinator?.parent.onBeginInlineSearch() }
        tableView.onRevealInFolder = { [weak coordinator] in coordinator?.parent.onRevealInFolder() }
        tableView.onPackZip = { [weak coordinator] in coordinator?.parent.onPackZip() }
        tableView.onUnpackArchive = { [weak coordinator] in coordinator?.parent.onUnpackArchive() }
        tableView.onToggleShortcuts = { [weak coordinator] in coordinator?.parent.onToggleShortcuts() }

        coordinator.tableView = tableView
        coordinator.sync(with: self, forceReload: true)

        scrollView.documentView = tableView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.sync(with: self, forceReload: false)
    }

    private static func configureColumns(for tableView: NSTableView) {
        let specs: [(SortColumn, CGFloat, CGFloat)] = [
            (.name, 160, 260),
            (.ext, 44, 56),
            (.size, 66, 84),
            (.created, 108, 126),
            (.modified, 108, 126)
        ]

        for (column, minWidth, width) in specs {
            let tableColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(column.rawValue))
            tableColumn.title = column.title
            tableColumn.minWidth = minWidth
            tableColumn.width = width
            tableColumn.maxWidth = column == .name ? 2000 : 280
            tableColumn.resizingMask = column == .name ? [.autoresizingMask, .userResizingMask] : [.userResizingMask]
            tableColumn.headerCell.alignment = column.isRightAligned ? .right : .left
            tableColumn.sortDescriptorPrototype = NSSortDescriptor(key: column.rawValue, ascending: true)
            tableView.addTableColumn(tableColumn)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
        var parent: FileTableView
        weak var tableView: CommanderTableView?

        private var lastTabID: UUID?
        private var lastEntries: [FileEntry] = []
        private var lastEntriesVersion: UInt64 = 0
        private var lastMarkedURLs: Set<URL> = []
        private var lastSortDescriptor: FileSortDescriptor?
        private var lastIsActive: Bool?
        private var lastIsEditingPath: Bool = false
        private var lastIsModalOpen: Bool = false
        private var lastRenamingURL: URL?
        private var lastIsSearchFieldFocused: Bool = false
        private var lastSearchRootURL: URL?
        private var savedNormalNameColumnWidth: CGFloat?
        private var lastFocusRequestID: UInt64 = 0
        private var lastCursorIndex: Int = -1
        private var isProgrammaticUpdate = false
        private var isFinishingRename = false
        private weak var activeRenameCell: CommanderNameCellView?
        nonisolated(unsafe) private var windowObservers: [NSObjectProtocol] = []
        private weak var observedWindow: NSWindow?

        init(parent: FileTableView) {
            self.parent = parent
            super.init()
        }

        deinit {
            for observer in windowObservers {
                NotificationCenter.default.removeObserver(observer)
            }
        }

        func attachWindowObserversIfNeeded(for window: NSWindow?) {
            guard observedWindow !== window else { return }
            for observer in windowObservers {
                NotificationCenter.default.removeObserver(observer)
            }
            windowObservers.removeAll()
            observedWindow = window

            guard let window else { return }
            let center = NotificationCenter.default
            let become = center.addObserver(
                forName: NSWindow.didBecomeKeyNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.refreshVisibleRowStyles()
                }
            }
            let resign = center.addObserver(
                forName: NSWindow.didResignKeyNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.refreshVisibleRowStyles()
                }
            }
            windowObservers = [become, resign]
        }

        func sync(with state: FileTableView, forceReload: Bool) {
            guard let tableView else { return }
            attachWindowObserversIfNeeded(for: tableView.window)
            tableView.paneSide = state.side
            tableView.isPaneActive = state.isActive
            tableView.isSearchBarVisible = state.isSearchBarVisible
            tableView.shouldFocusOnAttach = state.isActive && !state.isEditingPath && !state.isModalOpen && state.renamingURL == nil && !state.isSearchFieldFocused

            isProgrammaticUpdate = true
            defer { isProgrammaticUpdate = false }

            let tabChanged = lastTabID != state.tabID
            if tabChanged {
                lastTabID = state.tabID
            }

            let effectiveForceReload = forceReload || tabChanged

            let sortChanged = lastSortDescriptor != state.sortDescriptor
            if effectiveForceReload || sortChanged {
                let nsSort = NSSortDescriptor(
                    key: state.sortDescriptor.column.rawValue,
                    ascending: state.sortDescriptor.direction == .ascending
                )
                tableView.sortDescriptors = [nsSort]
                lastSortDescriptor = state.sortDescriptor
            }

            let searchLayoutChanged = updateColumnLayoutIfNeeded(
                for: tableView,
                searchRootURL: state.searchRootURL,
                force: effectiveForceReload
            )
            let entriesChanged = effectiveForceReload || searchLayoutChanged || lastEntriesVersion != state.entriesVersion
            let marksChanged = lastMarkedURLs != state.markedURLs
            let activeChanged = lastIsActive != state.isActive
            let wasEditingPath = lastIsEditingPath && !state.isEditingPath
            let wasModalOpen = lastIsModalOpen && !state.isModalOpen
            let wasRenaming = lastRenamingURL != nil && state.renamingURL == nil
            let wasSearchFieldFocused = lastIsSearchFieldFocused && !state.isSearchFieldFocused
            let renameStarted = lastRenamingURL != state.renamingURL && state.renamingURL != nil
            let focusRequestChanged = lastFocusRequestID != state.focusRequestID

            lastIsEditingPath = state.isEditingPath
            lastIsModalOpen = state.isModalOpen
            lastIsSearchFieldFocused = state.isSearchFieldFocused
            lastFocusRequestID = state.focusRequestID

            if entriesChanged {
                lastEntriesVersion = state.entriesVersion
                lastEntries = state.entries
                lastMarkedURLs = state.markedURLs
                tableView.reloadData()
            } else if marksChanged {
                let oldMarks = lastMarkedURLs
                let newMarks = state.markedURLs
                lastMarkedURLs = newMarks
                let visibleRange = tableView.rows(in: tableView.visibleRect)
                if visibleRange.length > 0 {
                    let endRow = min(lastEntries.count, visibleRange.location + visibleRange.length)
                    for row in visibleRange.location..<endRow {
                        let entry = lastEntries[row]
                        guard !entry.isParentLink else { continue }
                        let wasMarked = oldMarks.contains(entry.url)
                        let nowMarked = newMarks.contains(entry.url)
                        if wasMarked != nowMarked,
                           let rowView = tableView.rowView(atRow: row, makeIfNecessary: false) as? CommanderRowView {
                            rowView.isMarked = nowMarked
                            rowView.refreshStyles()
                        }
                    }
                }
            }

            if activeChanged {
                lastIsActive = state.isActive
                tableView.backgroundColor = state.isActive
                    ? .textBackgroundColor
                    : .underPageBackgroundColor
                refreshVisibleRowStyles()
            }

            if wasRenaming {
                activeRenameCell?.endEditing()
                activeRenameCell = nil
                lastRenamingURL = nil
            }

            if renameStarted, let targetURL = state.renamingURL?.standardizedFileURL {
                lastRenamingURL = targetURL
                if let row = lastEntries.firstIndex(where: { !$0.isParentLink && $0.url.standardizedFileURL == targetURL }) {
                    tableView.scrollRowToVisible(row)
                    let entry = lastEntries[row]
                    DispatchQueue.main.async { [weak self, weak tableView] in
                        guard let self, let tableView, self.parent.renamingURL?.standardizedFileURL == targetURL else { return }
                        if let cell = tableView.view(atColumn: 0, row: row, makeIfNecessary: false) as? CommanderNameCellView {
                            self.isFinishingRename = false
                            self.activeRenameCell = cell
                            let selectStemOnly = !entry.isDirectory && !entry.isHidden
                            cell.beginEditing(initialText: entry.name, delegate: self, selectStemOnly: selectStemOnly)
                        }
                    }
                } else {
                    lastRenamingURL = nil
                    DispatchQueue.main.async { [weak self] in
                        self?.parent.onCancelRename()
                    }
                }
            }

            if state.isActive && !state.isEditingPath && !state.isModalOpen && state.renamingURL == nil && !state.isSearchFieldFocused
                && (activeChanged || wasEditingPath || wasModalOpen || wasRenaming || wasSearchFieldFocused || focusRequestChanged) {
                if let window = tableView.window, window.firstResponder !== tableView {
                    DispatchQueue.main.async { [weak self, weak tableView, weak window] in
                        guard let self, let tableView, let window else { return }
                        if self.parent.isActive, !self.parent.isEditingPath, !self.parent.isModalOpen,
                           self.parent.renamingURL == nil, !self.parent.isSearchFieldFocused, window.firstResponder !== tableView {
                            window.makeFirstResponder(tableView)
                        }
                    }
                }
            }

            let targetRow = state.entries.isEmpty
                ? -1
                : max(0, min(state.cursorIndex, state.entries.count - 1))

            if targetRow >= 0 {
                if tableView.selectedRow != targetRow {
                    tableView.selectRowIndexes(IndexSet(integer: targetRow), byExtendingSelection: false)
                }
                if entriesChanged || lastCursorIndex != targetRow {
                    tableView.scrollRowToVisible(targetRow)
                }
            } else if tableView.selectedRow != -1 {
                tableView.deselectAll(nil)
            }
            lastCursorIndex = targetRow
        }

        private func updateColumnLayoutIfNeeded(
            for tableView: NSTableView,
            searchRootURL: URL?,
            force: Bool
        ) -> Bool {
            let rootChanged = lastSearchRootURL != searchRootURL
            let modeChanged = (lastSearchRootURL != nil) != (searchRootURL != nil)
            lastSearchRootURL = searchRootURL

            if modeChanged || force {
                let isSearchMode = searchRootURL != nil
                for column in tableView.tableColumns {
                    guard let sortCol = SortColumn(rawValue: column.identifier.rawValue) else { continue }
                    if sortCol == .name {
                        if isSearchMode {
                            if savedNormalNameColumnWidth == nil {
                                savedNormalNameColumnWidth = column.width
                            }
                            column.title = L10n.text("column.path")
                            column.maxWidth = 10_000
                        } else {
                            column.title = SortColumn.name.title
                            column.maxWidth = 2000
                            if let saved = savedNormalNameColumnWidth {
                                column.width = saved
                                savedNormalNameColumnWidth = nil
                            }
                        }
                    } else {
                        column.isHidden = isSearchMode
                    }
                }
                if isSearchMode {
                    tableView.sizeLastColumnToFit()
                }
            }

            return rootChanged
        }

        private func refreshVisibleRowStyles() {
            guard let tableView else { return }
            let visibleRows = tableView.rows(in: tableView.visibleRect)
            guard visibleRows.length > 0 else { return }
            let endRow = visibleRows.location + visibleRows.length
            for row in visibleRows.location..<endRow {
                guard let rowView = tableView.rowView(atRow: row, makeIfNecessary: false) as? CommanderRowView else {
                    continue
                }
                rowView.isPaneActive = parent.isActive
                rowView.refreshStyles()
            }
        }

        @objc func handleDoubleClick(_ sender: NSTableView) {
            let clickedRow = sender.clickedRow
            guard clickedRow >= 0, clickedRow < lastEntries.count else {
                return
            }
            parent.onBecomeActive()
            if sender.selectedRow != clickedRow {
                isProgrammaticUpdate = true
                sender.selectRowIndexes(IndexSet(integer: clickedRow), byExtendingSelection: false)
                isProgrammaticUpdate = false
            }
            lastCursorIndex = clickedRow
            parent.onSelectionChange(clickedRow)
            parent.onActivateRow()
        }

        // MARK: - NSTableViewDataSource

        func numberOfRows(in tableView: NSTableView) -> Int {
            lastEntries.count
        }

        // MARK: - Drag & Drop (NSTableViewDataSource)

        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
            guard !parent.isInsideArchive, row >= 0, row < lastEntries.count else {
                return nil
            }
            let entry = lastEntries[row]
            guard !entry.isParentLink else {
                return nil
            }
            return entry.url.standardizedFileURL as NSURL
        }

        func tableView(
            _ tableView: NSTableView,
            draggingSession session: NSDraggingSession,
            willBeginAt screenPoint: NSPoint,
            forRowIndexes rowIndexes: IndexSet
        ) {
            guard rowIndexes.count == 1,
                  let row = rowIndexes.first,
                  row >= 0, row < lastEntries.count else {
                return
            }
            let primaryURL = lastEntries[row].url.standardizedFileURL
            guard lastMarkedURLs.contains(primaryURL), lastMarkedURLs.count > 1 else {
                return
            }
            var extraURLs: [NSURL] = []
            var seen: Set<URL> = [primaryURL]
            for entry in lastEntries where !entry.isParentLink {
                let url = entry.url.standardizedFileURL
                if lastMarkedURLs.contains(url), seen.insert(url).inserted {
                    extraURLs.append(url as NSURL)
                }
            }
            if !extraURLs.isEmpty {
                session.draggingPasteboard.writeObjects(extraURLs)
            }
        }

        func tableView(
            _ tableView: NSTableView,
            draggingSession session: NSDraggingSession,
            endedAt screenPoint: NSPoint,
            operation: NSDragOperation
        ) {
            if operation == .move || operation == .delete {
                parent.onExternalDragEnded(operation)
            }
        }

        func tableView(
            _ tableView: NSTableView,
            validateDrop info: any NSDraggingInfo,
            proposedRow row: Int,
            proposedDropOperation dropOperation: NSTableView.DropOperation
        ) -> NSDragOperation {
            guard !parent.isInsideArchive, parent.searchRootURL == nil else {
                return []
            }
            let urls = extractFileURLs(from: info.draggingPasteboard)
            guard !urls.isEmpty else {
                return []
            }
            let destinationDir = resolvedDropTarget(for: tableView, row: row, dropOperation: dropOperation)
            let mods = NSEvent.modifierFlags
            let sourceMask = info.draggingSourceOperationMask
            guard let kind = DragDropPolicy.resolveOperation(
                sourceURLs: urls,
                destinationDirectory: destinationDir,
                optionPressed: mods.contains(.option),
                commandPressed: mods.contains(.command),
                allowsCopy: sourceMask.contains(.copy),
                allowsMove: sourceMask.contains(.move)
            ) else {
                return []
            }
            return kind == .copy ? .copy : .move
        }

        func tableView(
            _ tableView: NSTableView,
            acceptDrop info: any NSDraggingInfo,
            row: Int,
            dropOperation: NSTableView.DropOperation
        ) -> Bool {
            guard !parent.isInsideArchive, parent.searchRootURL == nil else {
                return false
            }
            let urls = extractFileURLs(from: info.draggingPasteboard)
            guard !urls.isEmpty else {
                return false
            }
            let destinationDir = resolvedDropTarget(for: tableView, row: row, dropOperation: dropOperation)
            let mods = NSEvent.modifierFlags
            let sourceMask = info.draggingSourceOperationMask
            guard let kind = DragDropPolicy.resolveOperation(
                sourceURLs: urls,
                destinationDirectory: destinationDir,
                optionPressed: mods.contains(.option),
                commandPressed: mods.contains(.command),
                allowsCopy: sourceMask.contains(.copy),
                allowsMove: sourceMask.contains(.move)
            ) else {
                return false
            }
            let sourceSide = (info.draggingSource as? CommanderTableView)?.paneSide
            return parent.onDropTransfer(urls, destinationDir, kind, sourceSide)
        }

        private func extractFileURLs(from pasteboard: NSPasteboard) -> [URL] {
            guard let objects = pasteboard.readObjects(
                forClasses: [NSURL.self],
                options: [.urlReadingFileURLsOnly: true]
            ) as? [URL] else {
                return []
            }
            var seen: Set<URL> = []
            var unique: [URL] = []
            for raw in objects {
                let standardized = raw.standardizedFileURL
                if seen.insert(standardized).inserted {
                    unique.append(standardized)
                }
            }
            return unique
        }

        private func resolvedDropTarget(
            for tableView: NSTableView,
            row: Int,
            dropOperation: NSTableView.DropOperation
        ) -> URL {
            if dropOperation == .on,
               row >= 0,
               row < lastEntries.count {
                let entry = lastEntries[row]
                if !entry.isParentLink && entry.isDirectory && !entry.isArchive {
                    return entry.url.standardizedFileURL
                }
            }
            tableView.setDropRow(-1, dropOperation: .on)
            return parent.currentDirectoryURL.standardizedFileURL
        }

        func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
            guard !isProgrammaticUpdate else { return }
            guard let first = tableView.sortDescriptors.first,
                  let key = first.key,
                  let column = SortColumn(rawValue: key) else {
                return
            }
            let newDescriptor = FileSortDescriptor(
                column: column,
                direction: first.ascending ? .ascending : .descending
            )
            lastSortDescriptor = newDescriptor
            parent.onBecomeActive()
            parent.onSortChange(newDescriptor)
        }

        // MARK: - NSTableViewDelegate

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            let entry = lastEntries[row]
            let isMarked = !entry.isParentLink && lastMarkedURLs.contains(entry.url)
            let rowView: CommanderRowView
            if let existing = tableView.makeView(withIdentifier: CommanderRowView.identifier, owner: self) as? CommanderRowView {
                rowView = existing
            } else {
                rowView = CommanderRowView()
                rowView.identifier = CommanderRowView.identifier
            }
            rowView.isMarked = isMarked
            rowView.isPaneActive = parent.isActive
            rowView.isHiddenEntry = entry.isHidden
            rowView.isParentLink = entry.isParentLink
            return rowView
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard let tableColumn,
                  let column = SortColumn(rawValue: tableColumn.identifier.rawValue),
                  row >= 0, row < lastEntries.count else {
                return nil
            }

            let entry = lastEntries[row]
            let isMarked = !entry.isParentLink && lastMarkedURLs.contains(entry.url)
            let isSelected = tableView.isRowSelected(row)
            let isEmphasized = parent.isActive && (tableView.window?.isKeyWindow ?? true)
            let isSelectedAndEmphasized = isSelected && isEmphasized

            switch column {
            case .name:
                let cell: CommanderNameCellView
                if let reused = tableView.makeView(withIdentifier: CommanderNameCellView.identifier, owner: self) as? CommanderNameCellView {
                    cell = reused
                } else {
                    cell = CommanderNameCellView()
                    cell.identifier = CommanderNameCellView.identifier
                }
                let title: String
                let dirPrefixUTF16Length: Int
                if let rootURL = parent.searchRootURL, !entry.isParentLink {
                    let relPath = SpotlightSearchSession.relativeItemPath(of: entry.url, relativeTo: rootURL)
                    title = relPath
                    if let lastSlash = relPath.lastIndex(of: "/") {
                        dirPrefixUTF16Length = NSRange(relPath.startIndex...lastSlash, in: relPath).length
                    } else {
                        dirPrefixUTF16Length = 0
                    }
                } else {
                    title = entry.name
                    dirPrefixUTF16Length = 0
                }
                let cellToolTip: String?
                if entry.isParentLink {
                    cellToolTip = nil
                } else if parent.searchRootURL != nil {
                    cellToolTip = entry.url.standardizedFileURL.path
                } else {
                    cellToolTip = entry.name
                }
                cell.configure(
                    title: title,
                    directoryPrefixUTF16Length: dirPrefixUTF16Length,
                    toolTip: cellToolTip,
                    icon: IconProvider.shared.icon(for: entry),
                    isSelectedAndEmphasized: isSelectedAndEmphasized,
                    isMarked: isMarked,
                    isHidden: entry.isHidden,
                    isParentLink: entry.isParentLink
                )
                return cell

            case .ext, .size, .created, .modified:
                let cell: CommanderTextCellView
                let identifier = column.isRightAligned
                    ? CommanderTextCellView.rightIdentifier
                    : CommanderTextCellView.leftIdentifier
                if let reused = tableView.makeView(withIdentifier: identifier, owner: self) as? CommanderTextCellView {
                    cell = reused
                } else {
                    cell = CommanderTextCellView(alignment: column.isRightAligned ? .right : .left)
                    cell.identifier = identifier
                }
                let text: String
                switch column {
                case .ext:
                    text = entry.isParentLink ? "" : entry.ext
                case .size:
                    text = FileFormatters.formatSize(
                        entry.size,
                        isDirectory: entry.isDirectory,
                        isParentLink: entry.isParentLink
                    )
                case .created:
                    text = FileFormatters.formatDate(entry.createdAt)
                case .modified:
                    text = FileFormatters.formatDate(entry.modifiedAt)
                case .name:
                    text = entry.name
                }
                cell.configure(
                    text: text,
                    isSelectedAndEmphasized: isSelectedAndEmphasized,
                    isMarked: isMarked,
                    isHidden: entry.isHidden,
                    isParentLink: entry.isParentLink
                )
                return cell
            }
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !isProgrammaticUpdate, let tableView else { return }
            let selected = tableView.selectedRow
            guard selected >= 0, selected < lastEntries.count else { return }
            lastCursorIndex = selected
            parent.onBecomeActive()
            parent.onSelectionChange(selected)
        }

        // MARK: - Inline Rename (NSTextFieldDelegate)

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard let targetURL = lastRenamingURL else { return false }
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                guard !isFinishingRename else { return true }
                isFinishingRename = true
                let newName = control.stringValue
                activeRenameCell?.endEditing()
                activeRenameCell = nil
                lastRenamingURL = nil
                parent.onCommitRename(targetURL, newName)
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                guard !isFinishingRename else { return true }
                isFinishingRename = true
                activeRenameCell?.endEditing()
                activeRenameCell = nil
                lastRenamingURL = nil
                parent.onCancelRename()
                return true
            }
            return false
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            guard !isFinishingRename, lastRenamingURL != nil else { return }
            isFinishingRename = true
            activeRenameCell?.endEditing()
            activeRenameCell = nil
            lastRenamingURL = nil
            parent.onCancelRename()
        }
    }
}

// MARK: - Custom NSTableView

final class CommanderTableView: NSTableView {
    var paneSide: PaneSide = .left
    var isPaneActive = false
    var isSearchBarVisible = false
    var shouldFocusOnAttach = false
    private var didAttemptInitialFocus = false

    var onSwitchPane: (() -> Void)?
    var onSyncOppositePane: (() -> Void)?
    var onActivateRow: (() -> Void)?
    var onNavigateParent: (() -> Void)?
    var onBackspace: (() -> Void)?
    var onToggleMark: (() -> Void)?
    var onSelectAll: (() -> Void)?
    var onDeselectAll: (() -> Void)?
    var onToggleHidden: (() -> Void)?
    var onBecomeActive: (() -> Void)?
    var onQuickFilterAppend: ((String) -> Void)?
    var onQuickFilterClear: (() -> Void)?
    var onNewTab: (() -> Void)?
    var onCloseTab: (() -> Void)?
    var onEditPath: (() -> Void)?
    var onCycleTab: ((Bool) -> Void)?
    var onToggleBookmarks: (() -> Void)?
    var onAddBookmark: (() -> Void)?
    var onCopy: (() -> Void)?
    var onMove: (() -> Void)?
    var onBeginRename: (() -> Void)?
    var onNewFolder: (() -> Void)?
    var onNewFile: (() -> Void)?
    var onDelete: ((Bool) -> Void)?
    var onQuickLook: (() -> Void)?
    var onOpenTerminal: (() -> Void)?
    var onOpenSearch: (() -> Void)?
    var onBeginInlineSearch: (() -> Void)?
    var onRevealInFolder: (() -> Void)?
    var onPackZip: (() -> Void)?
    var onUnpackArchive: (() -> Void)?
    var onToggleShortcuts: (() -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window, shouldFocusOnAttach, !didAttemptInitialFocus else { return }
        didAttemptInitialFocus = true
        DispatchQueue.main.async { [weak self, weak window] in
            guard let self, let window else { return }
            if self.shouldFocusOnAttach, window.firstResponder !== self {
                window.makeFirstResponder(self)
            }
        }
    }

    override func mouseDown(with event: NSEvent) {
        onBecomeActive?()
        super.mouseDown(with: event)
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted {
            onBecomeActive?()
        }
        return accepted
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(selectAll(_:)) {
            return numberOfRows > 0
        }
        return super.validateUserInterfaceItem(item)
    }

    override func selectAll(_ sender: Any?) {
        onSelectAll?()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isPaneActive else {
            return false
        }

        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let key = event.charactersIgnoringModifiers?.lowercased()

        if mods == .command {
            if (event.keyCode == 36 || event.keyCode == 76) && window?.firstResponder === self {
                onRevealInFolder?()
                return true
            }
            switch key {
            case "a":
                if window?.firstResponder === self {
                    onSelectAll?()
                    return true
                }
            case ".":
                onToggleHidden?()
                return true
            case "t":
                onNewTab?()
                return true
            case "w":
                onCloseTab?()
                return true
            case "l":
                onEditPath?()
                return true
            case "d":
                onToggleBookmarks?()
                return true
            case "f":
                onOpenSearch?()
                return true
            case "=":
                onSyncOppositePane?()
                return true
            default:
                break
            }
        } else if mods == [.command, .shift] {
            if key == "a", window?.firstResponder === self {
                onDeselectAll?()
                return true
            }
            if key == "d" {
                onAddBookmark?()
                return true
            }
            if key == "}" || key == "]" {
                onCycleTab?(true)
                return true
            }
            if key == "{" || key == "[" {
                onCycleTab?(false)
                return true
            }
        }

        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])

        switch event.keyCode {
        case 48: // Tab
            if mods == .control {
                onCycleTab?(true)
                return
            }
            if mods == [.control, .shift] {
                onCycleTab?(false)
                return
            }
            if mods.isEmpty || mods == .shift {
                onSwitchPane?()
                return
            }
        case 36, 76: // Return / Enter
            if mods.isEmpty {
                onActivateRow?()
                return
            }
            if mods == .command {
                onRevealInFolder?()
                return
            }
        case 125: // Down Arrow
            if mods == .command {
                onActivateRow?()
                return
            }
            super.keyDown(with: event)
            return
        case 126: // Up Arrow
            if mods == .command {
                onNavigateParent?()
                return
            }
            super.keyDown(with: event)
            return
        case 51: // Backspace / Delete
            if mods.isEmpty {
                onBackspace?()
                return
            }
        case 53: // Escape
            if mods.isEmpty {
                onQuickFilterClear?()
                return
            }
        case 49: // Space
            if mods.isEmpty {
                onToggleMark?()
                return
            }
        case 96: // F5
            if mods.isEmpty {
                onCopy?()
                return
            }
            if mods == .option {
                onPackZip?()
                return
            }
        case 101: // F9
            if mods == .option {
                onUnpackArchive?()
                return
            }
        case 122: // F1
            if mods.isEmpty {
                onToggleShortcuts?()
                return
            }
        case 99: // F3
            if mods.isEmpty {
                onQuickLook?()
                return
            }
        case 111: // F12
            if mods.isEmpty {
                onOpenTerminal?()
                return
            }
        case 97: // F6
            if mods.isEmpty {
                onMove?()
                return
            }
            if mods == .shift {
                onBeginRename?()
                return
            }
        case 98: // F7
            if mods.isEmpty {
                onNewFolder?()
                return
            }
            if mods == .shift {
                onNewFile?()
                return
            }
            if mods == .option {
                onBeginInlineSearch?()
                return
            }
        case 100: // F8
            if mods.isEmpty {
                onDelete?(false)
                return
            }
            if mods == .shift {
                onDelete?(true)
                return
            }
        case 115: // Home
            if mods.isEmpty, numberOfRows > 0 {
                selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
                scrollRowToVisible(0)
                return
            }
        case 119: // End
            if mods.isEmpty, numberOfRows > 0 {
                let last = numberOfRows - 1
                selectRowIndexes(IndexSet(integer: last), byExtendingSelection: false)
                scrollRowToVisible(last)
                return
            }
        case 116, 117, 121, 123, 124: // PageUp, ForwardDelete, PageDown, Left, Right
            super.keyDown(with: event)
            return
        default:
            break
        }

        if !isSearchBarVisible,
           mods.isEmpty || mods == .shift,
           let characters = event.characters,
           Self.isPrintableQuickFilterInput(characters) {
            onQuickFilterAppend?(characters)
            return
        }

        super.keyDown(with: event)
    }

    private static func isPrintableQuickFilterInput(_ string: String) -> Bool {
        guard !string.isEmpty else { return false }
        return string.unicodeScalars.allSatisfy { scalar in
            scalar.value >= 0x20
                && scalar.value != 0x7F
                && !(0xF700...0xF8FF).contains(scalar.value)
        }
    }

    // MARK: - QLPreviewPanel Control

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        true
    }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        guard let panel else { return }
        MainActor.assumeIsolated {
            QuickLookController.shared.attach(to: panel)
        }
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        guard let panel else { return }
        MainActor.assumeIsolated {
            QuickLookController.shared.detach(from: panel)
        }
    }
}

// MARK: - Custom Row & Cell Views

@MainActor
protocol CommanderCellStylable: AnyObject {
    func applyStyle(
        isSelectedAndEmphasized: Bool,
        isMarked: Bool,
        isHidden: Bool,
        isParentLink: Bool
    )
}

final class CommanderRowView: NSTableRowView {
    static let identifier = NSUserInterfaceItemIdentifier("CommanderRowView")

    var isMarked: Bool = false {
        didSet {
            if oldValue != isMarked {
                needsDisplay = true
                refreshStyles()
            }
        }
    }

    var isPaneActive: Bool = true {
        didSet {
            if oldValue != isPaneActive {
                needsDisplay = true
                refreshStyles()
            }
        }
    }

    var isHiddenEntry: Bool = false
    var isParentLink: Bool = false

    override var isSelected: Bool {
        didSet {
            if oldValue != isSelected {
                refreshStyles()
            }
        }
    }

    override var isEmphasized: Bool {
        get { isPaneActive && (window?.isKeyWindow ?? true) }
        set { needsDisplay = true }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshStyles()
    }

    override func drawBackground(in dirtyRect: NSRect) {
        if isMarked && !isSelected {
            NSColor.systemOrange.withAlphaComponent(0.12).setFill()
            dirtyRect.fill()
            return
        }
        super.drawBackground(in: dirtyRect)
    }

    func refreshStyles() {
        let selectedAndEmphasized = isSelected && isEmphasized
        for index in 0..<numberOfColumns {
            if let cell = view(atColumn: index) as? CommanderCellStylable {
                cell.applyStyle(
                    isSelectedAndEmphasized: selectedAndEmphasized,
                    isMarked: isMarked,
                    isHidden: isHiddenEntry,
                    isParentLink: isParentLink
                )
            }
        }
        needsDisplay = true
    }
}

final class CommanderNameCellView: NSTableCellView, CommanderCellStylable {
    static let identifier = NSUserInterfaceItemIdentifier("CommanderNameCellView")

    private static let middleTruncatingParagraphStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingMiddle
        return style
    }()

    private let iconView = NSImageView()
    private let nameField = NSTextField(labelWithString: "")
    private let markDot = NSView()
    private var displayTitle: String = ""
    private var directoryPrefixUTF16Length: Int = 0
    private var lastIsSelectedAndEmphasized: Bool = false
    private var lastIsMarked: Bool = false
    private var lastIsHidden: Bool = false
    private var lastIsParentLink: Bool = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.imageScaling = .scaleProportionallyUpOrDown

        nameField.translatesAutoresizingMaskIntoConstraints = false
        nameField.lineBreakMode = .byTruncatingMiddle
        nameField.maximumNumberOfLines = 1
        nameField.cell?.truncatesLastVisibleLine = true
        nameField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        markDot.translatesAutoresizingMaskIntoConstraints = false
        markDot.wantsLayer = true
        markDot.layer?.cornerRadius = 3
        markDot.isHidden = true

        addSubview(iconView)
        addSubview(nameField)
        addSubview(markDot)

        imageView = iconView
        textField = nameField

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 16),
            iconView.heightAnchor.constraint(equalToConstant: 16),

            nameField.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 6),
            nameField.centerYAnchor.constraint(equalTo: centerYAnchor),
            nameField.trailingAnchor.constraint(lessThanOrEqualTo: markDot.leadingAnchor, constant: -6),

            markDot.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            markDot.centerYAnchor.constraint(equalTo: centerYAnchor),
            markDot.widthAnchor.constraint(equalToConstant: 6),
            markDot.heightAnchor.constraint(equalToConstant: 6)
        ])
    }

    func configure(
        title: String,
        directoryPrefixUTF16Length: Int = 0,
        toolTip: String? = nil,
        icon: NSImage,
        isSelectedAndEmphasized: Bool,
        isMarked: Bool,
        isHidden: Bool,
        isParentLink: Bool
    ) {
        if nameField.isEditable {
            endEditing()
        }
        self.displayTitle = title
        self.directoryPrefixUTF16Length = directoryPrefixUTF16Length
        self.toolTip = toolTip
        iconView.image = icon
        applyStyle(
            isSelectedAndEmphasized: isSelectedAndEmphasized,
            isMarked: isMarked,
            isHidden: isHidden,
            isParentLink: isParentLink
        )
    }

    func beginEditing(initialText: String, delegate: NSTextFieldDelegate, selectStemOnly: Bool) {
        nameField.stringValue = initialText
        nameField.isEditable = true
        nameField.isSelectable = true
        nameField.isBezeled = true
        nameField.drawsBackground = true
        nameField.backgroundColor = .textBackgroundColor
        nameField.textColor = .labelColor
        nameField.focusRingType = .default
        nameField.delegate = delegate

        window?.makeFirstResponder(nameField)
        if let editor = nameField.currentEditor() {
            let text = nameField.stringValue
            if selectStemOnly, let dotIndex = text.lastIndex(of: "."), dotIndex > text.startIndex {
                let stemLength = text.distance(from: text.startIndex, to: dotIndex)
                editor.selectedRange = NSRange(location: 0, length: stemLength)
            } else {
                editor.selectAll(nil)
            }
        }
    }

    func endEditing() {
        nameField.delegate = nil
        nameField.isEditable = false
        nameField.isSelectable = false
        nameField.isBezeled = false
        nameField.drawsBackground = false
        nameField.focusRingType = .none
        applyStyle(
            isSelectedAndEmphasized: lastIsSelectedAndEmphasized,
            isMarked: lastIsMarked,
            isHidden: lastIsHidden,
            isParentLink: lastIsParentLink
        )
    }

    func applyStyle(
        isSelectedAndEmphasized: Bool,
        isMarked: Bool,
        isHidden: Bool,
        isParentLink: Bool
    ) {
        lastIsSelectedAndEmphasized = isSelectedAndEmphasized
        lastIsMarked = isMarked
        lastIsHidden = isHidden
        lastIsParentLink = isParentLink

        let baseFontSize: CGFloat = 12.0
        markDot.isHidden = !isMarked

        let nsLength = (displayTitle as NSString).length
        let hasDimmedPrefix = !isSelectedAndEmphasized
            && !isMarked
            && directoryPrefixUTF16Length > 0
            && directoryPrefixUTF16Length < nsLength

        if hasDimmedPrefix {
            let attributed = NSMutableAttributedString(
                string: displayTitle,
                attributes: [
                    .font: NSFont.systemFont(ofSize: baseFontSize, weight: .regular),
                    .foregroundColor: isHidden ? NSColor.secondaryLabelColor : NSColor.labelColor,
                    .paragraphStyle: Self.middleTruncatingParagraphStyle
                ]
            )
            attributed.addAttribute(
                .foregroundColor,
                value: isHidden ? NSColor.tertiaryLabelColor : NSColor.secondaryLabelColor,
                range: NSRange(location: 0, length: directoryPrefixUTF16Length)
            )
            nameField.attributedStringValue = attributed
            iconView.alphaValue = isHidden ? 0.65 : 1.0
            iconView.contentTintColor = nil
            return
        }

        nameField.stringValue = displayTitle
        if isSelectedAndEmphasized {
            nameField.textColor = .alternateSelectedControlTextColor
            nameField.font = .systemFont(ofSize: baseFontSize, weight: isMarked ? .semibold : .regular)
            iconView.alphaValue = isParentLink ? 0.9 : 1.0
            iconView.contentTintColor = isParentLink ? .alternateSelectedControlTextColor : nil
            markDot.layer?.backgroundColor = NSColor.white.cgColor
        } else if isMarked {
            nameField.textColor = .systemOrange
            nameField.font = .systemFont(ofSize: baseFontSize, weight: .semibold)
            iconView.alphaValue = isHidden ? 0.7 : 1.0
            iconView.contentTintColor = isParentLink ? .secondaryLabelColor : nil
            markDot.layer?.backgroundColor = NSColor.systemOrange.cgColor
        } else if isHidden {
            nameField.textColor = .secondaryLabelColor
            nameField.font = .systemFont(ofSize: baseFontSize, weight: .regular)
            iconView.alphaValue = 0.65
            iconView.contentTintColor = isParentLink ? .secondaryLabelColor : nil
        } else {
            nameField.textColor = isParentLink ? .secondaryLabelColor : .labelColor
            nameField.font = .systemFont(ofSize: baseFontSize, weight: .regular)
            iconView.alphaValue = isParentLink ? 0.75 : 1.0
            iconView.contentTintColor = isParentLink ? .secondaryLabelColor : nil
        }
    }
}

final class CommanderTextCellView: NSTableCellView, CommanderCellStylable {
    static let leftIdentifier = NSUserInterfaceItemIdentifier("CommanderTextCellViewLeft")
    static let rightIdentifier = NSUserInterfaceItemIdentifier("CommanderTextCellViewRight")

    private let valueField = NSTextField(labelWithString: "")

    init(alignment: NSTextAlignment) {
        super.init(frame: .zero)
        setup(alignment: alignment)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup(alignment: .left)
    }

    private func setup(alignment: NSTextAlignment) {
        valueField.translatesAutoresizingMaskIntoConstraints = false
        valueField.alignment = alignment
        valueField.lineBreakMode = .byTruncatingTail
        valueField.maximumNumberOfLines = 1
        valueField.font = .monospacedSystemFont(ofSize: 11.5, weight: .regular)

        addSubview(valueField)
        textField = valueField

        NSLayoutConstraint.activate([
            valueField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            valueField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            valueField.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    func configure(
        text: String,
        isSelectedAndEmphasized: Bool,
        isMarked: Bool,
        isHidden: Bool,
        isParentLink: Bool
    ) {
        valueField.stringValue = text
        applyStyle(
            isSelectedAndEmphasized: isSelectedAndEmphasized,
            isMarked: isMarked,
            isHidden: isHidden,
            isParentLink: isParentLink
        )
    }

    func applyStyle(
        isSelectedAndEmphasized: Bool,
        isMarked: Bool,
        isHidden: Bool,
        isParentLink: Bool
    ) {
        if isSelectedAndEmphasized {
            valueField.textColor = .alternateSelectedControlTextColor
        } else {
            valueField.textColor = .secondaryLabelColor
        }
    }
}
