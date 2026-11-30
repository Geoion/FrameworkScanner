import Foundation

/// Looks for framework markers in an executable without spawning `strings`.
/// Mach-O files are searched only in string sections. Plain files (tests, non-Mach-O)
/// are scanned in full when small, otherwise only a short head and tail.
/// Results are cached by path + size + mtime + marker set.
struct BinaryFingerprintScanner {
    private static let cacheQueue = DispatchQueue(label: "com.eskiyin.FrameworkScanner.binaryFingerprint")
    private static var cache: [CacheKey: CacheValue] = [:]
    /// Non-Mach-O files at or under this size are scanned in full.
    private static let plainFileScanLimit: Int64 = 8 * 1024 * 1024
    /// Head/tail window used when a large file has no Mach-O string sections.
    private static let plainHeadTailBytes: Int64 = 4 * 1024 * 1024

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

        let info = MachOReader.imageInfo(at: url)
        if !info.stringRanges.isEmpty {
            var blob = Data()
            for range in info.stringRanges {
                guard let chunk = readRegion(handle: handle, offset: range.offset, length: range.length) else { continue }
                blob.append(chunk)
                blob.append(0)
            }
            if let hit = firstMatch(in: blob, markers: markers) {
                return hit
            }
        }

        if fileSize <= plainFileScanLimit {
            guard let blob = readRegion(handle: handle, offset: 0, length: UInt64(fileSize)) else { return nil }
            return firstMatch(in: blob, markers: markers)
        }

        if let head = readRegion(handle: handle, offset: 0, length: UInt64(plainHeadTailBytes)),
           let hit = firstMatch(in: head, markers: markers) {
            return hit
        }
        let tailOffset = UInt64(max(Int64(0), fileSize - plainHeadTailBytes))
        guard let tail = readRegion(handle: handle, offset: tailOffset, length: UInt64(plainHeadTailBytes)) else {
            return nil
        }
        return firstMatch(in: tail, markers: markers)
    }

    private static func readRegion(handle: FileHandle, offset: UInt64, length: UInt64) -> Data? {
        guard length > 0 else { return nil }
        do {
            try handle.seek(toOffset: offset)
        } catch {
            return nil
        }
        let count = Int(min(length, UInt64(Int.max)))
        if #available(macOS 10.15.4, *) {
            return try? handle.read(upToCount: count)
        }
        return handle.readData(ofLength: count)
    }

    /// Rule priority wins: the earliest marker in the list that occurs anywhere in `blob`.
    private static func firstMatch(
        in blob: Data,
        markers: [(marker: String, type: FrameworkType)]
    ) -> FrameworkType? {
        guard !blob.isEmpty else { return nil }
        let lowered = lowercaseASCII(blob)
        for entry in markers {
            let needle = Data(entry.marker.utf8)
            if lowered.range(of: needle) != nil {
                return entry.type
            }
        }
        return nil
    }

    private static func lowercaseASCII(_ data: Data) -> Data {
        var out = data
        out.withUnsafeMutableBytes { buffer in
            guard let base = buffer.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            for index in 0..<buffer.count {
                let byte = base[index]
                if byte >= 65 && byte <= 90 {
                    base[index] = byte &+ 32
                }
            }
        }
        return out
    }
}
