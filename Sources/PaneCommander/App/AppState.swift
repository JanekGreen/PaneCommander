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
    private let watcher: (any DirectoryWatching)?
    @ObservationIgnored
    private var loadTask: Task<Void, Never>?
    @ObservationIgnored
    private var watcherReloadTask: Task<Void, Never>?
    @ObservationIgnored
    private var loadGeneration: UInt64 = 0

    init(
        id: UUID = UUID(),
        initialURL: URL,
        sortDescriptor: FileSortDescriptor = .default,
        fileSystem: any FileSystemProviding = FileSystemService(),
        watcher: (any DirectoryWatching)? = DirectoryWatcher(),
        showHiddenProvider: @escaping @MainActor () -> Bool = { false }
    ) {
        self.id = id
        self.currentURL = initialURL.standardizedFileURL
        self.sortDescriptor = sortDescriptor
        self.fileSystem = fileSystem
        self.watcher = watcher
        self.showHiddenProvider = showHiddenProvider
        self.visibleEntries = Self.buildInitialEntries(for: initialURL.standardizedFileURL)
    }

    func setShowHiddenProvider(_ provider: @escaping @MainActor () -> Bool) {
        self.showHiddenProvider = provider
    }

    var displayTitle: String {
        let standardized = currentURL.standardizedFileURL.path
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        if standardized == home {
            return "~"
        }
        if standardized == "/" {
            return "/"
        }
        return currentURL.lastPathComponent
    }

    var unfilteredItemCount: Int {
        let showHidden = showHiddenProvider()
        return rawEntries.reduce(into: 0) { count, entry in
            if showHidden || !entry.isHidden {
                count += 1
            }
        }
    }

    var markedCount: Int {
        let showHidden = showHiddenProvider()
        var count = 0
        for entry in rawEntries where showHidden || !entry.isHidden {
            if markedURLs.contains(entry.url.standardizedFileURL) {
                count += 1
            }
        }
        return count
    }

    var markedTotalBytes: Int64 {
        let showHidden = showHiddenProvider()
        var total: Int64 = 0
        for entry in rawEntries where showHidden || !entry.isHidden {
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

    func startWatching() {
        watcher?.watch(url: currentURL) { [weak self] in
            self?.reloadFromWatcher()
        }
    }

    func stopWatching() {
        loadTask?.cancel()
        loadTask = nil
        watcherReloadTask?.cancel()
        watcherReloadTask = nil
        watcher?.stop()
    }

    func navigate(to url: URL, selectingChildURL: URL? = nil) {
        let targetURL = url.standardizedFileURL
        if targetURL != currentURL {
            markedURLs.removeAll()
            quickFilter = ""
        }
        currentURL = targetURL
        loadTask?.cancel()
        watcherReloadTask?.cancel()
        loadGeneration &+= 1
        let generation = loadGeneration
        isLoading = true
        startWatching()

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
        watcherReloadTask?.cancel()
        loadGeneration &+= 1
        let generation = loadGeneration
        let targetURL = currentURL
        isLoading = true
        startWatching()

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
        watcherReloadTask?.cancel()
        loadGeneration &+= 1
        let generation = loadGeneration
        isLoading = true
        startWatching()
        await performLoad(
            url: currentURL,
            generation: generation,
            selectingChildURL: selectingChildURL
        )
    }

    private func reloadFromWatcher() {
        guard !isLoading else { return }
        watcherReloadTask?.cancel()
        let generation = loadGeneration
        let targetURL = currentURL

        watcherReloadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let listing = try await self.fileSystem.readDirectory(at: targetURL)
                guard !Task.isCancelled, generation == self.loadGeneration, self.currentURL == targetURL else {
                    return
                }
                if listing.entries == self.rawEntries
                    && listing.volumeAvailableBytes == self.volumeAvailableBytes
                    && self.errorMessage == nil {
                    return
                }
                self.rawEntries = listing.entries
                self.volumeAvailableBytes = listing.volumeAvailableBytes
                self.errorMessage = nil
                let existingURLs = Set(listing.entries.map { $0.url.standardizedFileURL })
                self.markedURLs.formIntersection(existingURLs)
                self.recomputeVisibleEntries(preservingCurrentFocus: true)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, generation == self.loadGeneration, self.currentURL == targetURL else {
                    return
                }
                self.rawEntries = []
                self.errorMessage = error.localizedDescription
                self.markedURLs.removeAll()
                self.recomputeVisibleEntries(preservingCurrentFocus: false)
            }
        }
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
        preservingCurrentFocus: Bool = false,
        preferFirstMatchWhenFiltering: Bool = false
    ) {
        let previousEntry = preservingCurrentFocus ? currentEntry : nil
        let previousFocusURL: URL? = (previousEntry?.isParentLink == false)
            ? previousEntry?.url.standardizedFileURL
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
        } else if !trimmedFilter.isEmpty && preferFirstMatchWhenFiltering {
            if let targetFocusURL,
               let matchedIndex = result.firstIndex(where: { !$0.isParentLink && $0.url.standardizedFileURL == targetFocusURL }) {
                cursorIndex = matchedIndex
            } else if let firstMatch = result.firstIndex(where: { !$0.isParentLink }) {
                cursorIndex = firstMatch
            } else {
                cursorIndex = 0
            }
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

    // MARK: - Quick Filter

    func appendQuickFilter(_ text: String) {
        guard !text.isEmpty else { return }
        quickFilter.append(text)
        recomputeVisibleEntries(preservingCurrentFocus: true, preferFirstMatchWhenFiltering: true)
    }

    func backspaceQuickFilter() {
        guard !quickFilter.isEmpty else { return }
        quickFilter.removeLast()
        recomputeVisibleEntries(
            preservingCurrentFocus: true,
            preferFirstMatchWhenFiltering: !quickFilter.isEmpty
        )
    }

    func clearQuickFilter() {
        guard !quickFilter.isEmpty else { return }
        quickFilter = ""
        recomputeVisibleEntries(preservingCurrentFocus: true)
    }

    @discardableResult
    func handleBackspace() -> Bool {
        if !quickFilter.isEmpty {
            backspaceQuickFilter()
            return true
        }
        return navigateToParent()
    }

    // MARK: - Sorting & Marking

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
    var isEditingPath: Bool = false
    var pathDraft: String = ""
    var pathValidationError: String?
    var focusRequestID: UInt64 = 0

    init(side: PaneSide, initialTab: TabState) {
        self.side = side
        self.tabs = [initialTab]
    }

    var activeTab: TabState {
        tabs[activeTabIndex]
    }

    func requestTableFocus() {
        focusRequestID &+= 1
    }

    func selectTab(at index: Int) {
        guard index >= 0, index < tabs.count else { return }
        cancelEditingPath(focusTable: false)
        activeTabIndex = index
        requestTableFocus()
    }

    func selectNextTab() {
        guard tabs.count > 1 else { return }
        selectTab(at: (activeTabIndex + 1) % tabs.count)
    }

    func selectPreviousTab() {
        guard tabs.count > 1 else { return }
        selectTab(at: (activeTabIndex - 1 + tabs.count) % tabs.count)
    }

    @discardableResult
    func addTab(
        fileSystem: any FileSystemProviding,
        showHiddenProvider: @escaping @MainActor () -> Bool,
        watcherFactory: () -> (any DirectoryWatching)?,
        autoLoad: Bool = true
    ) -> TabState {
        let sourceTab = activeTab
        let newTab = TabState(
            initialURL: sourceTab.currentURL,
            sortDescriptor: sourceTab.sortDescriptor,
            fileSystem: fileSystem,
            watcher: watcherFactory(),
            showHiddenProvider: showHiddenProvider
        )
        tabs.append(newTab)
        cancelEditingPath(focusTable: false)
        activeTabIndex = tabs.count - 1
        if autoLoad {
            newTab.navigate(to: sourceTab.currentURL)
        }
        requestTableFocus()
        return newTab
    }

    @discardableResult
    func closeTab(at index: Int) -> Bool {
        guard tabs.count > 1, index >= 0, index < tabs.count else {
            return false
        }
        let closingActive = index == activeTabIndex
        tabs[index].stopWatching()
        tabs.remove(at: index)
        if index < activeTabIndex {
            activeTabIndex -= 1
        } else {
            activeTabIndex = min(activeTabIndex, tabs.count - 1)
        }
        if closingActive {
            cancelEditingPath(focusTable: false)
        }
        requestTableFocus()
        return true
    }

    func beginEditingPath() {
        pathDraft = activeTab.currentURL.path
        pathValidationError = nil
        isEditingPath = true
    }

    func cancelEditingPath(focusTable: Bool = true) {
        isEditingPath = false
        pathValidationError = nil
        if focusTable {
            requestTableFocus()
        }
    }

    @discardableResult
    func submitPathEdit(
        _ rawInput: String,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        autoLoad: Bool = true
    ) -> Bool {
        switch PathResolver.resolve(rawInput, relativeTo: activeTab.currentURL, homeDirectory: homeDirectory) {
        case .success(let url):
            isEditingPath = false
            pathValidationError = nil
            if autoLoad {
                activeTab.navigate(to: url)
            } else {
                activeTab.currentURL = url
            }
            requestTableFocus()
            return true
        case .failure(.empty):
            cancelEditingPath(focusTable: true)
            return false
        case .failure(let error):
            pathDraft = rawInput
            pathValidationError = error.localizedDescription
            return false
        }
    }
}

