import Foundation

/// Extracts printable ASCII strings from the main executable (sandbox-safe, no `strings` process).
/// Results are cached by path + size + mtime + marker set.
struct BinaryFingerprintScanner {
    private static let cacheQueue = DispatchQueue(label: "com.eskiyin.FrameworkScanner.binaryFingerprint")
    private static var cache: [CacheKey: CacheValue] = [:]
    private static let minLength = 6
    /// Binaries at or under this size are scanned in full.
    private static let fullScanLimit = 80 * 1024 * 1024
    /// For larger binaries, scan the head and tail (crate/panic paths often survive in both).
    private static let headTailBytes = 48 * 1024 * 1024

    private struct CacheKey: Hashable {
        let path: String
        let size: Int64
        let mtime: TimeInterval
        let markerFingerprint: String
    }

    private enum CacheValue {
        case miss
        case hit(FrameworkType)
    }

    /// Walks `prioritizedMarkers` in order and returns the framework type of the first marker hit.
    static func firstMatchingType(
        prioritizedMarkers: [(marker: String, type: FrameworkType)],
        executableURL: URL
    ) -> FrameworkType? {
        let normalized = prioritizedMarkers
            .map { (marker: $0.marker.lowercased(), type: $0.type) }
            .filter { !$0.marker.isEmpty }
        guard !normalized.isEmpty else { return nil }

        let path = executableURL.path
        guard FileManager.default.fileExists(atPath: path) else { return nil }

        let attrs = (try? FileManager.default.attributesOfItem(atPath: path)) ?? [:]
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        let mtime = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let markerFingerprint = normalized.map { "\($0.type.rawValue):\($0.marker)" }.joined(separator: "|")
        let key = CacheKey(path: path, size: size, mtime: mtime, markerFingerprint: markerFingerprint)

        if let cached = cacheQueue.sync(execute: { cache[key] }) {
            switch cached {
            case .miss: return nil
            case .hit(let type): return type
            }
        }

        let hit = scanForFirstType(normalized, at: executableURL, fileSize: size)
        cacheQueue.sync {
            cache[key] = hit.map { .hit($0) } ?? .miss
        }
        return hit
    }

    static func matches(markers: [String], executableURL: URL) -> Bool {
        let pairs = markers.map { ($0, FrameworkType.unknown) }
        return firstMatchingType(prioritizedMarkers: pairs, executableURL: executableURL) != nil
    }

    static func clearCache() {
        cacheQueue.sync { cache.removeAll() }
    }

    // MARK: - Scanning

    private static func scanForFirstType(
        _ markers: [(marker: String, type: FrameworkType)],
        at url: URL,
        fileSize: Int64
    ) -> FrameworkType? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }

        defer { try? handle.close() }

        if fileSize <= fullScanLimit {
            return consumeRegion(handle: handle, offset: 0, length: fileSize, markers: markers)
        }

        if let hit = consumeRegion(handle: handle, offset: 0, length: Int64(headTailBytes), markers: markers) {
            return hit
        }
        let tailOffset = max(Int64(0), fileSize - Int64(headTailBytes))
        return consumeRegion(handle: handle, offset: tailOffset, length: Int64(headTailBytes), markers: markers)
    }

    private static func consumeRegion(
        handle: FileHandle,
        offset: Int64,
        length: Int64,
        markers: [(marker: String, type: FrameworkType)]
    ) -> FrameworkType? {
        guard length > 0 else { return nil }
        do {
            try handle.seek(toOffset: UInt64(offset))
        } catch {
            return nil
        }

        var left = length
        var current = Data()
        current.reserveCapacity(128)

        while left > 0 {
            let chunkSize = Int(min(left, 1024 * 1024))
            let chunk: Data
            if #available(macOS 10.15.4, *) {
                chunk = (try? handle.read(upToCount: chunkSize)) ?? Data()
            } else {
                chunk = handle.readData(ofLength: chunkSize)
            }
            if chunk.isEmpty { break }
            left -= Int64(chunk.count)

            for byte in chunk {
                if byte >= 32 && byte <= 126 {
                    current.append(byte)
                } else {
                    if let hit = matchFlush(&current, markers: markers) {
                        return hit
                    }
                }
            }
        }
        return matchFlush(&current, markers: markers)
    }

    private static func matchFlush(
        _ current: inout Data,
        markers: [(marker: String, type: FrameworkType)]
    ) -> FrameworkType? {
        defer { current.removeAll(keepingCapacity: true) }
        guard current.count >= minLength,
              let string = String(data: current, encoding: .ascii)?.lowercased() else {
            return nil
        }
        // Preserve rule priority: first marker list order wins.
        for entry in markers where string.contains(entry.marker) {
            return entry.type
        }
        return nil
    }
}
