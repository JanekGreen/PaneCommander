import AppKit
import Foundation

struct MountedVolume: Identifiable, Equatable, Hashable, Sendable {
    var id: String { url.standardizedFileURL.path }

    let name: String
    let url: URL
    let availableBytes: Int64?
    let isRemovable: Bool
    let isEjectable: Bool
    let isInternal: Bool
    let isLocal: Bool

    var canEject: Bool {
        url.standardizedFileURL.path != "/" && (isEjectable || isRemovable || !isInternal || !isLocal)
    }

    var isNetwork: Bool {
        !isLocal
    }
}

protocol VolumesProviding: Sendable {
    func mountedVolumes() -> [MountedVolume]
    func eject(volumeURL: URL) async throws
}

struct VolumesService: VolumesProviding, Sendable {
    private static let volumeResourceKeys: [URLResourceKey] = [
        .volumeLocalizedNameKey,
        .volumeAvailableCapacityForImportantUsageKey,
        .volumeAvailableCapacityKey,
        .volumeIsRemovableKey,
        .volumeIsEjectableKey,
        .volumeIsInternalKey,
        .volumeIsLocalKey,
        .volumeIsBrowsableKey
    ]

    func mountedVolumes() -> [MountedVolume] {
        guard let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: Self.volumeResourceKeys,
            options: [.skipHiddenVolumes]
        ) else {
            return []
        }

        let keySet = Set(Self.volumeResourceKeys)
        let volumes = urls.compactMap { rawURL -> MountedVolume? in
            let url = rawURL.standardizedFileURL
            if url.path == "/" {
                return nil
            }
            let values = try? url.resourceValues(forKeys: keySet)
            if values?.volumeIsBrowsable == false {
                return nil
            }
            let name = values?.volumeLocalizedName?.trimmingCharacters(in: .whitespacesAndNewlines)
            let displayName = (name?.isEmpty == false) ? name! : url.lastPathComponent
            let availableBytes = values?.volumeAvailableCapacityForImportantUsage
                ?? values?.volumeAvailableCapacity.map(Int64.init)
            let isRemovable = values?.volumeIsRemovable ?? false
            let isEjectable = values?.volumeIsEjectable ?? false
            let isInternal = values?.volumeIsInternal ?? false
            let isLocal = values?.volumeIsLocal ?? true

            return MountedVolume(
                name: displayName,
                url: url,
                availableBytes: availableBytes,
                isRemovable: isRemovable,
                isEjectable: isEjectable,
                isInternal: isInternal,
                isLocal: isLocal
            )
        }

        return volumes.sorted { lhs, rhs in
            lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    func eject(volumeURL: URL) async throws {
        let target = volumeURL.standardizedFileURL
        try await Task.detached(priority: .userInitiated) {
            try NSWorkspace.shared.unmountAndEjectDevice(at: target)
        }.value
    }
}