@MainActor
@Observable
final class AppState {
    var activePane: PaneSide = .left
    var showHidden: Bool = false

    let leftPane: PaneState
    let rightPane: PaneState

    @ObservationIgnored
    private let fileSystem: any FileSystemProviding
    @ObservationIgnored
    private let watcherFactory: @MainActor () -> (any DirectoryWatching)?
    @ObservationIgnored
    private let autoLoadTabs: Bool

    init(
        leftInitialURL: URL? = nil,
        rightInitialURL: URL? = nil,
        fileSystem: any FileSystemProviding = FileSystemService(),
        watcherFactory: @escaping @MainActor () -> (any DirectoryWatching)? = { DirectoryWatcher() },
        autoLoad: Bool = true
    ) {
        self.fileSystem = fileSystem
        self.watcherFactory = watcherFactory
        self.autoLoadTabs = autoLoad

        let homeURL = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
        let currentDirURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).standardizedFileURL
        let defaultLeft = leftInitialURL?.standardizedFileURL
            ?? (FileSystemService.isExistingDirectory(at: currentDirURL) ? currentDirURL : homeURL)

        let downloadsURL = homeURL.appendingPathComponent("Downloads").standardizedFileURL
        let defaultRight = rightInitialURL?.standardizedFileURL
            ?? (FileSystemService.isExistingDirectory(at: downloadsURL) ? downloadsURL : homeURL)

