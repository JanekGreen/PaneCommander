import Darwin
import Foundation

enum CopyStrategy: Sendable {
    case automatic
    case forceStreaming
}

enum FileOperationHelpers {
    static func validateItemName(_ rawName: String) -> Result<String, FileMutationError> {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(.emptyName)
        }
        if trimmed == "." || trimmed == ".."
            || trimmed.contains("/")
            || trimmed.contains(":")
            || trimmed.contains("\0") {
            return .failure(.invalidName(trimmed))
        }
        return .success(trimmed)
    }

    static func copySuffix(attempt: Int) -> String {
        attempt == 1
            ? L10n.text("copy.suffix.first")
            : L10n.format("copy.suffix.numbered", attempt)
    }

    static func uniqueDestinationURL(for url: URL) -> URL {
        let fm = FileManager.default
        let standardized = url.standardizedFileURL
        if !fm.fileExists(atPath: standardized.path) {
            return standardized
        }

        let parent = standardized.deletingLastPathComponent()
        let filename = standardized.lastPathComponent
        let isHiddenWithoutExtraDot = filename.hasPrefix(".") && !filename.dropFirst().contains(".")
        let ext = isHiddenWithoutExtraDot ? "" : standardized.pathExtension
        let baseName: String
        if ext.isEmpty {
            baseName = filename
        } else {
            baseName = String(filename.dropLast(ext.count + 1))
        }

        var attempt = 1
        while true {
            let suffix = copySuffix(attempt: attempt)
            let candidateName = ext.isEmpty ? "\(baseName)\(suffix)" : "\(baseName)\(suffix).\(ext)"
            let candidateURL = parent.appendingPathComponent(candidateName).standardizedFileURL
            if !fm.fileExists(atPath: candidateURL.path) {
                return candidateURL
            }
            attempt += 1
        }
    }

    static func createDirectory(named rawName: String, in directoryURL: URL) throws -> URL {
        let name: String
        switch validateItemName(rawName) {
        case .success(let valid): name = valid
        case .failure(let error): throw error
        }

        let targetURL = directoryURL.standardizedFileURL.appendingPathComponent(name, isDirectory: true)
        if FileManager.default.fileExists(atPath: targetURL.path) {
            throw FileMutationError.alreadyExists(name)
        }
        try FileManager.default.createDirectory(at: targetURL, withIntermediateDirectories: false)
        return targetURL.standardizedFileURL
    }

    static func createEmptyFile(named rawName: String, in directoryURL: URL) throws -> URL {
        let name: String
        switch validateItemName(rawName) {
        case .success(let valid): name = valid
        case .failure(let error): throw error
        }

        let targetURL = directoryURL.standardizedFileURL.appendingPathComponent(name, isDirectory: false)
        if FileManager.default.fileExists(atPath: targetURL.path) {
            throw FileMutationError.alreadyExists(name)
        }
        try Data().write(to: targetURL, options: .withoutOverwriting)
        return targetURL.standardizedFileURL
    }

    static func renameItem(at sourceURL: URL, to rawNewName: String) throws -> URL {
        let newName: String
        switch validateItemName(rawNewName) {
        case .success(let valid): newName = valid
        case .failure(let error): throw error
        }

        let standardizedSource = sourceURL.standardizedFileURL
        let oldName = standardizedSource.lastPathComponent
        if newName == oldName {
            return standardizedSource
        }

        let parent = standardizedSource.deletingLastPathComponent()
        let targetURL = parent.appendingPathComponent(newName).standardizedFileURL
        let isCaseOnlyRename = oldName.lowercased() == newName.lowercased()

        if !isCaseOnlyRename && FileManager.default.fileExists(atPath: targetURL.path) {
            throw FileMutationError.alreadyExists(newName)
        }

        try FileManager.default.moveItem(at: standardizedSource, to: targetURL)
        return targetURL
    }

    static func detectConflicts(sources: [URL], destinationDirectory: URL) -> [String] {
        let fm = FileManager.default
        let dest = destinationDirectory.standardizedFileURL
        return sources.compactMap { src in
            let name = src.lastPathComponent
            let target = dest.appendingPathComponent(name).standardizedFileURL
            if target.path == src.standardizedFileURL.path {
                return nil
            }
            return fm.fileExists(atPath: target.path) ? name : nil
        }
    }

    static func isSameVolume(_ lhs: URL, _ rhs: URL) -> Bool {
        let keys: Set<URLResourceKey> = [.volumeIdentifierKey]
        let idA = try? lhs.standardizedFileURL.resourceValues(forKeys: keys).volumeIdentifier as? NSObject
        let idB = try? rhs.standardizedFileURL.resourceValues(forKeys: keys).volumeIdentifier as? NSObject
        guard let idA, let idB else {
            return false
        }
        return idA.isEqual(idB)
    }

    static func formatSpeed(_ bytesPerSecond: Double) -> String {
        guard bytesPerSecond > 0 else { return "" }
        let mb = bytesPerSecond / (1024.0 * 1024.0)
        if mb >= 1.0 {
            return String(format: "%.1f MB/s", mb)
        }
        let kb = bytesPerSecond / 1024.0
        return String(format: "%.0f KB/s", kb)
    }

    static func isDescendantOrSelf(_ candidate: URL, of ancestor: URL) -> Bool {
        let ancestorPath = ancestor.standardizedFileURL.path
        let candidatePath = candidate.standardizedFileURL.path
        return candidatePath == ancestorPath || candidatePath.hasPrefix(ancestorPath + "/")
    }

    static func isDirectoryWithoutFollowingSymlink(_ url: URL) -> Bool {
        let values = try? url.standardizedFileURL.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        return values?.isDirectory == true && values?.isSymbolicLink != true
    }

    fileprivate static func computeMetrics(for urls: [URL]) -> (totalBytes: Int64, totalItems: Int) {
        let fm = FileManager.default
        var bytes: Int64 = 0
        var items = 0
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey]

        for url in urls {
            let values = try? url.resourceValues(forKeys: Set(keys))
            if values?.isDirectory == true && values?.isSymbolicLink != true {
                if let enumerator = fm.enumerator(
                    at: url,
                    includingPropertiesForKeys: keys,
                    options: []
                ) {
                    for case let childURL as URL in enumerator {
                        let childValues = try? childURL.resourceValues(forKeys: Set(keys))
                        items += 1
                        if childValues?.isDirectory != true {
                            bytes += Int64(childValues?.fileSize ?? 0)
                        }
                    }
                }
                items += 1
            } else {
                items += 1
                bytes += Int64(values?.fileSize ?? 0)
            }
        }
        return (bytes, max(items, urls.count))
    }
}

