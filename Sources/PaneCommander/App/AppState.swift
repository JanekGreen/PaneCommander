import AppKit
import Foundation
import Observation

enum PaneSide: String, Sendable, CaseIterable {
    case left
    case right

    var opposite: PaneSide {
        switch self {
        case .left: return .right
        case .right: return .left
        }
    }
}

@MainActor
@Observable
final class TabState: Identifiable {
    let id: UUID
    var currentURL: URL
    var rawEntries: [FileEntry] = []
    var visibleEntries: [FileEntry] = []
    var volumeAvailableBytes: Int64?
    var errorMessage: String?
    var isLoading: Bool = false
    var sortDescriptor: FileSortDescriptor
    var cursorIndex: Int = 0
    var markedURLs: Set<URL> = []
    var quickFilter: String = ""

    @ObservationIgnored
    private let fileSystem: any FileSystemProviding
    @ObservationIgnored
    private var showHiddenProvider: @MainActor () -> Bool
    @ObservationIgnored
    private var loadTask: Task<Void, Never>?
    @ObservationIgnored
    private var loadGeneration: UInt64 = 0

    init(
        id: UUID = UUID(),
        initialURL: URL,
        sortDescriptor: FileSortDescriptor = .default,
        fileSystem: any FileSystemProviding = FileSystemService(),
        showHiddenProvider: @escaping @MainActor () -> Bool = { false }
    ) {
        self.id = id
        self.currentURL = initialURL.standardizedFileURL
        self.sortDescriptor = sortDescriptor
        self.fileSystem = fileSystem
        self.showHiddenProvider = showHiddenProvider
        self.visibleEntries = Self.buildInitialEntries(for: initialURL.standardizedFileURL)
    }

    func setShowHiddenProvider(_ provider: @escaping @MainActor () -> Bool) {
        self.showHiddenProvider = provider
    }

    var markedCount: Int {
        var count = 0
        for entry in visibleEntries where !entry.isParentLink {
            if markedURLs.contains(entry.url.standardizedFileURL) {
                count += 1
            }
        }
        return count
    }

    var markedTotalBytes: Int64 {
        var total: Int64 = 0
        for entry in visibleEntries where !entry.isParentLink {
            if markedURLs.contains(entry.url.standardizedFileURL) {
                total += entry.size ?? 0
            }
        }
        return total
    }

    var totalItemCount: Int {
        visibleEntries.reduce(into: 0) { count, entry in
            if !entry.isParentLink {
                count += 1
            }
        }
    }

    var currentEntry: FileEntry? {
        guard cursorIndex >= 0, cursorIndex < visibleEntries.count else {
            return nil
        }
        return visibleEntries[cursorIndex]
    }

    func navigate(to url: URL, selectingChildURL: URL? = nil) {
        let targetURL = url.standardizedFileURL
        if targetURL != currentURL {
            markedURLs.removeAll()
            quickFilter = ""
        }
        currentURL = targetURL
        loadTask?.cancel()
        loadGeneration &+= 1
        let generation = loadGeneration
        isLoading = true

        loadTask = Task { [weak self] in
            await self?.performLoad(
                url: targetURL,
                generation: generation,
                selectingChildURL: selectingChildURL
            )
        }
    }

    func reload(preservingFocus: Bool = true) {
        let focusURL = preservingFocus ? currentEntry?.url.standardizedFileURL : nil
        loadTask?.cancel()
        loadGeneration &+= 1
        let generation = loadGeneration
        let targetURL = currentURL
        isLoading = true

        loadTask = Task { [weak self] in
            await self?.performLoad(
                url: targetURL,
                generation: generation,
                selectingChildURL: focusURL
            )
        }
    }

    func loadNow(selectingChildURL: URL? = nil) async {
        loadTask?.cancel()
        loadGeneration &+= 1
        let generation = loadGeneration
        isLoading = true
        await performLoad(
            url: currentURL,
            generation: generation,
            selectingChildURL: selectingChildURL
        )
    }

    private func performLoad(
        url targetURL: URL,
        generation: UInt64,
        selectingChildURL: URL?
    ) async {
        do {
            let listing = try await fileSystem.readDirectory(at: targetURL)
            guard !Task.isCancelled, generation == loadGeneration else { return }
            rawEntries = listing.entries
            volumeAvailableBytes = listing.volumeAvailableBytes
            errorMessage = nil
            let existingURLs = Set(listing.entries.map { $0.url.standardizedFileURL })
            markedURLs.formIntersection(existingURLs)
            isLoading = false
            recomputeVisibleEntries(
                preferredFocusURL: selectingChildURL?.standardizedFileURL,
                preservingCurrentFocus: false
            )
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, generation == loadGeneration else { return }
            rawEntries = []
            errorMessage = error.localizedDescription
            markedURLs.removeAll()
            isLoading = false
            recomputeVisibleEntries(preferredFocusURL: nil, preservingCurrentFocus: false)
        }
    }

    func recomputeVisibleEntries(
        preferredFocusURL: URL? = nil,
        preservingCurrentFocus: Bool = false
    ) {
        let previousFocusURL: URL? = preservingCurrentFocus
            ? currentEntry?.url.standardizedFileURL
            : nil
        let targetFocusURL = preferredFocusURL?.standardizedFileURL ?? previousFocusURL

        let showHidden = showHiddenProvider()
        let trimmedFilter = quickFilter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        var filtered = rawEntries.filter { entry in
            showHidden || !entry.isHidden
        }
        if !trimmedFilter.isEmpty {
            filtered = filtered.filter { entry in
                entry.name.lowercased().contains(trimmedFilter)
            }
        }

        let sorted = FileSortDescriptor.sort(filtered, by: sortDescriptor)

        var result: [FileEntry] = []
        if let parentURL = FileSystemService.parentURL(of: currentURL) {
            result.reserveCapacity(sorted.count + 1)
            result.append(FileEntry.parentLink(to: parentURL))
        }
        result.append(contentsOf: sorted)
        visibleEntries = result

        if result.isEmpty {
            cursorIndex = 0
        } else if let targetFocusURL,
                  let matchedIndex = result.firstIndex(where: { !$0.isParentLink && $0.url.standardizedFileURL == targetFocusURL }) {
            cursorIndex = matchedIndex
        } else {
            cursorIndex = max(0, min(cursorIndex, result.count - 1))
            if preferredFocusURL == nil && !preservingCurrentFocus {
                cursorIndex = 0
            }
        }
    }

