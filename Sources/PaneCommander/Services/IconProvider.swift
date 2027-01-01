import AppKit
import UniformTypeIdentifiers

@MainActor
final class IconProvider {
    static let shared = IconProvider()

    private static let iconSize = NSSize(width: 16, height: 16)
    private static let maxCacheEntries = 2048

    private var typeCache: [String: NSImage] = [:]
    private var pathCache: [String: NSImage] = [:]

    private lazy var parentIcon: NSImage = {
        let image = NSImage(
            systemSymbolName: "arrow.turn.left.up",
            accessibilityDescription: L10n.text("nav.parent_folder")
        ) ?? NSImage()
        image.size = Self.iconSize
        image.isTemplate = true
        return image
    }()

    private init() {}

    func icon(for entry: FileEntry) -> NSImage {
        if entry.isParentLink {
            return parentIcon
        }

        if entry.archiveEntryPath != nil {
            let utType: UTType = entry.isDirectory ? .folder : (entry.contentType ?? .data)
            let key = "archive::\(utType.identifier)"
            if let cached = typeCache[key] {
                return cached
            }
            if typeCache.count >= Self.maxCacheEntries {
                typeCache.removeAll(keepingCapacity: true)
            }
            let sizedIcon = Self.makeSizedCopy(of: NSWorkspace.shared.icon(for: utType))
            typeCache[key] = sizedIcon
            return sizedIcon
        }

        if let contentType = entry.contentType, !Self.requiresPathIcon(entry: entry, contentType: contentType) {
            let key = contentType.identifier
            if let cached = typeCache[key] {
                return cached
            }
            if typeCache.count >= Self.maxCacheEntries {
                typeCache.removeAll(keepingCapacity: true)
            }
            let rawIcon = NSWorkspace.shared.icon(for: contentType)
            let sizedIcon = Self.makeSizedCopy(of: rawIcon)
            typeCache[key] = sizedIcon
            return sizedIcon
        }

        let key = entry.url.standardizedFileURL.path
        if let cached = pathCache[key] {
            return cached
        }
        if pathCache.count >= Self.maxCacheEntries {
            pathCache.removeAll(keepingCapacity: true)
        }
        let rawIcon = (try? entry.url.resourceValues(forKeys: [.effectiveIconKey]).effectiveIcon as? NSImage)
            ?? NSWorkspace.shared.icon(forFile: entry.url.path)
        let sizedIcon = Self.makeSizedCopy(of: rawIcon)
        pathCache[key] = sizedIcon
        return sizedIcon
    }

    private static func requiresPathIcon(entry: FileEntry, contentType: UTType) -> Bool {
        if entry.isDirectory {
            return true
        }
        return contentType.conforms(to: .applicationBundle)
            || contentType.conforms(to: .bundle)
            || contentType.conforms(to: .package)
    }

    private static func makeSizedCopy(of image: NSImage) -> NSImage {
        let copy = (image.copy() as? NSImage) ?? image
        copy.size = iconSize
        return copy
    }
}