enum DragDropPolicy {
    static func resolveOperation(
        sourceURLs: [URL],
        destinationDirectory: URL,
        optionPressed: Bool,
        commandPressed: Bool,
        allowsCopy: Bool,
        allowsMove: Bool,
        isSameVolume: (URL, URL) -> Bool = FileOperationHelpers.isSameVolume,
        isDirectory: (URL) -> Bool = FileOperationHelpers.isDirectoryWithoutFollowingSymlink
    ) -> FileOperationKind? {
        let standardizedSources = sourceURLs.map(\.standardizedFileURL)
        let dest = destinationDirectory.standardizedFileURL
        guard !standardizedSources.isEmpty else { return nil }

        for src in standardizedSources where isDirectory(src) {
            if FileOperationHelpers.isDescendantOrSelf(dest, of: src) {
                return nil
            }
        }

        let resolved: FileOperationKind?
        if optionPressed && !commandPressed {
            resolved = allowsCopy ? .copy : nil
        } else if commandPressed && !optionPressed {
            resolved = allowsMove ? .move : nil
        } else if standardizedSources.allSatisfy({ isSameVolume($0, dest) }) {
            resolved = allowsMove ? .move : (allowsCopy ? .copy : nil)
        } else {
            resolved = allowsCopy ? .copy : (allowsMove ? .move : nil)
        }

        guard let kind = resolved else { return nil }
        if kind == .move && standardizedSources.allSatisfy({ $0.deletingLastPathComponent().standardizedFileURL == dest }) {
            return nil
        }
        return kind
    }
}