    func toggleSort(column: SortColumn) {
        sortDescriptor = sortDescriptor.togglingOrSelecting(column)
        recomputeVisibleEntries(preservingCurrentFocus: true)
    }

    func setSort(_ descriptor: FileSortDescriptor) {
        guard sortDescriptor != descriptor else { return }
        sortDescriptor = descriptor
        recomputeVisibleEntries(preservingCurrentFocus: true)
    }

    func toggleMarkAtCursorAndAdvance() {
        guard cursorIndex >= 0, cursorIndex < visibleEntries.count else { return }
        let entry = visibleEntries[cursorIndex]
        if !entry.isParentLink {
            let standardized = entry.url.standardizedFileURL
            if markedURLs.contains(standardized) {
                markedURLs.remove(standardized)
            } else {
                markedURLs.insert(standardized)
            }
        }
        if cursorIndex + 1 < visibleEntries.count {
            cursorIndex += 1
        }
    }

    @discardableResult
    func navigateToParent() -> Bool {
        guard let parentURL = FileSystemService.parentURL(of: currentURL) else {
            return false
        }
        let previousChildURL = currentURL
        navigate(to: parentURL, selectingChildURL: previousChildURL)
        return true
    }

    func navigateToParentNow() async -> Bool {
        guard let parentURL = FileSystemService.parentURL(of: currentURL) else {
            return false
        }
        let previousChildURL = currentURL
        markedURLs.removeAll()
        quickFilter = ""
        currentURL = parentURL
        await loadNow(selectingChildURL: previousChildURL)
        return true
    }

    private static func buildInitialEntries(for url: URL) -> [FileEntry] {
        if let parentURL = FileSystemService.parentURL(of: url) {
            return [FileEntry.parentLink(to: parentURL)]
        }
        return []
    }
}

@MainActor
@Observable
final class PaneState {
    let side: PaneSide
    var tabs: [TabState]
    var activeTabIndex: Int = 0

    init(side: PaneSide, initialTab: TabState) {
        self.side = side
        self.tabs = [initialTab]
    }

    var activeTab: TabState {
        tabs[activeTabIndex]
    }
}

@MainActor
@Observable
final class AppState {
    var activePane: PaneSide = .left
    var showHidden: Bool = false

    let leftPane: PaneState
    let rightPane: PaneState

    init(
        leftInitialURL: URL? = nil,
        rightInitialURL: URL? = nil,
        fileSystem: any FileSystemProviding = FileSystemService(),
        autoLoad: Bool = true
    ) {
        let homeURL = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
        let currentDirURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).standardizedFileURL
        let defaultLeft = leftInitialURL?.standardizedFileURL
            ?? (FileSystemService.isExistingDirectory(at: currentDirURL) ? currentDirURL : homeURL)

        let downloadsURL = homeURL.appendingPathComponent("Downloads").standardizedFileURL
        let defaultRight = rightInitialURL?.standardizedFileURL
            ?? (FileSystemService.isExistingDirectory(at: downloadsURL) ? downloadsURL : homeURL)

        let leftTab = TabState(
            initialURL: defaultLeft,
            fileSystem: fileSystem
        )
        let rightTab = TabState(
            initialURL: defaultRight,
            fileSystem: fileSystem
        )

        self.leftPane = PaneState(side: .left, initialTab: leftTab)
        self.rightPane = PaneState(side: .right, initialTab: rightTab)

        let provider: @MainActor () -> Bool = { [weak self] in
            self?.showHidden ?? false
        }
        leftTab.setShowHiddenProvider(provider)
        rightTab.setShowHiddenProvider(provider)

        if autoLoad {
            leftTab.navigate(to: defaultLeft)
            rightTab.navigate(to: defaultRight)
        }
    }

    func pane(_ side: PaneSide) -> PaneState {
        switch side {
        case .left: return leftPane
        case .right: return rightPane
        }
    }

    func switchActivePane() {
        activePane = activePane.opposite
    }

    func setActivePane(_ side: PaneSide) {
        if activePane != side {
            activePane = side
        }
    }

    func toggleShowHidden() {
        showHidden.toggle()
        for tab in leftPane.tabs {
            tab.recomputeVisibleEntries(preservingCurrentFocus: true)
        }
        for tab in rightPane.tabs {
            tab.recomputeVisibleEntries(preservingCurrentFocus: true)
        }
    }

    func refreshActivePane() {
        pane(activePane).activeTab.reload(preservingFocus: true)
    }

    func handleBackspaceInActivePane() {
        let tab = pane(activePane).activeTab
        if tab.quickFilter.isEmpty {
            tab.navigateToParent()
        }
    }

    func activateCurrentItem(in side: PaneSide) {
        setActivePane(side)
        let tab = pane(side).activeTab
        guard let entry = tab.currentEntry else { return }

        if entry.isParentLink {
            tab.navigateToParent()
        } else if entry.isDirectory {
            tab.navigate(to: entry.url)
        } else {
            NSWorkspace.shared.open(entry.url)
        }
    }
}
