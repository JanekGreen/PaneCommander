import Foundation
import Testing
@testable import PaneCommander

@Suite("Phase4FileOperationsTests")
struct Phase4FileOperationsTests {
    private static func makeTempDirectory() throws -> URL {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("PaneCommanderPhase4-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.standardizedFileURL
    }

    @Test("APFS copy (file + directory tree) and move on same volume")
    func copyAndMoveSameVolume() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let src = root.appendingPathComponent("src", isDirectory: true)
        let dst = root.appendingPathComponent("dst", isDirectory: true)
        try FileManager.default.createDirectory(at: src, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dst, withIntermediateDirectories: true)

        let fileA = src.appendingPathComponent("hello.txt")
        try Data("hello apfs".utf8).write(to: fileA)

        let nestedDir = src.appendingPathComponent("Folder", isDirectory: true)
        let nestedChild = nestedDir.appendingPathComponent("child.md")
        try FileManager.default.createDirectory(at: nestedDir, withIntermediateDirectories: true)
        try Data("# Child".utf8).write(to: nestedChild)

        let queue = FileOperationQueue(copyStrategy: .automatic, uiVisibilityDelay: .milliseconds(300))

        // Copy file + folder tree
        let copyID = await queue.enqueue(kind: .copy, sourceURLs: [fileA, nestedDir], destinationDirectory: dst)
        await queue.waitUntilIdle()

        let copyJob = try #require(await queue.snapshot().first { $0.id == copyID })
        #expect(copyJob.status == .completed)
        #expect(FileManager.default.fileExists(atPath: fileA.path))
        #expect(FileManager.default.fileExists(atPath: dst.appendingPathComponent("hello.txt").path))
        #expect(try Data(contentsOf: dst.appendingPathComponent("Folder/child.md")) == Data("# Child".utf8))

        // Move file from src to another dir
        let movedDir = root.appendingPathComponent("moved", isDirectory: true)
        try FileManager.default.createDirectory(at: movedDir, withIntermediateDirectories: true)
        let moveID = await queue.enqueue(kind: .move, sourceURLs: [fileA], destinationDirectory: movedDir)
        await queue.waitUntilIdle()

        let moveJob = try #require(await queue.snapshot().first { $0.id == moveID })
        #expect(moveJob.status == .completed)
        #expect(!FileManager.default.fileExists(atPath: fileA.path))
        #expect(try Data(contentsOf: movedDir.appendingPathComponent("hello.txt")) == Data("hello apfs".utf8))
    }

    @Test("Name conflict strategies overwrite, skip, and keepBoth with Polish copy numbering")
    func conflictResolutions() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let src = root.appendingPathComponent("src", isDirectory: true)
        let dst = root.appendingPathComponent("dst", isDirectory: true)
        try FileManager.default.createDirectory(at: src, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dst, withIntermediateDirectories: true)

        let srcFile = src.appendingPathComponent("report.txt")
        let dstFile = dst.appendingPathComponent("report.txt")
        try Data("NEW".utf8).write(to: srcFile)
        try Data("OLD".utf8).write(to: dstFile)

        let conflicts = FileOperationHelpers.detectConflicts(sources: [srcFile], destinationDirectory: dst)
        #expect(conflicts == ["report.txt"])

        let queue = FileOperationQueue()

        // Skip keeps OLD
        await queue.enqueue(kind: .copy, sourceURLs: [srcFile], destinationDirectory: dst, conflictResolution: .skip)
        await queue.waitUntilIdle()
        #expect(try Data(contentsOf: dstFile) == Data("OLD".utf8))

        // KeepBoth creates localized copy suffixes (e.g. "report (copy).txt" / "report (kopia).txt")
        let suffix1 = FileOperationHelpers.copySuffix(attempt: 1)
        let suffix2 = FileOperationHelpers.copySuffix(attempt: 2)
        await queue.enqueue(kind: .copy, sourceURLs: [srcFile], destinationDirectory: dst, conflictResolution: .keepBoth)
        await queue.waitUntilIdle()
        #expect(try Data(contentsOf: dst.appendingPathComponent("report\(suffix1).txt")) == Data("NEW".utf8))
        #expect(try Data(contentsOf: dstFile) == Data("OLD".utf8))