actor FileOperationQueue {
    private let copyStrategy: CopyStrategy
    private let chunkSize: Int
    private let uiVisibilityDelay: Duration
    private let chunkDelayForTesting: Duration?

    private var jobs: [FileOperationJob] = []
    private var queuedResolutions: [UUID: NameConflictResolution] = [:]
    private struct ArchiveTaskMetadata: Sendable {
        let archiveURL: URL
        let entryPaths: [String]?
    }
    private var archiveMetadata: [UUID: ArchiveTaskMetadata] = [:]
    private var isProcessing = false
    private var currentJobID: UUID?
    private var currentTask: Task<Void, Never>?
    private var visibilityTasks: [UUID: Task<Void, Never>] = [:]
    private var continuations: [UUID: AsyncStream<[FileOperationJob]>.Continuation] = [:]

    init(
        copyStrategy: CopyStrategy = .automatic,
        chunkSize: Int = 4 * 1024 * 1024,
        uiVisibilityDelay: Duration = .milliseconds(300),
        chunkDelayForTesting: Duration? = nil
    ) {
        self.copyStrategy = copyStrategy
        self.chunkSize = max(64 * 1024, chunkSize)
        self.uiVisibilityDelay = uiVisibilityDelay
        self.chunkDelayForTesting = chunkDelayForTesting
    }

    func updates() -> AsyncStream<[FileOperationJob]> {
        let token = UUID()
        return AsyncStream { continuation in
            continuations[token] = continuation
            continuation.yield(jobs)
            continuation.onTermination = { [weak self] _ in
                Task {
                    await self?.removeContinuation(token: token)
                }
            }
        }
    }

    func snapshot() -> [FileOperationJob] {
        jobs
    }

    @discardableResult
    func enqueue(
        kind: FileOperationKind,
        sourceURLs: [URL],
        destinationDirectory: URL? = nil,
        conflictResolution: NameConflictResolution = .overwrite
    ) -> UUID {
        let sources = sourceURLs.map(\.standardizedFileURL)
        let dest = destinationDirectory?.standardizedFileURL
        let title: String
        if sources.count == 1 {
            title = L10n.format("op.title.single", kind.displayTitle, sources[0].lastPathComponent)
        } else {
            title = L10n.format("op.title.multi", kind.displayTitle, sources.count)
        }
        let fromName = sources.first?.deletingLastPathComponent().lastPathComponent ?? ""
        let toName = dest?.lastPathComponent

        let jobID = UUID()
        let job = FileOperationJob(
            id: jobID,
            kind: kind,
            sourceURLs: sources,
            destinationDirectory: dest,
            title: title,
            fromName: fromName,
            toName: toName,
            status: .queued,
            bytesCompleted: 0,
            bytesTotal: 0,
            itemsCompleted: 0,
            itemsTotal: sources.count,
            currentItemName: sources.first?.lastPathComponent,
            bytesPerSecond: 0,
            createdAt: Date(),
            visibleInUI: false
        )

        jobs.insert(job, at: 0)
        queuedResolutions[jobID] = conflictResolution
        scheduleVisibilityTimer(for: jobID)
        broadcast()

        if !isProcessing {
            isProcessing = true
            Task {
                await self.processNextJob()
            }
        }

        return jobID
    }

    @discardableResult
    func enqueuePackZip(
        sourceURLs: [URL],
        destinationZipURL: URL,
        conflictResolution: NameConflictResolution = .overwrite
    ) -> UUID {
        let sources = sourceURLs.map(\.standardizedFileURL)
        let destZip = destinationZipURL.standardizedFileURL
        let fromName = sources.first?.deletingLastPathComponent().lastPathComponent ?? ""
        let title = sources.count == 1
            ? L10n.format("op.title.pack_single", sources[0].lastPathComponent, destZip.lastPathComponent)
            : L10n.format("op.title.pack_multi", sources.count, destZip.lastPathComponent)

        let jobID = UUID()
        let job = FileOperationJob(
            id: jobID,
            kind: .packZip,
            sourceURLs: sources,
            destinationDirectory: destZip.deletingLastPathComponent(),
            title: title,
            fromName: fromName,
            toName: destZip.lastPathComponent,
            status: .queued,
            bytesCompleted: 0,
            bytesTotal: 0,
            itemsCompleted: 0,
            itemsTotal: sources.count,
            currentItemName: destZip.lastPathComponent,
            bytesPerSecond: 0,
            createdAt: Date(),
            visibleInUI: false
        )

        jobs.insert(job, at: 0)
        queuedResolutions[jobID] = conflictResolution
        archiveMetadata[jobID] = ArchiveTaskMetadata(archiveURL: destZip, entryPaths: nil)
        scheduleVisibilityTimer(for: jobID)
        broadcast()

        if !isProcessing {
            isProcessing = true
            Task {
                await self.processNextJob()
            }
        }
        return jobID
    }

    @discardableResult
    func enqueueUnpackArchive(
        archiveURL: URL,
        destinationDirectory: URL
    ) -> UUID {
        let standardizedArchive = archiveURL.standardizedFileURL
        let destDir = destinationDirectory.standardizedFileURL
        let jobID = UUID()
        let job = FileOperationJob(
            id: jobID,
            kind: .unpackArchive,
            sourceURLs: [standardizedArchive],
            destinationDirectory: destDir,
            title: L10n.format("op.title.unpack", standardizedArchive.lastPathComponent),
            fromName: standardizedArchive.lastPathComponent,
            toName: destDir.lastPathComponent,
            status: .queued,
            bytesCompleted: 0,
            bytesTotal: 0,
            itemsCompleted: 0,
            itemsTotal: 1,
            currentItemName: standardizedArchive.lastPathComponent,
            bytesPerSecond: 0,
            createdAt: Date(),
            visibleInUI: false
        )

        jobs.insert(job, at: 0)
        archiveMetadata[jobID] = ArchiveTaskMetadata(archiveURL: standardizedArchive, entryPaths: nil)
        scheduleVisibilityTimer(for: jobID)
        broadcast()

        if !isProcessing {
            isProcessing = true
            Task {
                await self.processNextJob()
            }
        }
        return jobID
    }

    @discardableResult
    func enqueueExtractArchiveEntries(
        archiveURL: URL,
        entryPaths: [String],
        destinationDirectory: URL,
        conflictResolution: NameConflictResolution = .overwrite
    ) -> UUID {
        let standardizedArchive = archiveURL.standardizedFileURL
        let destDir = destinationDirectory.standardizedFileURL
        let title = entryPaths.count == 1
            ? L10n.format("op.title.extract_single", (entryPaths[0] as NSString).lastPathComponent)
            : L10n.format("op.title.extract_multi", entryPaths.count)
        let jobID = UUID()
        let job = FileOperationJob(
            id: jobID,
            kind: .extractArchiveEntries,
            sourceURLs: [standardizedArchive],
            destinationDirectory: destDir,
            title: title,
            fromName: standardizedArchive.lastPathComponent,
            toName: destDir.lastPathComponent,
            status: .queued,
            bytesCompleted: 0,
            bytesTotal: 0,
            itemsCompleted: 0,
            itemsTotal: entryPaths.count,
            currentItemName: entryPaths.first.map { ($0 as NSString).lastPathComponent },
            bytesPerSecond: 0,
            createdAt: Date(),
            visibleInUI: false
        )

        jobs.insert(job, at: 0)
        queuedResolutions[jobID] = conflictResolution
        archiveMetadata[jobID] = ArchiveTaskMetadata(archiveURL: standardizedArchive, entryPaths: entryPaths)
        scheduleVisibilityTimer(for: jobID)
        broadcast()

        if !isProcessing {
            isProcessing = true
            Task {
                await self.processNextJob()
            }
        }
        return jobID
    }

    func cancelJob(id: UUID) {
        if currentJobID == id {
            currentTask?.cancel()
            return
        }
        if let index = jobs.firstIndex(where: { $0.id == id }), jobs[index].status == .queued {
            jobs[index].status = .cancelled
            jobs[index].visibleInUI = true
            visibilityTasks.removeValue(forKey: id)?.cancel()
            queuedResolutions.removeValue(forKey: id)
            archiveMetadata.removeValue(forKey: id)
            broadcast()
        }
    }

    func clearFinishedJobs() {
        jobs.removeAll { $0.status.isFinished }
        broadcast()
    }

    func waitUntilIdle() async {
        while isProcessing || jobs.contains(where: { $0.status == .queued }) {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    // MARK: - Internal Queue Machinery

    private func removeContinuation(token: UUID) {
        continuations.removeValue(forKey: token)
    }

    private func broadcast() {
        let snapshot = jobs
        for continuation in continuations.values {
            continuation.yield(snapshot)
        }
    }

    private func scheduleVisibilityTimer(for jobID: UUID) {
        let delay = uiVisibilityDelay
        visibilityTasks[jobID] = Task { [weak self] in
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }
            await self?.markJobVisibleIfStillActive(id: jobID)
        }
    }

    private func markJobVisibleIfStillActive(id: UUID) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        if jobs[index].status.isActive && !jobs[index].visibleInUI {
            jobs[index].visibleInUI = true
            broadcast()
        }
    }

    private func updateProgress(
        jobID: UUID,
        bytesCompleted: Int64,
        bytesTotal: Int64? = nil,
        itemsCompleted: Int,
        itemsTotal: Int? = nil,
        currentItemName: String?,
        bytesPerSecond: Double
    ) {
        guard let index = jobs.firstIndex(where: { $0.id == jobID }) else { return }
        jobs[index].bytesCompleted = bytesCompleted
        if let bytesTotal { jobs[index].bytesTotal = bytesTotal }
        jobs[index].itemsCompleted = itemsCompleted
        if let itemsTotal { jobs[index].itemsTotal = itemsTotal }
        jobs[index].currentItemName = currentItemName
        jobs[index].bytesPerSecond = bytesPerSecond
        broadcast()
    }

    private func finishJob(id: UUID, status: FileOperationStatus, forceVisible: Bool) {
        visibilityTasks.removeValue(forKey: id)?.cancel()
        queuedResolutions.removeValue(forKey: id)
        archiveMetadata.removeValue(forKey: id)
        if let index = jobs.firstIndex(where: { $0.id == id }) {
            jobs[index].status = status
            jobs[index].bytesPerSecond = 0
            if status == .completed {
                jobs[index].bytesCompleted = max(jobs[index].bytesCompleted, jobs[index].bytesTotal)
                jobs[index].itemsCompleted = max(jobs[index].itemsCompleted, jobs[index].itemsTotal)
            }
            if forceVisible {
                jobs[index].visibleInUI = true
            }
        }
        if currentJobID == id {
            currentJobID = nil
            currentTask = nil
        }
        broadcast()
    }

    private func processNextJob() async {
        // FIFO order: find the oldest queued job.
        guard let nextJob = jobs.last(where: { $0.status == .queued }),
              let index = jobs.firstIndex(where: { $0.id == nextJob.id }) else {
            isProcessing = false
            return
        }

        let jobID = nextJob.id
        let kind = nextJob.kind
        let sources = nextJob.sourceURLs
        let destination = nextJob.destinationDirectory
        let resolution = queuedResolutions[jobID] ?? .overwrite
        let archiveMeta = archiveMetadata[jobID]
        let strategy = self.copyStrategy
        let chunk = self.chunkSize
        let chunkDelay = self.chunkDelayForTesting

        jobs[index].status = .running
        currentJobID = jobID
        broadcast()

        let worker = Task.detached(priority: .userInitiated) { [weak self] () -> Void in
            guard let self else { return }
            do {
                try await Self.executeJob(
                    kind: kind,
                    sources: sources,
                    destinationDirectory: destination,
                    resolution: resolution,
                    archiveMeta: archiveMeta,
                    copyStrategy: strategy,
                    chunkSize: chunk,
                    chunkDelay: chunkDelay
                ) { bytesDone, bytesTotal, itemsDone, itemsTotal, itemName, speed in
                    await self.updateProgress(
                        jobID: jobID,
                        bytesCompleted: bytesDone,
                        bytesTotal: bytesTotal,
                        itemsCompleted: itemsDone,
                        itemsTotal: itemsTotal,
                        currentItemName: itemName,
                        bytesPerSecond: speed
                    )
                }
                await self.finishJob(id: jobID, status: .completed, forceVisible: false)
            } catch is CancellationError {
                await self.finishJob(id: jobID, status: .cancelled, forceVisible: true)
            } catch {
                await self.finishJob(id: jobID, status: .failed(error.localizedDescription), forceVisible: true)
            }
        }

        currentTask = worker
        await worker.value
        await processNextJob()
    }

    // MARK: - Detached Disk I/O Implementation

    private typealias ProgressReporter = @Sendable (
        _ bytesCompleted: Int64,
        _ bytesTotal: Int64?,
        _ itemsCompleted: Int,
        _ itemsTotal: Int?,
        _ currentItemName: String?,
        _ bytesPerSecond: Double
    ) async -> Void

    private static func executeJob(
        kind: FileOperationKind,
        sources: [URL],
        destinationDirectory: URL?,
        resolution: NameConflictResolution,
        archiveMeta: ArchiveTaskMetadata?,
        copyStrategy: CopyStrategy,
        chunkSize: Int,
        chunkDelay: Duration?,
        report: ProgressReporter
    ) async throws {
        let fm = FileManager.default
        let isArchiveKind = kind == .packZip || kind == .unpackArchive || kind == .extractArchiveEntries
        let metrics = isArchiveKind ? (totalBytes: Int64(0), totalItems: sources.count) : FileOperationHelpers.computeMetrics(for: sources)
        let totalBytes = metrics.totalBytes
        let totalItems = metrics.totalItems
        let startTime = Date()
        var bytesDone: Int64 = 0
        var itemsDone = 0

        await report(0, totalBytes, 0, totalItems, sources.first?.lastPathComponent, 0)

        switch kind {
        case .packZip:
            guard let archiveURL = archiveMeta?.archiveURL else {
                throw ArchiveError.invalidArchiveFormat(L10n.text("error.archive.missing_dest"))
            }
            var targetURL = archiveURL
            if fm.fileExists(atPath: targetURL.path) {
                switch resolution {
                case .skip:
                    return
                case .keepBoth:
                    targetURL = FileOperationHelpers.uniqueDestinationURL(for: targetURL)
                case .overwrite:
                    break
                }
            }
            try await ArchiveService.packToZip(sources: sources, destinationZipURL: targetURL)
            await report(0, 0, sources.count, sources.count, targetURL.lastPathComponent, 0)

        case .unpackArchive:
            guard let archiveURL = archiveMeta?.archiveURL,
                  let destDir = destinationDirectory?.standardizedFileURL else {
                throw ArchiveError.invalidArchiveFormat(L10n.text("error.archive.missing_paths"))
            }
            try await ArchiveService.extractArchive(archiveURL, to: destDir)
            await report(0, 0, 1, 1, archiveURL.lastPathComponent, 0)

        case .extractArchiveEntries:
            guard let archiveURL = archiveMeta?.archiveURL,
                  let entryPaths = archiveMeta?.entryPaths,
                  let destDir = destinationDirectory?.standardizedFileURL else {
                throw ArchiveError.invalidArchiveFormat(L10n.text("error.archive.missing_entries"))
            }
            try await ArchiveService.extractEntries(
                entryPaths,
                from: archiveURL,
                to: destDir,
                conflictResolution: resolution
            )
            await report(0, 0, entryPaths.count, entryPaths.count, entryPaths.last.map { ($0 as NSString).lastPathComponent }, 0)

        case .trash:
            for src in sources {
                try Task.checkCancellation()
                await report(bytesDone, totalBytes, itemsDone, totalItems, src.lastPathComponent, 0)
                try fm.trashItem(at: src, resultingItemURL: nil)
                itemsDone += 1
                await report(bytesDone, totalBytes, itemsDone, totalItems, src.lastPathComponent, 0)
            }

        case .deletePermanently:
            for src in sources {
                try Task.checkCancellation()
                await report(bytesDone, totalBytes, itemsDone, totalItems, src.lastPathComponent, 0)
                try fm.removeItem(at: src)
                itemsDone += 1
                await report(bytesDone, totalBytes, itemsDone, totalItems, src.lastPathComponent, 0)
            }

        case .copy, .move:
            guard let destDir = destinationDirectory?.standardizedFileURL else {
                throw FileMutationError.invalidName(L10n.text("error.op.missing_destination"))
            }
            if kind == .move && sources.allSatisfy({ $0.deletingLastPathComponent().standardizedFileURL == destDir }) {
                throw FileMutationError.sameDirectoryMove
            }

            let sameVolume = FileOperationHelpers.isSameVolume(sources.first ?? destDir, destDir)

            for src in sources {
                try Task.checkCancellation()
                let isDir = isDirectoryWithoutFollowingSymlink(src)
                if isDir && FileOperationHelpers.isDescendantOrSelf(destDir, of: src) {
                    throw FileMutationError.cannotCopyIntoSelf(src.lastPathComponent)
                }

                var targetURL = destDir.appendingPathComponent(src.lastPathComponent).standardizedFileURL
                let isSelfTarget = targetURL.path == src.standardizedFileURL.path

                if isSelfTarget && kind == .move {
                    itemsDone += 1
                    continue
                }

                if fm.fileExists(atPath: targetURL.path) {
                    if isSelfTarget {
                        targetURL = FileOperationHelpers.uniqueDestinationURL(for: targetURL)
                    } else {
                        switch resolution {
                        case .skip:
                            itemsDone += 1
                            await report(
                                bytesDone,
                                totalBytes,
                                itemsDone,
                                totalItems,
                                src.lastPathComponent,
                                Self.computeSpeed(bytesDone: bytesDone, since: startTime)
                            )
                            continue
                        case .keepBoth:
                            targetURL = FileOperationHelpers.uniqueDestinationURL(for: targetURL)
                        case .overwrite:
                            try fm.removeItem(at: targetURL)
                        }
                    }
                }

                if kind == .move && sameVolume && copyStrategy == .automatic {
                    await report(
                        bytesDone,
                        totalBytes,
                        itemsDone,
                        totalItems,
                        src.lastPathComponent,
                        Self.computeSpeed(bytesDone: bytesDone, since: startTime)
                    )
                    try fm.moveItem(at: src, to: targetURL)
                    let itemSize = FileOperationHelpers.computeMetrics(for: [targetURL]).totalBytes
                    bytesDone += itemSize
                    itemsDone += 1
                    await report(
                        bytesDone,
                        totalBytes,
                        itemsDone,
                        totalItems,
                        src.lastPathComponent,
                        Self.computeSpeed(bytesDone: bytesDone, since: startTime)
                    )
                } else {
                    try await copyTree(
                        from: src,
                        to: targetURL,
                        useAPFSClone: sameVolume && copyStrategy == .automatic,
                        chunkSize: chunkSize,
                        chunkDelay: chunkDelay,
                        startTime: startTime,
                        totalBytes: totalBytes,
                        totalItems: totalItems,
                        bytesDone: &bytesDone,
                        itemsDone: &itemsDone,
                        report: report
                    )

                    if kind == .move {
                        try Task.checkCancellation()
                        try fm.removeItem(at: src)
                    }
                }
            }
        }
    }

    private static func computeSpeed(bytesDone: Int64, since startTime: Date) -> Double {
        let elapsed = Date().timeIntervalSince(startTime)
        guard elapsed > 0.01, bytesDone > 0 else { return 0 }
        return Double(bytesDone) / elapsed
    }

    private static func copyTree(
        from source: URL,
        to destination: URL,
        useAPFSClone: Bool,
        chunkSize: Int,
        chunkDelay: Duration?,
        startTime: Date,
        totalBytes: Int64,
        totalItems: Int,
        bytesDone: inout Int64,
        itemsDone: inout Int,
        report: ProgressReporter
    ) async throws {
        try Task.checkCancellation()
        let fm = FileManager.default

        if isDirectoryWithoutFollowingSymlink(source) {
            try fm.createDirectory(at: destination, withIntermediateDirectories: true)
            do {
                let children = try fm.contentsOfDirectory(at: source, includingPropertiesForKeys: nil, options: [])
                for child in children {
                    try Task.checkCancellation()
                    let childDest = destination.appendingPathComponent(child.lastPathComponent)
                    try await copyTree(
                        from: child,
                        to: childDest,
                        useAPFSClone: useAPFSClone,
                        chunkSize: chunkSize,
                        chunkDelay: chunkDelay,
                        startTime: startTime,
                        totalBytes: totalBytes,
                        totalItems: totalItems,
                        bytesDone: &bytesDone,
                        itemsDone: &itemsDone,
                        report: report
                    )
                }
                itemsDone += 1
                await report(
                    bytesDone,
                    totalBytes,
                    itemsDone,
                    totalItems,
                    source.lastPathComponent,
                    Self.computeSpeed(bytesDone: bytesDone, since: startTime)
                )
            } catch is CancellationError {
                try? fm.removeItem(at: destination)
                throw CancellationError()
            }
            return
        }

        // Symlink handling
        let values = try? source.resourceValues(forKeys: [.isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey])
        if values?.isSymbolicLink == true {
            let linkDest = try fm.destinationOfSymbolicLink(atPath: source.path)
            try fm.createSymbolicLink(atPath: destination.path, withDestinationPath: linkDest)
            itemsDone += 1
            await report(
                bytesDone,
                totalBytes,
                itemsDone,
                totalItems,
                source.lastPathComponent,
                Self.computeSpeed(bytesDone: bytesDone, since: startTime)
            )
            return
        }

        // Fast path on same APFS volume: copy-on-write clone
        if useAPFSClone {
            let cloneResult = Darwin.copyfile(
                source.path,
                destination.path,
                nil,
                copyfile_flags_t(COPYFILE_ALL | COPYFILE_CLONE)
            )
            if cloneResult == 0 {
                bytesDone += Int64(values?.fileSize ?? 0)
                itemsDone += 1
                await report(
                    bytesDone,
                    totalBytes,
                    itemsDone,
                    totalItems,
                    source.lastPathComponent,
                    Self.computeSpeed(bytesDone: bytesDone, since: startTime)
                )
                return
            }
            try? fm.removeItem(at: destination)
        }

        // Streaming copy with progress and cancellation cleanup
        try await copyFileStreaming(
            from: source,
            to: destination,
            modificationDate: values?.contentModificationDate,
            chunkSize: chunkSize,
            chunkDelay: chunkDelay,
            startTime: startTime,
            totalBytes: totalBytes,
            totalItems: totalItems,
            bytesDone: &bytesDone,
            itemsDone: &itemsDone,
            report: report
        )
    }

    private static func copyFileStreaming(
        from source: URL,
        to destination: URL,
        modificationDate: Date?,
        chunkSize: Int,
        chunkDelay: Duration?,
        startTime: Date,
        totalBytes: Int64,
        totalItems: Int,
        bytesDone: inout Int64,
        itemsDone: inout Int,
        report: ProgressReporter
    ) async throws {
        let fm = FileManager.default
        let reader = try FileHandle(forReadingFrom: source)
        guard fm.createFile(atPath: destination.path, contents: nil) else {
            try? reader.close()
            throw CocoaError(.fileWriteUnknown)
        }

        let writer: FileHandle
        do {
            writer = try FileHandle(forWritingTo: destination)
        } catch {
            try? reader.close()
            try? fm.removeItem(at: destination)
            throw error
        }

        var lastReportTime = Date.distantPast
        do {
            while true {
                try Task.checkCancellation()
                let chunk: Data? = try autoreleasepool {
                    try reader.read(upToCount: chunkSize)
                }
                guard let chunk, !chunk.isEmpty else {
                    break
                }
                try Task.checkCancellation()
                try writer.write(contentsOf: chunk)
                bytesDone += Int64(chunk.count)

                let now = Date()
                if now.timeIntervalSince(lastReportTime) >= 0.05 || bytesDone >= totalBytes {
                    lastReportTime = now
                    await report(
                        bytesDone,
                        totalBytes,
                        itemsDone,
                        totalItems,
                        source.lastPathComponent,
                        Self.computeSpeed(bytesDone: bytesDone, since: startTime)
                    )
                }

                if let chunkDelay {
                    try await Task.sleep(for: chunkDelay)
                }
            }
            try writer.close()
            try reader.close()
        } catch {
            try? writer.close()
            try? reader.close()
            try? fm.removeItem(at: destination)
            throw error
        }

        if let modificationDate {
            try? fm.setAttributes([.modificationDate: modificationDate], ofItemAtPath: destination.path)
        }
        itemsDone += 1
        await report(
            bytesDone,
            totalBytes,
            itemsDone,
            totalItems,
            source.lastPathComponent,
            Self.computeSpeed(bytesDone: bytesDone, since: startTime)
        )
    }

    private static func isDirectoryWithoutFollowingSymlink(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        return values?.isDirectory == true && values?.isSymbolicLink != true
    }
}
