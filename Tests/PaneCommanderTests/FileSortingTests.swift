import Foundation
import Testing
@testable import PaneCommander

@Suite("FileSortingTests")
struct FileSortingTests {
    private static func makeEntry(
        name: String,
        ext: String = "",
        size: Int64? = nil,
        created: TimeInterval? = nil,
        modified: TimeInterval? = nil,
        isDirectory: Bool = false,
        isHidden: Bool = false,
        isArchive: Bool = false
    ) -> FileEntry {
        FileEntry(
            url: URL(fileURLWithPath: "/root/\(name)"),
            name: name,
            ext: ext,
            size: size,
            createdAt: created.map { Date(timeIntervalSince1970: $0) },
            modifiedAt: modified.map { Date(timeIntervalSince1970: $0) },
            isDirectory: isDirectory,
            isHidden: isHidden,
            isArchive: isArchive,
            isParentLink: false,
            isSymlink: false,
            contentType: nil
        )
    }

    private static var sampleEntries: [FileEntry] {
        [
            makeEntry(name: "plik10.txt", ext: "txt", size: 500, created: 100, modified: 400),
            makeEntry(name: "BetaDir", created: 300, modified: 100, isDirectory: true),
            makeEntry(name: "archive.zip", ext: "zip", size: 50_000, created: 200, modified: 200, isArchive: true),
            FileEntry.parentLink(to: URL(fileURLWithPath: "/")),
            makeEntry(name: "plik2.txt", ext: "txt", size: 200, created: 400, modified: 300),
            makeEntry(name: "AlphaDir", created: 150, modified: 500, isDirectory: true),
            makeEntry(name: "code.swift", ext: "swift", size: 1200, created: 500, modified: 600),
            makeEntry(name: ".zshrc", ext: "", size: 80, created: 50, modified: 50, isHidden: true)
        ]
    }

    @Test("Sort by name ascending and descending with natural ordering")
    func sortByName() {
        let asc = FileSortDescriptor.sort(
            Self.sampleEntries,
            by: FileSortDescriptor(column: .name, direction: .ascending)
        ).map(\.name)

        #expect(asc == ["..", "AlphaDir", "BetaDir", ".zshrc", "archive.zip", "code.swift", "plik2.txt", "plik10.txt"])

        let desc = FileSortDescriptor.sort(
            Self.sampleEntries,
            by: FileSortDescriptor(column: .name, direction: .descending)
        ).map(\.name)

        #expect(desc == ["..", "BetaDir", "AlphaDir", "plik10.txt", "plik2.txt", "code.swift", "archive.zip", ".zshrc"])
    }

    @Test("Sort by extension ascending and descending keeps ties ascending by name")
    func sortByExtension() {
        let asc = FileSortDescriptor.sort(
            Self.sampleEntries,
            by: FileSortDescriptor(column: .ext, direction: .ascending)
        ).map(\.name)

        #expect(asc == ["..", "AlphaDir", "BetaDir", ".zshrc", "code.swift", "plik2.txt", "plik10.txt", "archive.zip"])

        let desc = FileSortDescriptor.sort(
            Self.sampleEntries,
            by: FileSortDescriptor(column: .ext, direction: .descending)
        ).map(\.name)

        #expect(desc == ["..", "AlphaDir", "BetaDir", "archive.zip", "plik2.txt", "plik10.txt", "code.swift", ".zshrc"])
    }

    @Test("Sort by size ascending and descending pins parent and folders on top")
    func sortBySize() {
        let asc = FileSortDescriptor.sort(
            Self.sampleEntries,
            by: FileSortDescriptor(column: .size, direction: .ascending)
        ).map(\.name)

        #expect(asc == ["..", "AlphaDir", "BetaDir", ".zshrc", "plik2.txt", "plik10.txt", "code.swift", "archive.zip"])

        let desc = FileSortDescriptor.sort(
            Self.sampleEntries,
            by: FileSortDescriptor(column: .size, direction: .descending)
        ).map(\.name)

        #expect(desc == ["..", "AlphaDir", "BetaDir", "archive.zip", "code.swift", "plik10.txt", "plik2.txt", ".zshrc"])
    }

    @Test("Sort by creation date ascending and descending")
    func sortByCreatedDate() {
        let asc = FileSortDescriptor.sort(
            Self.sampleEntries,
            by: FileSortDescriptor(column: .created, direction: .ascending)
        ).map(\.name)

        #expect(asc == ["..", "AlphaDir", "BetaDir", ".zshrc", "plik10.txt", "archive.zip", "plik2.txt", "code.swift"])

        let desc = FileSortDescriptor.sort(
            Self.sampleEntries,
            by: FileSortDescriptor(column: .created, direction: .descending)
        ).map(\.name)

        #expect(desc == ["..", "BetaDir", "AlphaDir", "code.swift", "plik2.txt", "archive.zip", "plik10.txt", ".zshrc"])
    }

    @Test("Sort by modification date ascending and descending")
    func sortByModifiedDate() {
        let asc = FileSortDescriptor.sort(
            Self.sampleEntries,
            by: FileSortDescriptor(column: .modified, direction: .ascending)
        ).map(\.name)

        #expect(asc == ["..", "BetaDir", "AlphaDir", ".zshrc", "archive.zip", "plik2.txt", "plik10.txt", "code.swift"])

        let desc = FileSortDescriptor.sort(
            Self.sampleEntries,
            by: FileSortDescriptor(column: .modified, direction: .descending)
        ).map(\.name)

        #expect(desc == ["..", "AlphaDir", "BetaDir", "code.swift", "plik10.txt", "plik2.txt", "archive.zip", ".zshrc"])
    }

    @Test("Hidden dotfile extension extraction returns empty string")
    func dotfileExtension() {
        let ext = FileEntry.extractExtension(
            from: URL(fileURLWithPath: "/tmp/.gitignore"),
            isDirectory: false,
            isPackage: false
        )
        #expect(ext == "")

        let dirExt = FileEntry.extractExtension(
            from: URL(fileURLWithPath: "/tmp/folder.v1"),
            isDirectory: true,
            isPackage: false
        )
        #expect(dirExt == "")

        let swiftExt = FileEntry.extractExtension(
            from: URL(fileURLWithPath: "/tmp/main.swift"),
            isDirectory: false,
            isPackage: false
        )
        #expect(swiftExt == "swift")
    }

    @Test("togglingOrSelecting reverses same column and resets new column to ascending")
    func toggleSortDescriptor() {
        var descriptor = FileSortDescriptor.default
        #expect(descriptor == FileSortDescriptor(column: .name, direction: .ascending))

        descriptor = descriptor.togglingOrSelecting(.name)
        #expect(descriptor == FileSortDescriptor(column: .name, direction: .descending))

        descriptor = descriptor.togglingOrSelecting(.created)
        #expect(descriptor == FileSortDescriptor(column: .created, direction: .ascending))

        descriptor = descriptor.togglingOrSelecting(.created)
        #expect(descriptor == FileSortDescriptor(column: .created, direction: .descending))
    }
}