        await queue.enqueue(kind: .copy, sourceURLs: [srcFile], destinationDirectory: dst, conflictResolution: .keepBoth)
        await queue.waitUntilIdle()
        #expect(try Data(contentsOf: dst.appendingPathComponent("report\(suffix2).txt")) == Data("NEW".utf8))

        // Overwrite replaces OLD with NEW
        await queue.enqueue(kind: .copy, sourceURLs: [srcFile], destinationDirectory: dst, conflictResolution: .overwrite)
        await queue.waitUntilIdle()
        #expect(try Data(contentsOf: dstFile) == Data("NEW".utf8))
    }

    @Test("Copying or moving a directory into itself fails safely without data loss")
    func preventRecursiveCopyIntoSelf() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let parent = root.appendingPathComponent("Parent", isDirectory: true)
        let child = parent.appendingPathComponent("Child", isDirectory: true)
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
        try Data("keep".utf8).write(to: child.appendingPathComponent("data.txt"))

        let queue = FileOperationQueue()
        let jobID = await queue.enqueue(kind: .copy, sourceURLs: [parent], destinationDirectory: child)
        await queue.waitUntilIdle()

        let job = try #require(await queue.snapshot().first { $0.id == jobID })
        if case .failed = job.status {
            #expect(job.visibleInUI)
        } else {
            Issue.record("Expected job to fail when copying directory into itself, got \(job.status)")
        }
        #expect(FileManager.default.fileExists(atPath: child.appendingPathComponent("data.txt").path))
    }

    @Test("Streaming copy reports full byte progress and preserves exact file contents")
    func streamingCopyProgress() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let src = root.appendingPathComponent("big.bin")
        let dstDir = root.appendingPathComponent("dst", isDirectory: true)
        try FileManager.default.createDirectory(at: dstDir, withIntermediateDirectories: true)

        let size = 3 * 1024 * 1024 // 3 MB
        let payload = Data(repeating: 0x5A, count: size)
        try payload.write(to: src)

        let queue = FileOperationQueue(copyStrategy: .forceStreaming, chunkSize: 512 * 1024)
        let jobID = await queue.enqueue(kind: .copy, sourceURLs: [src], destinationDirectory: dstDir)
        await queue.waitUntilIdle()

        let job = try #require(await queue.snapshot().first { $0.id == jobID })
        #expect(job.status == .completed)
        #expect(job.bytesTotal == Int64(size))
        #expect(job.bytesCompleted == Int64(size))
        #expect(job.progress == 1.0)
        #expect(try Data(contentsOf: dstDir.appendingPathComponent("big.bin")) == payload)
    }

    @Test("Cancelling in-flight streaming move removes partial destination and preserves source")
    func cancelInFlightMoveCleansUpDestination() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let src = root.appendingPathComponent("movie.bin")
        let dstDir = root.appendingPathComponent("dst", isDirectory: true)
        try FileManager.default.createDirectory(at: dstDir, withIntermediateDirectories: true)

        let size = 4 * 1024 * 1024 // 4 MB
        try Data(repeating: 0x7E, count: size).write(to: src)

        let queue = FileOperationQueue(
            copyStrategy: .forceStreaming,
            chunkSize: 256 * 1024,
            uiVisibilityDelay: .milliseconds(40),
            chunkDelayForTesting: .milliseconds(20)
        )

        let jobID = await queue.enqueue(kind: .move, sourceURLs: [src], destinationDirectory: dstDir)
        // Wait until the job is visible in UI (also proves slow-job threshold activates visibleInUI).
        var becameVisible = false
        for _ in 0..<40 {
            if let current = await queue.snapshot().first(where: { $0.id == jobID }), current.visibleInUI {
                becameVisible = true
                break
            }
            try await Task.sleep(for: .milliseconds(15))
        }
        #expect(becameVisible)

        await queue.cancelJob(id: jobID)
        await queue.waitUntilIdle()

        let job = try #require(await queue.snapshot().first { $0.id == jobID })
        #expect(job.status == .cancelled)
        #expect(FileManager.default.fileExists(atPath: src.path))
        #expect(!FileManager.default.fileExists(atPath: dstDir.appendingPathComponent("movie.bin").path))
    }

    @Test("Fast operation completes silently without triggering visibleInUI")
    func fastOperationStaysSilent() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let src = root.appendingPathComponent("tiny.txt")
        let dstDir = root.appendingPathComponent("dst", isDirectory: true)
        try FileManager.default.createDirectory(at: dstDir, withIntermediateDirectories: true)
        try Data("ok".utf8).write(to: src)

        let queue = FileOperationQueue(uiVisibilityDelay: .milliseconds(300))
        let jobID = await queue.enqueue(kind: .copy, sourceURLs: [src], destinationDirectory: dstDir)
        await queue.waitUntilIdle()

        let job = try #require(await queue.snapshot().first { $0.id == jobID })
        #expect(job.status == .completed)
        #expect(!job.visibleInUI)
    }

    @MainActor
    @Test("Create folder/file, rename validation, permanent delete, and actionTargets resolution")
    func createRenameDeleteAndTargets() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        // Create directory & empty file
        let createdDir = try FileOperationHelpers.createDirectory(named: "NowyFolder", in: root)
        let createdFile = try FileOperationHelpers.createEmptyFile(named: "notes.txt", in: root)
        #expect(FileSystemService.isExistingDirectory(at: createdDir))
        #expect(FileManager.default.fileExists(atPath: createdFile.path))

        // Invalid names and duplicates
        #expect(throws: FileMutationError.invalidName("bad/name")) {
            _ = try FileOperationHelpers.createDirectory(named: "bad/name", in: root)
        }
        #expect(throws: FileMutationError.alreadyExists("NowyFolder")) {
            _ = try FileOperationHelpers.createDirectory(named: "NowyFolder", in: root)
        }

        // Rename item
        let renamedFile = try FileOperationHelpers.renameItem(at: createdFile, to: "renamed.md")
        #expect(!FileManager.default.fileExists(atPath: createdFile.path))
        #expect(FileManager.default.fileExists(atPath: renamedFile.path))

        // Rename collision fails
        #expect(throws: FileMutationError.alreadyExists("NowyFolder")) {
            _ = try FileOperationHelpers.renameItem(at: renamedFile, to: "NowyFolder")
        }

        // actionTargets: skips "..", prefers marked URLs over cursor
        let appState = AppState(
            leftInitialURL: root,
            rightInitialURL: root,
            watcherFactory: { nil },
            bookmarksStore: NullBookmarksStore(),
            autoLoad: false
        )
        await appState.leftPane.activeTab.loadNow()
        appState.leftPane.activeTab.cursorIndex = 0 // ".."
        #expect(appState.actionTargets(in: .left).isEmpty)

        appState.leftPane.activeTab.cursorIndex = 1 // NowyFolder
        #expect(appState.actionTargets(in: .left).map(\.name) == ["NowyFolder"])

        appState.leftPane.activeTab.markedURLs = [renamedFile]
        #expect(appState.actionTargets(in: .left).map(\.name) == ["renamed.md"])

        // Permanent delete via queue
        let deleteID = await appState.operationQueue.enqueue(kind: .deletePermanently, sourceURLs: [renamedFile, createdDir])
        await appState.operationQueue.waitUntilIdle()
        let deleteJob = try #require(await appState.operationQueue.snapshot().first { $0.id == deleteID })
        #expect(deleteJob.status == .completed)
        #expect(!FileManager.default.fileExists(atPath: renamedFile.path))
        #expect(!FileManager.default.fileExists(atPath: createdDir.path))
    }

    @Test("Regression: copying nested directory tree exceeding 10ms triggers no exclusivity crash")
    func copyNestedTreeOver10msNoExclusivityCrash() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let src = root.appendingPathComponent("srcTree", isDirectory: true)
        let dstAuto = root.appendingPathComponent("dstAuto", isDirectory: true)
        let dstStream = root.appendingPathComponent("dstStream", isDirectory: true)
        try FileManager.default.createDirectory(at: dstAuto, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dstStream, withIntermediateDirectories: true)

        var deepDir = src
        for level in 0..<4 {
            deepDir = deepDir.appendingPathComponent("level\(level)", isDirectory: true)
            try FileManager.default.createDirectory(at: deepDir, withIntermediateDirectories: true)
            for idx in 0..<15 {
                try Data(repeating: UInt8(level * 20 + idx), count: 8 * 1024)
                    .write(to: deepDir.appendingPathComponent("file_\(idx).bin"))
            }
        }

        // 1) Automatic APFS clone path over a nested directory tree (exceeds 10ms threshold)
        let autoQueue = FileOperationQueue(copyStrategy: .automatic)
        let autoID = await autoQueue.enqueue(kind: .copy, sourceURLs: [src], destinationDirectory: dstAuto)
        await autoQueue.waitUntilIdle()
        let autoJob = try #require(await autoQueue.snapshot().first { $0.id == autoID })
        #expect(autoJob.status == .completed)
        #expect(autoJob.bytesCompleted == autoJob.bytesTotal)

        // 2) Forced streaming path with per-chunk delay guaranteeing elapsed > 0.01s and bytesDone > 0
        let streamQueue = FileOperationQueue(
            copyStrategy: .forceStreaming,
            chunkSize: 64 * 1024,
            chunkDelayForTesting: .milliseconds(2)
        )
        let streamID = await streamQueue.enqueue(kind: .copy, sourceURLs: [src], destinationDirectory: dstStream)
        await streamQueue.waitUntilIdle()
        let streamJob = try #require(await streamQueue.snapshot().first { $0.id == streamID })
        #expect(streamJob.status == .completed)
        #expect(streamJob.bytesCompleted == streamJob.bytesTotal)
    }

    @Test("DragDropPolicy resolves native macOS move/copy semantics and guards invalid drops")
    func dragDropPolicyResolution() {
        let dirA = URL(fileURLWithPath: "/tmp/a", isDirectory: true)
        let dirB = URL(fileURLWithPath: "/tmp/b", isDirectory: true)
        let fileInA = dirA.appendingPathComponent("file.txt")
        let subOfDirA = dirA.appendingPathComponent("sub", isDirectory: true)

        // Same volume default = move; Option = copy
        #expect(DragDropPolicy.resolveOperation(
            sourceURLs: [fileInA], destinationDirectory: dirB,
            optionPressed: false, commandPressed: false,
            allowsCopy: true, allowsMove: true,
            isSameVolume: { _, _ in true }, isDirectory: { _ in false }
        ) == .move)
        #expect(DragDropPolicy.resolveOperation(
            sourceURLs: [fileInA], destinationDirectory: dirB,
            optionPressed: true, commandPressed: false,
            allowsCopy: true, allowsMove: true,
            isSameVolume: { _, _ in true }, isDirectory: { _ in false }
        ) == .copy)

        // Cross volume default = copy; Command = move
        #expect(DragDropPolicy.resolveOperation(
            sourceURLs: [fileInA], destinationDirectory: dirB,
            optionPressed: false, commandPressed: false,
            allowsCopy: true, allowsMove: true,
            isSameVolume: { _, _ in false }, isDirectory: { _ in false }
        ) == .copy)
        #expect(DragDropPolicy.resolveOperation(
            sourceURLs: [fileInA], destinationDirectory: dirB,
            optionPressed: false, commandPressed: true,
            allowsCopy: true, allowsMove: true,
            isSameVolume: { _, _ in false }, isDirectory: { _ in false }
        ) == .move)

        // Same directory: move rejected, Option-copy allowed
        #expect(DragDropPolicy.resolveOperation(
            sourceURLs: [fileInA], destinationDirectory: dirA,
            optionPressed: false, commandPressed: false,
            allowsCopy: true, allowsMove: true,
            isSameVolume: { _, _ in true }, isDirectory: { _ in false }
        ) == nil)
        #expect(DragDropPolicy.resolveOperation(
            sourceURLs: [fileInA], destinationDirectory: dirA,
            optionPressed: true, commandPressed: false,
            allowsCopy: true, allowsMove: true,
            isSameVolume: { _, _ in true }, isDirectory: { _ in false }
        ) == .copy)

        // Folder into self or descendant rejected (both move and copy)
        #expect(DragDropPolicy.resolveOperation(
            sourceURLs: [dirA], destinationDirectory: dirA,
            optionPressed: true, commandPressed: false,
            allowsCopy: true, allowsMove: true,
            isSameVolume: { _, _ in true }, isDirectory: { _ in true }
        ) == nil)
        #expect(DragDropPolicy.resolveOperation(
            sourceURLs: [dirA], destinationDirectory: subOfDirA,
            optionPressed: false, commandPressed: false,
            allowsCopy: true, allowsMove: true,
            isSameVolume: { _, _ in true }, isDirectory: { _ in true }
        ) == nil)
    }

    @MainActor
    @Test("AppState.requestDropTransfer handles subfolder move, marks, conflicts, archive and search guards")
    func appStateDropTransferBehavior() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let srcDir = root.appendingPathComponent("src", isDirectory: true)
        let dstDir = root.appendingPathComponent("dst", isDirectory: true)
        let subDir = dstDir.appendingPathComponent("sub", isDirectory: true)
        try FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: subDir, withIntermediateDirectories: true)

        let fileA = srcDir.appendingPathComponent("alpha.txt")
        let conflictFile = srcDir.appendingPathComponent("dup.txt")
        let existingDup = dstDir.appendingPathComponent("dup.txt")
        try Data("alpha".utf8).write(to: fileA)
        try Data("new".utf8).write(to: conflictFile)
        try Data("old".utf8).write(to: existingDup)

        let appState = AppState(
            leftInitialURL: srcDir,
            rightInitialURL: dstDir,
            watcherFactory: { nil },
            bookmarksStore: NullBookmarksStore(),
            autoLoad: false
        )
        await appState.leftPane.activeTab.loadNow()
        await appState.rightPane.activeTab.loadNow()

        // 1. Internal move into subfolder clears source marks
        appState.leftPane.activeTab.markedURLs = [fileA]
        let moved = appState.requestDropTransfer(
            sourceURLs: [fileA],
            destinationDirectory: subDir,
            kind: .move,
            sourceSide: .left,
            destinationSide: .right
        )
        #expect(moved)
        #expect(appState.leftPane.activeTab.markedURLs.isEmpty)
        try await Task.sleep(for: .milliseconds(100))
        await appState.operationQueue.waitUntilIdle()
        #expect(!FileManager.default.fileExists(atPath: fileA.path))
        #expect(FileManager.default.fileExists(atPath: subDir.appendingPathComponent("alpha.txt").path))

        // 2. External drop with conflict preserves PaneCommander marks and keeps both on resolution
        let keepMark = conflictFile
        appState.leftPane.activeTab.markedURLs = [keepMark]
        let accepted = appState.requestDropTransfer(
            sourceURLs: [conflictFile],
            destinationDirectory: dstDir,
            kind: .copy,
            sourceSide: nil,
            destinationSide: .right
        )
        #expect(accepted)
        #expect(appState.transferConflictPrompt?.sourceSide == nil)
        #expect(appState.transferConflictPrompt?.conflictingNames == ["dup.txt"])
        appState.confirmTransferWithResolution(.keepBoth)
        #expect(appState.leftPane.activeTab.markedURLs == [keepMark])
        try await Task.sleep(for: .milliseconds(100))
        await appState.operationQueue.waitUntilIdle()
        let dstNames = try FileManager.default.contentsOfDirectory(atPath: dstDir.path)
        #expect(dstNames.count >= 3) // sub, dup.txt, dup (copy).txt

        // 3. Reject drops into archive and search-results panes
        appState.rightPane.activeTab.archiveLocation = ArchiveLocation(
            archiveURL: root.appendingPathComponent("test.zip"),
            innerPath: ""
        )
        #expect(!appState.requestDropTransfer(
            sourceURLs: [conflictFile], destinationDirectory: dstDir,
            kind: .copy, sourceSide: .left, destinationSide: .right
        ))
        appState.rightPane.activeTab.archiveLocation = nil

        appState.rightPane.activeTab.searchResultsState = SearchResultsState(
            rootURL: dstDir, query: "dup", isSearching: false, reachedLimit: false, maxResults: 200
        )
        #expect(!appState.requestDropTransfer(
            sourceURLs: [conflictFile], destinationDirectory: dstDir,
            kind: .copy, sourceSide: .left, destinationSide: .right
        ))
    }
}
