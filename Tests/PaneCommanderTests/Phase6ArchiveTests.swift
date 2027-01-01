import Foundation
import Testing
@testable import PaneCommander

@Suite("Phase6ArchiveTests")
struct Phase6ArchiveTests {
    private static func makeTempDirectory() throws -> URL {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("PaneCommanderPhase6-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.standardizedFileURL
    }

    // MARK: - Deterministic Pure-Swift RAR5 Stored-Method Archive Builder

    private struct Rar5BuildItem {
        let path: String
        let isDirectory: Bool
        let data: Data
        let mtime: UInt32
    }

    private static let crc32Table: [UInt32] = {
        (0..<256).map { i -> UInt32 in
            var c = UInt32(i)
            for _ in 0..<8 {
                c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
            }
            return c
        }
    }()

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            let idx = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = crc32Table[idx] ^ (crc >> 8)
        }
        return crc ^ 0xFFFF_FFFF
    }

    private static func appendVint(_ value: UInt64, to data: inout Data) {
        var v = value
        repeat {
            var byte = UInt8(v & 0x7F)
            v >>= 7
            if v != 0 {
                byte |= 0x80
            }
            data.append(byte)
        } while v != 0
    }

    private static func appendUInt32LE(_ value: UInt32, to data: inout Data) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func appendRar5Header(body: Data, to output: inout Data) {
        var framed = Data()
        appendVint(UInt64(body.count), to: &framed)
        framed.append(body)
        appendUInt32LE(crc32(framed), to: &output)
        output.append(framed)
    }

    private static func buildRar5Archive(items: [Rar5BuildItem], to url: URL) throws {
        var archive = Data([0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x01, 0x00])

        // Main archive header (type 1)
        var mainBody = Data()
        appendVint(1, to: &mainBody) // headerType = Main
        appendVint(0, to: &mainBody) // headerFlags
        appendVint(0, to: &mainBody) // archiveFlags
        appendRar5Header(body: mainBody, to: &archive)

        // File / Directory headers (type 2)
        for item in items {
            let payload = item.isDirectory ? Data() : item.data
            let nameBytes = Data(item.path.utf8)

            var body = Data()
            appendVint(2, to: &body) // headerType = File
            let headerFlags: UInt64 = 0x02 // data area present (required by libarchive/bsdtar even when 0 bytes)
            appendVint(headerFlags, to: &body)
            appendVint(UInt64(payload.count), to: &body) // dataSize

            var fileFlags: UInt64 = 0x02 | 0x04 // mtime + CRC32 present
            if item.isDirectory {
                fileFlags |= 0x01
            }
            appendVint(fileFlags, to: &body)
            appendVint(UInt64(payload.count), to: &body) // unpackedSize
            let attrs: UInt64 = item.isDirectory ? 0o040755 : 0o100644
            appendVint(attrs, to: &body) // POSIX mode (hostOS = 1 Unix)
            appendUInt32LE(item.mtime, to: &body) // mtime
            appendUInt32LE(crc32(payload), to: &body) // dataCRC
            appendVint(0, to: &body) // compressionInfo: v5.0, store (0), non-solid
            appendVint(1, to: &body) // hostOS = Unix
            appendVint(UInt64(nameBytes.count), to: &body)
            body.append(nameBytes)

            appendRar5Header(body: body, to: &archive)
            if !payload.isEmpty {
                archive.append(payload)
            }
        }

        // End of archive header (type 5)
        var endBody = Data()
        appendVint(5, to: &endBody)
        appendVint(0, to: &endBody)
        appendVint(0, to: &endBody)
        appendRar5Header(body: endBody, to: &archive)

        try archive.write(to: url)
    }

    // MARK: - ZIP Tests

    @Test("Pack to ZIP and pure-Swift Central Directory reader handle UTF-8 Polish names, nested folders, and hidden files")
    func packAndListCentralDirectory() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let srcDir = root.appendingPathComponent("src", isDirectory: true)
        let subDir = srcDir.appendingPathComponent("Podkatalog", isDirectory: true)
        try FileManager.default.createDirectory(at: subDir, withIntermediateDirectories: true)

        let polishFile = srcDir.appendingPathComponent("zażółć.txt")
        let nestedFile = subDir.appendingPathComponent("notatka.md")
        let hiddenFile = srcDir.appendingPathComponent(".hidden")
        try Data("gęślą jaźń".utf8).write(to: polishFile)
        try Data("# Notatka".utf8).write(to: nestedFile)
        try Data("secret".utf8).write(to: hiddenFile)

        let zipURL = root.appendingPathComponent("test.zip")
        try await ArchiveService.packToZip(sources: [polishFile, subDir, hiddenFile], destinationZipURL: zipURL)
        #expect(FileManager.default.fileExists(atPath: zipURL.path))

        let rootEntries = try ArchiveService.listDirectory(in: zipURL, innerPath: "")
        let rootNames = Set(rootEntries.map(\.name))
        #expect(rootNames == Set(["zażółć.txt", "Podkatalog", ".hidden"]))

        let byName = Dictionary(uniqueKeysWithValues: rootEntries.map { ($0.name, $0) })
        #expect(byName["Podkatalog"]?.isDirectory == true)
        #expect(byName["zażółć.txt"]?.isDirectory == false)
        #expect(byName["zażółć.txt"]?.size == Int64(Data("gęślą jaźń".utf8).count))
        #expect(byName[".hidden"]?.isHidden == true)

        let subEntries = try ArchiveService.listDirectory(in: zipURL, innerPath: "Podkatalog")
        #expect(subEntries.map(\.name) == ["notatka.md"])
        #expect(subEntries[0].archiveEntryPath == "Podkatalog/notatka.md")
    }

    @MainActor
    @Test("Virtual archive navigation enters zip, descends into subfolder, returns to root, and exits with cursor on zip file")
    func virtualArchiveNavigationAndBreadcrumbs() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let subDir = root.appendingPathComponent("Docs", isDirectory: true)
        try FileManager.default.createDirectory(at: subDir, withIntermediateDirectories: true)
        try Data("spec".utf8).write(to: subDir.appendingPathComponent("spec.md"))
        let zipURL = root.appendingPathComponent("bundle.zip")
        try await ArchiveService.packToZip(sources: [subDir], destinationZipURL: zipURL)

        let tab = TabState(initialURL: root, watcher: nil)
        await tab.loadNow()

        // Enter archive root
        await tab.loadArchiveNow(at: zipURL, innerPath: "")
        #expect(tab.isInsideArchive)
        #expect(tab.displayTitle == "bundle.zip")
        #expect(tab.visibleEntries.map(\.name) == ["..", "Docs"])

        // Enter virtual subdirectory
        await tab.loadArchiveNow(at: zipURL, innerPath: "Docs")
        #expect(tab.displayTitle == "Docs")
        #expect(tab.visibleEntries.map(\.name) == ["..", "spec.md"])

        // Verify breadcrumb segments span disk path -> zip boundary -> inner folder
        let loc = try #require(tab.archiveLocation)
        let segments = PathResolver.archiveSegments(for: loc)
        #expect(segments.contains(where: { $0.isArchiveBoundary && $0.title == "bundle.zip" }))
        #expect(segments.last?.title == "Docs")

        // Exit virtual subdir back to archive root with cursor on "Docs"
        let backToRoot = await tab.navigateToParentNow()
        #expect(backToRoot)
        #expect(tab.archiveLocation?.isArchiveRoot == true)
        #expect(tab.currentEntry?.name == "Docs")

        // Exit archive root back to disk with cursor on "bundle.zip"
        let backToDisk = await tab.navigateToParentNow()
        #expect(backToDisk)
        #expect(!tab.isInsideArchive)
        #expect(tab.currentURL == root)
        #expect(tab.currentEntry?.name == "bundle.zip")
    }

    @Test("FileOperationQueue unpackArchive (⌥F9) extracts entire ZIP with UTF-8 names intact")
    func unpackFullArchiveViaQueue() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let srcDir = root.appendingPathComponent("src", isDirectory: true)
        try FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)
        let file = srcDir.appendingPathComponent("zażółć.txt")
        let payload = Data("Treść archiwum".utf8)
        try payload.write(to: file)

        let zipURL = root.appendingPathComponent("paczka.zip")
        let queue = FileOperationQueue()
        let packID = await queue.enqueuePackZip(sourceURLs: [file], destinationZipURL: zipURL)
        await queue.waitUntilIdle()
        let packJob = try #require(await queue.snapshot().first { $0.id == packID })
        #expect(packJob.status == .completed)
        #expect(FileManager.default.fileExists(atPath: zipURL.path))

        let outDir = root.appendingPathComponent("out/paczka", isDirectory: true)
        let unpackID = await queue.enqueueUnpackArchive(archiveURL: zipURL, destinationDirectory: outDir)
        await queue.waitUntilIdle()
        let unpackJob = try #require(await queue.snapshot().first { $0.id == unpackID })
        #expect(unpackJob.status == .completed)
        #expect(try Data(contentsOf: outDir.appendingPathComponent("zażółć.txt")) == payload)
    }

    @Test("extractArchiveEntries (F5) extracts nested ZIP entry directly and respects skip/keepBoth/overwrite")
    func extractEntriesWithConflicts() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let srcDir = root.appendingPathComponent("src", isDirectory: true)
        let nestedDir = srcDir.appendingPathComponent("Sub", isDirectory: true)
        let destDir = root.appendingPathComponent("dest", isDirectory: true)
        try FileManager.default.createDirectory(at: nestedDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)

        let nestedFile = nestedDir.appendingPathComponent("data.txt")
        try Data("FROM_ZIP".utf8).write(to: nestedFile)

        let zipURL = root.appendingPathComponent("archive.zip")
        try await ArchiveService.packToZip(sources: [nestedDir], destinationZipURL: zipURL)

        let queue = FileOperationQueue()
        // Initial extract places data.txt directly in destDir (no extra Sub/ wrapper)
        await queue.enqueueExtractArchiveEntries(
            archiveURL: zipURL,
            entryPaths: ["Sub/data.txt"],
            destinationDirectory: destDir,
            conflictResolution: .overwrite
        )
        await queue.waitUntilIdle()
        let extractedFile = destDir.appendingPathComponent("data.txt")
        #expect(try Data(contentsOf: extractedFile) == Data("FROM_ZIP".utf8))

        // First test skip keeps LOCAL
        try Data("LOCAL".utf8).write(to: extractedFile)
        await queue.enqueueExtractArchiveEntries(
            archiveURL: zipURL,
            entryPaths: ["Sub/data.txt"],
            destinationDirectory: destDir,
            conflictResolution: .skip
        )
        await queue.waitUntilIdle()
        #expect(try Data(contentsOf: extractedFile) == Data("LOCAL".utf8))

        // keepBoth preserves LOCAL and creates localized copy filename
        let copySuffix = FileOperationHelpers.copySuffix(attempt: 1)
        await queue.enqueueExtractArchiveEntries(
            archiveURL: zipURL,
            entryPaths: ["Sub/data.txt"],
            destinationDirectory: destDir,
            conflictResolution: .keepBoth
        )
        await queue.waitUntilIdle()
        #expect(try Data(contentsOf: extractedFile) == Data("LOCAL".utf8))
        #expect(try Data(contentsOf: destDir.appendingPathComponent("data\(copySuffix).txt")) == Data("FROM_ZIP".utf8))

        // overwrite replaces LOCAL with FROM_ZIP
        await queue.enqueueExtractArchiveEntries(
            archiveURL: zipURL,
            entryPaths: ["Sub/data.txt"],
            destinationDirectory: destDir,
            conflictResolution: .overwrite
        )
        await queue.waitUntilIdle()
        #expect(try Data(contentsOf: extractedFile) == Data("FROM_ZIP".utf8))
    }

    @MainActor
    @Test("Read-only guards block mutating operations inside ZIP archive")
    func readOnlyGuardsInsideArchive() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let file = root.appendingPathComponent("doc.txt")
        try Data("ro".utf8).write(to: file)
        let zipURL = root.appendingPathComponent("ro.zip")
        try await ArchiveService.packToZip(sources: [file], destinationZipURL: zipURL)

        let appState = AppState(
            leftInitialURL: root,
            rightInitialURL: root,
            watcherFactory: { nil },
            bookmarksStore: NullBookmarksStore(),
            autoLoad: false
        )
        await appState.leftPane.activeTab.loadArchiveNow(at: zipURL, innerPath: "")
        appState.leftPane.activeTab.cursorIndex = 1 // doc.txt

        appState.requestNewItem(isFile: false)
        #expect(appState.newItemPrompt == nil)
        #expect(appState.toastMessage != nil)

        appState.toastMessage = nil
        appState.requestInlineRename()
        #expect(appState.leftPane.renamingURL == nil)
        #expect(appState.toastMessage != nil)

        appState.toastMessage = nil
        appState.requestDelete(permanentOnly: false)
        #expect(appState.deletePrompt == nil)
        #expect(appState.toastMessage != nil)

        appState.toastMessage = nil
        appState.requestTransfer(kind: .move)
        #expect(appState.toastMessage != nil)

        #expect(appState.quickLookTargetURL() == nil)
    }

    // MARK: - RAR5 Tests (Bundled unar/lsar + bsdtar fallback)

    @Test("Bundled unar and lsar tools resolve from Bundle.module and are executable")
    func bundledUnarAndLsarResolve() throws {
        let unarURL = try #require(ArchiveService.resolveTool(named: "unar"))
        let lsarURL = try #require(ArchiveService.resolveTool(named: "lsar"))
        #expect(FileManager.default.isExecutableFile(atPath: unarURL.path))
        #expect(FileManager.default.isExecutableFile(atPath: lsarURL.path))
        #expect(unarURL.path.contains(".bundle"))
        #expect(lsarURL.path.contains(".bundle"))
    }

    @Test("RAR5 listing works with both bundled lsar and bsdtar fallback for UTF-8, brackets, hidden, and nested dirs")
    func rar5ListWithUnarAndBsdtar() throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let mtime: UInt32 = 1_798_820_000
        let rarURL = root.appendingPathComponent("sample.rar")
        try Self.buildRar5Archive(items: [
            Rar5BuildItem(path: "zażółć.txt", isDirectory: false, data: Data("gęślą jaźń".utf8), mtime: mtime),
            Rar5BuildItem(path: "Podkatalog", isDirectory: true, data: Data(), mtime: mtime),
            Rar5BuildItem(path: "Podkatalog/notatka.md", isDirectory: false, data: Data("# Notatka".utf8), mtime: mtime),
            Rar5BuildItem(path: "raport [2027].txt", isDirectory: false, data: Data("raport".utf8), mtime: mtime),
            Rar5BuildItem(path: ".hidden", isDirectory: false, data: Data("secret".utf8), mtime: mtime)
        ], to: rarURL)

        let expectedRootNames = Set(["zażółć.txt", "Podkatalog", "raport [2027].txt", ".hidden"])

        for backend in [ArchiveBackend.unar, ArchiveBackend.bsdtar] {
            let rootEntries = try ArchiveService.listDirectory(in: rarURL, innerPath: "", backend: backend)
            #expect(Set(rootEntries.map(\.name)) == expectedRootNames)

            let byName = Dictionary(uniqueKeysWithValues: rootEntries.map { ($0.name, $0) })
            #expect(byName["Podkatalog"]?.isDirectory == true)
            #expect(byName["zażółć.txt"]?.isDirectory == false)
            #expect(byName["zażółć.txt"]?.size == Int64(Data("gęślą jaźń".utf8).count))
            #expect(byName["raport [2027].txt"]?.size == Int64(Data("raport".utf8).count))
            #expect(byName[".hidden"]?.isHidden == true)

            let subEntries = try ArchiveService.listDirectory(in: rarURL, innerPath: "Podkatalog", backend: backend)
            #expect(subEntries.map(\.name) == ["notatka.md"])
            #expect(subEntries[0].archiveEntryPath == "Podkatalog/notatka.md")
        }
    }

    @MainActor
    @Test("Virtual RAR navigation enters archive, descends, verifies ArchiveFormat.rar and exits with cursor on .rar file")
    func virtualRarNavigationAndBreadcrumbs() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let rarURL = root.appendingPathComponent("kolekcja.rar")
        try Self.buildRar5Archive(items: [
            Rar5BuildItem(path: "Podkatalog", isDirectory: true, data: Data(), mtime: 1_798_820_000),
            Rar5BuildItem(path: "Podkatalog/notatka.md", isDirectory: false, data: Data("hello".utf8), mtime: 1_798_820_000)
        ], to: rarURL)

        let diskEntry = FileEntry.from(url: rarURL)
        #expect(diskEntry.isArchive)

        let tab = TabState(initialURL: root, watcher: nil)
        await tab.loadNow()

        await tab.loadArchiveNow(at: rarURL, innerPath: "")
        #expect(tab.isInsideArchive)
        #expect(tab.archiveLocation?.format == .rar)
        #expect(tab.displayTitle == "kolekcja.rar")
        #expect(tab.visibleEntries.map(\.name) == ["..", "Podkatalog"])

        await tab.loadArchiveNow(at: rarURL, innerPath: "Podkatalog")
        #expect(tab.displayTitle == "Podkatalog")
        #expect(tab.visibleEntries.map(\.name) == ["..", "notatka.md"])

        let loc = try #require(tab.archiveLocation)
        let segments = PathResolver.archiveSegments(for: loc)
        #expect(segments.contains(where: { $0.isArchiveBoundary && $0.title == "kolekcja.rar" }))
        #expect(segments.last?.title == "Podkatalog")

        let backToRoot = await tab.navigateToParentNow()
        #expect(backToRoot)
        #expect(tab.archiveLocation?.isArchiveRoot == true)
        #expect(tab.currentEntry?.name == "Podkatalog")

        let backToDisk = await tab.navigateToParentNow()
        #expect(backToDisk)
        #expect(!tab.isInsideArchive)
        #expect(tab.currentURL == root)
        #expect(tab.currentEntry?.name == "kolekcja.rar")
    }

    @Test("FileOperationQueue unpackArchive (⌥F9) extracts full RAR5 archive without extra wrapper folder")
    func unpackFullRar5ArchiveViaQueue() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let payload = Data("Treść z archiwum RAR5".utf8)
        let rarURL = root.appendingPathComponent("paczka.rar")
        try Self.buildRar5Archive(items: [
            Rar5BuildItem(path: "zażółć.txt", isDirectory: false, data: payload, mtime: 1_798_820_000),
            Rar5BuildItem(path: "Podkatalog", isDirectory: true, data: Data(), mtime: 1_798_820_000),
            Rar5BuildItem(path: "Podkatalog/info.txt", isDirectory: false, data: Data("nested".utf8), mtime: 1_798_820_000)
        ], to: rarURL)

        let outDir = root.appendingPathComponent("out/paczka", isDirectory: true)
        let queue = FileOperationQueue()
        let jobID = await queue.enqueueUnpackArchive(archiveURL: rarURL, destinationDirectory: outDir)
        await queue.waitUntilIdle()

        let job = try #require(await queue.snapshot().first { $0.id == jobID })
        #expect(job.status == .completed)

        // Confirm no extra wrapper directory was created inside outDir
        let directFile = outDir.appendingPathComponent("zażółć.txt")
        #expect(FileManager.default.fileExists(atPath: directFile.path))
        #expect(try Data(contentsOf: directFile) == payload)
        #expect(try Data(contentsOf: outDir.appendingPathComponent("Podkatalog/info.txt")) == Data("nested".utf8))
        #expect(!FileManager.default.fileExists(atPath: outDir.appendingPathComponent("paczka/zażółć.txt").path))
    }

    @Test("extractArchiveEntries (F5) extracts nested RAR5 entries, bracketed names, conflicts, and supports bsdtar fallback")
    func extractRar5EntriesAndConflicts() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let destDir = root.appendingPathComponent("dest", isDirectory: true)
        let fallbackDestDir = root.appendingPathComponent("dest-bsdtar", isDirectory: true)
        try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: fallbackDestDir, withIntermediateDirectories: true)

        let rarURL = root.appendingPathComponent("archive.rar")
        try Self.buildRar5Archive(items: [
            Rar5BuildItem(path: "Sub", isDirectory: true, data: Data(), mtime: 1_798_820_000),
            Rar5BuildItem(path: "Sub/data.txt", isDirectory: false, data: Data("FROM_RAR".utf8), mtime: 1_798_820_000),
            Rar5BuildItem(path: "raport [2027].txt", isDirectory: false, data: Data("BRACKETS".utf8), mtime: 1_798_820_000)
        ], to: rarURL)

        let queue = FileOperationQueue()
        await queue.enqueueExtractArchiveEntries(
            archiveURL: rarURL,
            entryPaths: ["Sub/data.txt", "raport [2027].txt"],
            destinationDirectory: destDir,
            conflictResolution: .overwrite
        )
        await queue.waitUntilIdle()

        let extractedFile = destDir.appendingPathComponent("data.txt")
        let bracketFile = destDir.appendingPathComponent("raport [2027].txt")
        #expect(try Data(contentsOf: extractedFile) == Data("FROM_RAR".utf8))
        #expect(try Data(contentsOf: bracketFile) == Data("BRACKETS".utf8))

        // skip
        try Data("LOCAL".utf8).write(to: extractedFile)
        await queue.enqueueExtractArchiveEntries(
            archiveURL: rarURL,
            entryPaths: ["Sub/data.txt"],
            destinationDirectory: destDir,
            conflictResolution: .skip
        )
        await queue.waitUntilIdle()
        #expect(try Data(contentsOf: extractedFile) == Data("LOCAL".utf8))

        // keepBoth
        await queue.enqueueExtractArchiveEntries(
            archiveURL: rarURL,
            entryPaths: ["Sub/data.txt"],
            destinationDirectory: destDir,
            conflictResolution: .keepBoth
        )
        await queue.waitUntilIdle()
        #expect(try Data(contentsOf: extractedFile) == Data("LOCAL".utf8))
        let copySuffix = FileOperationHelpers.copySuffix(attempt: 1)
        #expect(try Data(contentsOf: destDir.appendingPathComponent("data\(copySuffix).txt")) == Data("FROM_RAR".utf8))

        // overwrite
        await queue.enqueueExtractArchiveEntries(
            archiveURL: rarURL,
            entryPaths: ["Sub/data.txt"],
            destinationDirectory: destDir,
            conflictResolution: .overwrite
        )
        await queue.waitUntilIdle()
        #expect(try Data(contentsOf: extractedFile) == Data("FROM_RAR".utf8))

        // bsdtar fallback direct extraction
        try await ArchiveService.extractEntries(
            ["Sub/data.txt", "raport [2027].txt"],
            from: rarURL,
            to: fallbackDestDir,
            conflictResolution: .overwrite,
            backend: .bsdtar
        )
        #expect(try Data(contentsOf: fallbackDestDir.appendingPathComponent("data.txt")) == Data("FROM_RAR".utf8))
        #expect(try Data(contentsOf: fallbackDestDir.appendingPathComponent("raport [2027].txt")) == Data("BRACKETS".utf8))
    }

    @MainActor
    @Test("Read-only guards block mutating operations and packZip inside RAR archive")
    func readOnlyGuardsInsideRarArchive() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let rarURL = root.appendingPathComponent("ro.rar")
        try Self.buildRar5Archive(items: [
            Rar5BuildItem(path: "doc.txt", isDirectory: false, data: Data("ro".utf8), mtime: 1_798_820_000)
        ], to: rarURL)

        let appState = AppState(
            leftInitialURL: root,
            rightInitialURL: root,
            watcherFactory: { nil },
            bookmarksStore: NullBookmarksStore(),
            autoLoad: false
        )
        await appState.leftPane.activeTab.loadArchiveNow(at: rarURL, innerPath: "")
        appState.leftPane.activeTab.cursorIndex = 1 // doc.txt

        appState.requestNewItem(isFile: false)
        #expect(appState.newItemPrompt == nil)
        #expect(appState.toastMessage?.contains("RAR") == true)

        appState.toastMessage = nil
        appState.requestInlineRename()
        #expect(appState.leftPane.renamingURL == nil)
        #expect(appState.toastMessage?.contains("RAR") == true)

        appState.toastMessage = nil
        appState.requestDelete(permanentOnly: false)
        #expect(appState.deletePrompt == nil)
        #expect(appState.toastMessage?.contains("RAR") == true)

        appState.toastMessage = nil
        appState.requestTransfer(kind: .move)
        #expect(appState.toastMessage?.contains("RAR") == true)

        appState.toastMessage = nil
        appState.requestPackZip()
        #expect(appState.packArchivePrompt == nil)
        #expect(appState.toastMessage?.contains("RAR") == true)

        #expect(appState.quickLookTargetURL() == nil)
    }

    // MARK: - 7z & tar.gz / tgz Tests

    private static func createArchiveWithBsdtar(
        from sourceDirectory: URL,
        itemNames: [String],
        destinationURL: URL,
        formatArgs: [String]
    ) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/bsdtar")
        process.currentDirectoryURL = sourceDirectory
        process.arguments = formatArgs + ["-cf", destinationURL.path, "--"] + itemNames
        let stderr = Pipe()
        process.standardOutput = Pipe()
        process.standardError = stderr
        try process.run()
        let errData = stderr.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            let msg = String(data: errData, encoding: .utf8) ?? "exit \(process.terminationStatus)"
            throw ArchiveError.processFailed(tool: "bsdtar", message: msg)
        }
    }

    private static func createSampleSourceTree(in root: URL) throws -> (srcDir: URL, names: [String]) {
        let srcDir = root.appendingPathComponent("src", isDirectory: true)
        let subDir = srcDir.appendingPathComponent("Podkatalog", isDirectory: true)
        try FileManager.default.createDirectory(at: subDir, withIntermediateDirectories: true)
        try Data("gęślą jaźń".utf8).write(to: srcDir.appendingPathComponent("zażółć.txt"))
        try Data("# Notatka".utf8).write(to: subDir.appendingPathComponent("notatka.md"))
        try Data("raport".utf8).write(to: srcDir.appendingPathComponent("raport [2027].txt"))
        try Data("secret".utf8).write(to: srcDir.appendingPathComponent(".hidden"))
        return (srcDir, [".hidden", "Podkatalog", "raport [2027].txt", "zażółć.txt"])
    }

    @Test("ArchiveFormat detects 7z, tar.gz, tgz case-insensitively and computes clean archiveStem")
    func archiveFormatDetectionAndStem() throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        #expect(ArchiveFormat.detect(for: URL(fileURLWithPath: "/tmp/a.7z")) == .sevenZip)
        #expect(ArchiveFormat.detect(for: URL(fileURLWithPath: "/tmp/a.7Z")) == .sevenZip)
        #expect(ArchiveFormat.detect(for: URL(fileURLWithPath: "/tmp/backup.tar.gz")) == .tarGz)
        #expect(ArchiveFormat.detect(for: URL(fileURLWithPath: "/tmp/backup.TAR.GZ")) == .tarGz)
        #expect(ArchiveFormat.detect(for: URL(fileURLWithPath: "/tmp/backup.tgz")) == .tarGz)
        #expect(ArchiveFormat.detect(for: URL(fileURLWithPath: "/tmp/plain.txt")) == nil)

        #expect(ArchiveFormat.sevenZip.badgeLabel == "7Z")
        #expect(ArchiveFormat.tarGz.badgeLabel == "TAR.GZ")

        #expect(ArchiveFormat.archiveStem(for: URL(fileURLWithPath: "/tmp/backup.tar.gz")) == "backup")
        #expect(ArchiveFormat.archiveStem(for: URL(fileURLWithPath: "/tmp/backup.tgz")) == "backup")
        #expect(ArchiveFormat.archiveStem(for: URL(fileURLWithPath: "/tmp/archive.7z")) == "archive")
        #expect(ArchiveFormat.archiveStem(for: URL(fileURLWithPath: "/tmp/archive.rar")) == "archive")

        let tarGzURL = root.appendingPathComponent("backup.tar.gz")
        let sevenZipURL = root.appendingPathComponent("data.7z")
        try Data().write(to: tarGzURL)
        try Data().write(to: sevenZipURL)

        let tarEntry = FileEntry.from(url: tarGzURL)
        #expect(tarEntry.isArchive)
        #expect(tarEntry.ext == "tar.gz")

        let sevenEntry = FileEntry.from(url: sevenZipURL)
        #expect(sevenEntry.isArchive)
        #expect(sevenEntry.ext == "7z")
    }

    @Test("7z listing, virtual navigation, full unpack (⌥F9), selective extract (F5), and bsdtar fallback")
    @MainActor
    func sevenZipEndToEnd() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let (srcDir, names) = try Self.createSampleSourceTree(in: root)
        let archiveURL = root.appendingPathComponent("paczka.7z")
        try Self.createArchiveWithBsdtar(
            from: srcDir,
            itemNames: names,
            destinationURL: archiveURL,
            formatArgs: ["--format=7zip"]
        )

        let expectedRootNames = Set(names)
        for backend in [ArchiveBackend.unar, ArchiveBackend.bsdtar] {
            let rootEntries = try ArchiveService.listDirectory(in: archiveURL, innerPath: "", backend: backend)
            #expect(Set(rootEntries.map(\.name)) == expectedRootNames)

            let byName = Dictionary(uniqueKeysWithValues: rootEntries.map { ($0.name, $0) })
            #expect(byName["Podkatalog"]?.isDirectory == true)
            #expect(byName["zażółć.txt"]?.size == Int64(Data("gęślą jaźń".utf8).count))
            #expect(byName[".hidden"]?.isHidden == true)

            let subEntries = try ArchiveService.listDirectory(in: archiveURL, innerPath: "Podkatalog", backend: backend)
            #expect(subEntries.map(\.name) == ["notatka.md"])
            #expect(subEntries[0].archiveEntryPath == "Podkatalog/notatka.md")
        }

        // Virtual navigation & read-only guards
        let appState = AppState(
            leftInitialURL: root,
            rightInitialURL: root,
            watcherFactory: { nil },
            bookmarksStore: NullBookmarksStore(),
            volumesService: StubTestVolumesService(),
            autoLoad: false
        )
        let tab = appState.leftPane.activeTab
        await tab.loadArchiveNow(at: archiveURL, innerPath: "")
        #expect(tab.isInsideArchive)
        #expect(tab.archiveLocation?.format == .sevenZip)
        #expect(tab.displayTitle == "paczka.7z")

        await tab.loadArchiveNow(at: archiveURL, innerPath: "Podkatalog")
        #expect(tab.visibleEntries.map(\.name) == ["..", "notatka.md"])
        appState.leftPane.activeTab.cursorIndex = 1

        appState.requestNewItem(isFile: false)
        #expect(appState.newItemPrompt == nil)
        #expect(appState.toastMessage?.contains("7Z") == true)

        appState.toastMessage = nil
        appState.requestTransfer(kind: .move)
        #expect(appState.toastMessage?.contains("7Z") == true)

        appState.toastMessage = nil
        appState.requestPackZip()
        #expect(appState.packArchivePrompt == nil)
        #expect(appState.toastMessage?.contains("7Z") == true)
        #expect(appState.quickLookTargetURL() == nil)

        // Exit back to archive root then disk
        _ = await tab.navigateToParentNow()
        #expect(tab.archiveLocation?.isArchiveRoot == true)
        #expect(tab.currentEntry?.name == "Podkatalog")
        _ = await tab.navigateToParentNow()
        #expect(!tab.isInsideArchive)
        #expect(tab.currentEntry?.name == "paczka.7z")

        // Full unpack (⌥F9) via queue without double wrapper directory
        let outDir = root.appendingPathComponent("out7z/paczka", isDirectory: true)
        let queue = FileOperationQueue()
        let jobID = await queue.enqueueUnpackArchive(archiveURL: archiveURL, destinationDirectory: outDir)
        await queue.waitUntilIdle()
        let job = try #require(await queue.snapshot().first { $0.id == jobID })
        #expect(job.status == .completed)
        #expect(try Data(contentsOf: outDir.appendingPathComponent("zażółć.txt")) == Data("gęślą jaźń".utf8))
        #expect(try Data(contentsOf: outDir.appendingPathComponent("Podkatalog/notatka.md")) == Data("# Notatka".utf8))
        #expect(!FileManager.default.fileExists(atPath: outDir.appendingPathComponent("paczka/zażółć.txt").path))

        // Selective extract (F5) with nested flattening, bracketed filename & conflict modes
        let destDir = root.appendingPathComponent("sel7z", isDirectory: true)
        let fallbackDir = root.appendingPathComponent("sel7z-bsdtar", isDirectory: true)
        await queue.enqueueExtractArchiveEntries(
            archiveURL: archiveURL,
            entryPaths: ["Podkatalog/notatka.md", "raport [2027].txt"],
            destinationDirectory: destDir,
            conflictResolution: .overwrite
        )
        await queue.waitUntilIdle()
        let extractedNote = destDir.appendingPathComponent("notatka.md")
        #expect(try Data(contentsOf: extractedNote) == Data("# Notatka".utf8))
        #expect(try Data(contentsOf: destDir.appendingPathComponent("raport [2027].txt")) == Data("raport".utf8))

        try Data("LOCAL".utf8).write(to: extractedNote)
        await queue.enqueueExtractArchiveEntries(
            archiveURL: archiveURL,
            entryPaths: ["Podkatalog/notatka.md"],
            destinationDirectory: destDir,
            conflictResolution: .skip
        )
        await queue.waitUntilIdle()
        #expect(try Data(contentsOf: extractedNote) == Data("LOCAL".utf8))

        await queue.enqueueExtractArchiveEntries(
            archiveURL: archiveURL,
            entryPaths: ["Podkatalog/notatka.md"],
            destinationDirectory: destDir,
            conflictResolution: .keepBoth
        )
        await queue.waitUntilIdle()
        let suffix = FileOperationHelpers.copySuffix(attempt: 1)
        #expect(try Data(contentsOf: destDir.appendingPathComponent("notatka\(suffix).md")) == Data("# Notatka".utf8))

        try await ArchiveService.extractEntries(
            ["Podkatalog/notatka.md", "raport [2027].txt"],
            from: archiveURL,
            to: fallbackDir,
            conflictResolution: .overwrite,
            backend: .bsdtar
        )
        #expect(try Data(contentsOf: fallbackDir.appendingPathComponent("notatka.md")) == Data("# Notatka".utf8))
        #expect(try Data(contentsOf: fallbackDir.appendingPathComponent("raport [2027].txt")) == Data("raport".utf8))
    }

    @Test("tar.gz and tgz listing (no resource-fork dupes), ./ prefix, navigation, full unpack, selective extract, and read-only guards")
    @MainActor
    func tarGzEndToEnd() async throws {
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let (srcDir, names) = try Self.createSampleSourceTree(in: root)
        let tarGzURL = root.appendingPathComponent("backup.tar.gz")
        let tgzDotPrefixURL = root.appendingPathComponent("dotprefix.tgz")

        try Self.createArchiveWithBsdtar(
            from: srcDir,
            itemNames: names,
            destinationURL: tarGzURL,
            formatArgs: ["-z"]
        )
        // Create a .tgz whose entries have leading "./" prefix
        try Self.createArchiveWithBsdtar(
            from: srcDir,
            itemNames: ["."],
            destinationURL: tgzDotPrefixURL,
            formatArgs: ["-z"]
        )

        let expectedRootNames = Set(names)
        for backend in [ArchiveBackend.bsdtar, ArchiveBackend.unar] {
            let rootEntries = try ArchiveService.listDirectory(in: tarGzURL, innerPath: "", backend: backend)
            #expect(Set(rootEntries.map(\.name)) == expectedRootNames)
            #expect(rootEntries.count == expectedRootNames.count) // no resource-fork duplicates!

            let byName = Dictionary(uniqueKeysWithValues: rootEntries.map { ($0.name, $0) })
            #expect(byName["Podkatalog"]?.isDirectory == true)
            #expect(byName["zażółć.txt"]?.size == Int64(Data("gęślą jaźń".utf8).count))
            #expect(byName[".hidden"]?.isHidden == true)

            let dotEntries = try ArchiveService.listDirectory(in: tgzDotPrefixURL, innerPath: "", backend: backend)
            #expect(Set(dotEntries.map(\.name)) == expectedRootNames)
        }

        // Virtual navigation, default subfolder stem ("backup"), and read-only guards
        let appState = AppState(
            leftInitialURL: root,
            rightInitialURL: root,
            watcherFactory: { nil },
            bookmarksStore: NullBookmarksStore(),
            volumesService: StubTestVolumesService(),
            autoLoad: false
        )
        appState.leftPane.activeTab.rawEntries = [FileEntry.from(url: tarGzURL)]
        appState.leftPane.activeTab.recomputeVisibleEntries()
        if let idx = appState.leftPane.activeTab.visibleEntries.firstIndex(where: { $0.name == "backup.tar.gz" }) {
            appState.leftPane.activeTab.cursorIndex = idx
        }
        appState.requestUnpackArchive()
        #expect(appState.unpackArchivePrompt?.defaultSubfolderName == "backup")
        appState.cancelUnpackArchivePrompt()

        let tab = appState.leftPane.activeTab
        await tab.loadArchiveNow(at: tarGzURL, innerPath: "")
        #expect(tab.isInsideArchive)
        #expect(tab.archiveLocation?.format == .tarGz)
        #expect(tab.displayTitle == "backup.tar.gz")

        await tab.loadArchiveNow(at: tarGzURL, innerPath: "Podkatalog")
        #expect(tab.visibleEntries.map(\.name) == ["..", "notatka.md"])
        tab.cursorIndex = 1

        appState.requestNewItem(isFile: true)
        #expect(appState.newItemPrompt == nil)
        #expect(appState.toastMessage?.contains("TAR.GZ") == true)

        // Full unpack (⌥F9) via queue
        let outDir = root.appendingPathComponent("outtgz/backup", isDirectory: true)
        let queue = FileOperationQueue()
        let jobID = await queue.enqueueUnpackArchive(archiveURL: tarGzURL, destinationDirectory: outDir)
        await queue.waitUntilIdle()
        let job = try #require(await queue.snapshot().first { $0.id == jobID })
        #expect(job.status == .completed)
        #expect(try Data(contentsOf: outDir.appendingPathComponent("zażółć.txt")) == Data("gęślą jaźń".utf8))
        #expect(try Data(contentsOf: outDir.appendingPathComponent("Podkatalog/notatka.md")) == Data("# Notatka".utf8))

        // Selective extract (F5) from both regular .tar.gz and ./-prefixed .tgz
        let destDir = root.appendingPathComponent("seltgz", isDirectory: true)
        let dotDestDir = root.appendingPathComponent("seldot", isDirectory: true)
        await queue.enqueueExtractArchiveEntries(
            archiveURL: tarGzURL,
            entryPaths: ["Podkatalog/notatka.md", "raport [2027].txt"],
            destinationDirectory: destDir,
            conflictResolution: .overwrite
        )
        await queue.waitUntilIdle()
        #expect(try Data(contentsOf: destDir.appendingPathComponent("notatka.md")) == Data("# Notatka".utf8))
        #expect(try Data(contentsOf: destDir.appendingPathComponent("raport [2027].txt")) == Data("raport".utf8))

        try await ArchiveService.extractEntries(
            ["Podkatalog/notatka.md"],
            from: tgzDotPrefixURL,
            to: dotDestDir,
            conflictResolution: .overwrite
        )
        #expect(try Data(contentsOf: dotDestDir.appendingPathComponent("notatka.md")) == Data("# Notatka".utf8))
    }
}

private struct StubTestVolumesService: VolumesProviding {
    func mountedVolumes() -> [MountedVolume] { [] }
    func eject(volumeURL: URL) async throws {}
}