        let leftTab = TabState(
            initialURL: defaultLeft,
            fileSystem: fileSystem,
            watcher: watcherFactory()
        )
        let rightTab = TabState(
            initialURL: defaultRight,
            fileSystem: fileSystem,
            watcher: watcherFactory()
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

    private func showHiddenProvider() -> @MainActor () -> Bool {
        { [weak self] in
            self?.showHidden ?? false
        }
    }

    func pane(_ side: PaneSide) -> PaneState {
        switch side {
        case .left: return leftPane
        case .right: return rightPane
        }
    }

    func switchActivePane() {
        let current = pane(activePane)
        if current.isEditingPath {
            current.cancelEditingPath(focusTable: false)
        }
        activePane = activePane.opposite
        pane(activePane).requestTableFocus()
    }

    func setActivePane(_ side: PaneSide) {
        if activePane != side {
            activePane = side
        }
    }

    // MARK: - Tabs

    @discardableResult
    func addTab(in side: PaneSide) -> TabState {
        setActivePane(side)
        return pane(side).addTab(
            fileSystem: fileSystem,
            showHiddenProvider: showHiddenProvider(),
            watcherFactory: watcherFactory,
            autoLoad: autoLoadTabs
        )
    }

    @discardableResult
    func addTabInActivePane() -> TabState {
        addTab(in: activePane)
    }

    @discardableResult
    func closeTab(in side: PaneSide, at index: Int) -> Bool {
        setActivePane(side)
        return pane(side).closeTab(at: index)
    }

    @discardableResult
    func closeActiveTab() -> Bool {
        let targetPane = pane(activePane)
        return targetPane.closeTab(at: targetPane.activeTabIndex)
    }

    func selectTab(in side: PaneSide, at index: Int) {
        setActivePane(side)
        pane(side).selectTab(at: index)
    }

    func cycleTabInActivePane(forward: Bool) {
        let targetPane = pane(activePane)
        if forward {
            targetPane.selectNextTab()
        } else {
            targetPane.selectPreviousTab()
        }
    }

    // MARK: - Path Editing

    func beginEditingPath(in side: PaneSide) {
        setActivePane(side)
        pane(side).beginEditingPath()
    }

    func beginEditingPathInActivePane() {
        pane(activePane).beginEditingPath()
    }

    func cancelEditingPath(in side: PaneSide) {
        pane(side).cancelEditingPath(focusTable: activePane == side)
    }

    @discardableResult
    func submitPathEdit(in side: PaneSide, rawInput: String) -> Bool {
        setActivePane(side)
        return pane(side).submitPathEdit(rawInput, autoLoad: autoLoadTabs)
    }

    // MARK: - View & Navigation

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
        pane(activePane).activeTab.handleBackspace()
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
