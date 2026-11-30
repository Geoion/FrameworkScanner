import Foundation

/// Reads CPU type, linked dylib names, and string-section ranges from a Mach-O
/// without spawning `otool` or `file`. Results are cached by path, size, and mtime.
enum MachOReader {
    struct ImageInfo {
        var cpuTypes: [Int32] = []
        var linkedLibraries: String = ""
        /// Absolute file offsets of `__cstring`, `__ustring`, and `__TEXT,__const`.
        var stringRanges: [(offset: UInt64, length: UInt64)] = []
    }

    private static let cacheQueue = DispatchQueue(label: "com.eskiyin.FrameworkScanner.macho")
    private static var cache: [String: (size: Int64, mtime: TimeInterval, info: ImageInfo)] = [:]

    private static let cpuTypeARM64: Int32 = 0x0100_000C
    private static let cpuTypeX86_64: Int32 = 0x0100_0007
    private static let mhMagic64: UInt32 = 0xFEED_FACF
    private static let mhMagic32: UInt32 = 0xFEED_FACE
    private static let fatMagic: UInt32 = 0xCAFE_BABE
    private static let fatMagic64: UInt32 = 0xCAFE_BABF

    private static let lcSegment = UInt32(0x1)
    private static let lcSegment64 = UInt32(0x19)
    private static let lcLoadDylib = UInt32(0x0C)
    private static let lcLoadWeakDylib = UInt32(0x18)
    private static let lcLazyLoadDylib = UInt32(0x20)
    private static let lcReexportDylib = UInt32(0x8000_001F)
    private static let lcLoadUpwardDylib = UInt32(0x8000_0023)

    /// Cap on bytes pulled from string sections. Markers live in cstring; const is a fallback.
    private static let maxStringBytes: UInt64 = 24 * 1024 * 1024

    static func imageInfo(at url: URL) -> ImageInfo {
        let path = url.path
        let attrs = (try? FileManager.default.attributesOfItem(atPath: path)) ?? [:]
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        let mtime = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0

        if let cached = cacheQueue.sync(execute: { cache[path] }),
           cached.size == size, cached.mtime == mtime {
            return cached.info
        }

        let info = parse(url)
        cacheQueue.sync {
            cache[path] = (size, mtime, info)
        }
        return info
    }

    static func clearCache() {
        cacheQueue.sync { cache.removeAll() }
    }

    // MARK: - Parse

    private static func parse(_ url: URL) -> ImageInfo {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return ImageInfo() }
        defer { try? handle.close() }
        guard let header = read(handle, offset: 0, count: 4096), header.count >= 8 else {
            return ImageInfo()
        }

        let le = readU32LE(header, 0)
        let be = readU32BE(header, 0)

        if be == fatMagic || be == fatMagic64 {
            return parseFat(handle: handle, header: header, is64: be == fatMagic64)
        }
        if le == mhMagic64 || le == mhMagic32 || be == mhMagic64 || be == mhMagic32 {
            return parseThin(handle: handle, sliceOffset: 0)
        }
        return ImageInfo()
    }

    private static func parseFat(handle: FileHandle, header: Data, is64: Bool) -> ImageInfo {
        guard header.count >= 8 else { return ImageInfo() }
        let nfat = Int(readU32BE(header, 4))
        guard nfat > 0, nfat < 32 else { return ImageInfo() }

        struct Slice {
            let cpu: Int32
            let offset: UInt64
        }

        var slices: [Slice] = []
        if is64 {
            let bytesNeeded = 8 + nfat * 32
            guard let fat = read(handle, offset: 0, count: bytesNeeded), fat.count >= bytesNeeded else {
                return ImageInfo()
            }
            for i in 0..<nfat {
                let base = 8 + i * 32
                let cpu = Int32(bitPattern: readU32BE(fat, base))
                let offset = readU64BE(fat, base + 8)
                slices.append(Slice(cpu: cpu, offset: offset))
            }
        } else {
            let bytesNeeded = 8 + nfat * 20
            guard let fat = read(handle, offset: 0, count: bytesNeeded), fat.count >= bytesNeeded else {
                return ImageInfo()
            }
            for i in 0..<nfat {
                let base = 8 + i * 20
                let cpu = Int32(bitPattern: readU32BE(fat, base))
                let offset = UInt64(readU32BE(fat, base + 8))
                slices.append(Slice(cpu: cpu, offset: offset))
            }
        }

        guard !slices.isEmpty else { return ImageInfo() }
        let preferred = slices.first { $0.cpu == cpuTypeARM64 }
            ?? slices.first { $0.cpu == cpuTypeX86_64 }
            ?? slices[0]

        var info = parseThin(handle: handle, sliceOffset: preferred.offset)
        info.cpuTypes = slices.map(\.cpu)
        return info
    }

    private static func parseThin(handle: FileHandle, sliceOffset: UInt64) -> ImageInfo {
        guard let hdr = read(handle, offset: sliceOffset, count: 32), hdr.count >= 28 else {
            return ImageInfo()
        }

        let le = readU32LE(hdr, 0)
        let be = readU32BE(hdr, 0)
        let is64: Bool
        let swap: Bool
        if le == mhMagic64 {
            is64 = true
            swap = false
        } else if le == mhMagic32 {
            is64 = false
            swap = false
        } else if be == mhMagic64 {
            is64 = true
            swap = true
        } else if be == mhMagic32 {
            is64 = false
            swap = true
        } else {
            return ImageInfo()
        }

        let headerSize = is64 ? 32 : 28
        guard hdr.count >= headerSize else { return ImageInfo() }

        let cpu = Int32(bitPattern: readU32(hdr, 4, swap: swap))
        let ncmds = Int(readU32(hdr, 16, swap: swap))
        let sizeofcmds = Int(readU32(hdr, 20, swap: swap))
        guard ncmds > 0, ncmds < 4096, sizeofcmds > 0, sizeofcmds < 8 * 1024 * 1024 else {
            return ImageInfo(cpuTypes: [cpu])
        }

        guard let cmds = read(handle, offset: sliceOffset + UInt64(headerSize), count: sizeofcmds),
              cmds.count >= min(sizeofcmds, 8) else {
            return ImageInfo(cpuTypes: [cpu])
        }

        var info = ImageInfo(cpuTypes: [cpu])
        var libraries: [String] = []
        var cstring: [(offset: UInt64, length: UInt64)] = []
        var constRanges: [(offset: UInt64, length: UInt64)] = []

        var cursor = 0
        let limit = min(cmds.count, sizeofcmds)
        while cursor + 8 <= limit {
            let cmd = readU32(cmds, cursor, swap: swap)
            let cmdsize = Int(readU32(cmds, cursor + 4, swap: swap))
            if cmdsize < 8 || cursor + cmdsize > limit { break }

            if is64, cmd == lcSegment64, cmdsize >= 72 {
                collectSections64(
                    cmds: cmds,
                    commandStart: cursor,
                    commandSize: cmdsize,
                    swap: swap,
                    sliceOffset: sliceOffset,
                    cstring: &cstring,
                    constRanges: &constRanges
                )
            } else if !is64, cmd == lcSegment, cmdsize >= 56 {
                collectSections32(
                    cmds: cmds,
                    commandStart: cursor,
                    commandSize: cmdsize,
                    swap: swap,
                    sliceOffset: sliceOffset,
                    cstring: &cstring,
                    constRanges: &constRanges
                )
            } else if isDylibCommand(cmd) {
                if let name = dylibName(cmds: cmds, commandStart: cursor, commandSize: cmdsize, swap: swap) {
                    libraries.append(name)
                }
            }

            cursor += cmdsize
        }

        info.linkedLibraries = libraries.joined(separator: "\n")
        info.stringRanges = cappedRanges(preferred: cstring, extra: constRanges)
        return info
    }

    private static func collectSections64(
        cmds: Data,
        commandStart: Int,
        commandSize: Int,
        swap: Bool,
        sliceOffset: UInt64,
        cstring: inout [(offset: UInt64, length: UInt64)],
        constRanges: inout [(offset: UInt64, length: UInt64)]
    ) {
        let nsects = Int(readU32(cmds, commandStart + 64, swap: swap))
        var section = commandStart + 72
        for _ in 0..<nsects {
            if section + 80 > commandStart + commandSize || section + 80 > cmds.count { break }
            let sect = cString(cmds, section, length: 16)
            let seg = cString(cmds, section + 16, length: 16)
            let size = readU64(cmds, section + 40, swap: swap)
            let offset = UInt64(readU32(cmds, section + 48, swap: swap))
            appendSection(
                seg: seg, sect: sect, size: size, fileOffset: sliceOffset + offset,
                cstring: &cstring, constRanges: &constRanges
            )
            section += 80
        }
    }

    private static func collectSections32(
        cmds: Data,
        commandStart: Int,
        commandSize: Int,
        swap: Bool,
        sliceOffset: UInt64,
        cstring: inout [(offset: UInt64, length: UInt64)],
        constRanges: inout [(offset: UInt64, length: UInt64)]
    ) {
        let nsects = Int(readU32(cmds, commandStart + 48, swap: swap))
        var section = commandStart + 56
        for _ in 0..<nsects {
            if section + 68 > commandStart + commandSize || section + 68 > cmds.count { break }
            let sect = cString(cmds, section, length: 16)
            let seg = cString(cmds, section + 16, length: 16)
            let size = UInt64(readU32(cmds, section + 36, swap: swap))
            let offset = UInt64(readU32(cmds, section + 40, swap: swap))
            appendSection(
                seg: seg, sect: sect, size: size, fileOffset: sliceOffset + offset,
                cstring: &cstring, constRanges: &constRanges
            )
            section += 68
        }
    }

    private static func appendSection(
        seg: String,
        sect: String,
        size: UInt64,
        fileOffset: UInt64,
        cstring: inout [(offset: UInt64, length: UInt64)],
        constRanges: inout [(offset: UInt64, length: UInt64)]
    ) {
        guard size > 0, size < 256 * 1024 * 1024 else { return }
        let range = (offset: fileOffset, length: size)
        if sect == "__cstring" || sect == "__ustring" {
            cstring.append(range)
        } else if seg == "__TEXT" && sect == "__const" {
            constRanges.append(range)
        }
    }

    private static func cappedRanges(
        preferred: [(offset: UInt64, length: UInt64)],
        extra: [(offset: UInt64, length: UInt64)]
    ) -> [(offset: UInt64, length: UInt64)] {
        var total: UInt64 = 0
        var result: [(offset: UInt64, length: UInt64)] = []
        for range in preferred + extra {
            if total >= maxStringBytes { break }
            let allowed = min(range.length, maxStringBytes - total)
            if allowed == 0 { continue }
            result.append((range.offset, allowed))
            total += allowed
        }
        return result
    }

    private static func isDylibCommand(_ cmd: UInt32) -> Bool {
        cmd == lcLoadDylib || cmd == lcLoadWeakDylib || cmd == lcLazyLoadDylib
            || cmd == lcReexportDylib || cmd == lcLoadUpwardDylib
    }

    private static func dylibName(cmds: Data, commandStart: Int, commandSize: Int, swap: Bool) -> String? {
        guard commandSize >= 24, commandStart + commandSize <= cmds.count else { return nil }
        let nameOffset = Int(readU32(cmds, commandStart + 8, swap: swap))
        guard nameOffset >= 24, nameOffset < commandSize else { return nil }
        let start = commandStart + nameOffset
        let end = commandStart + commandSize
        guard start < end else { return nil }
        let bytes = cmds.subdata(in: start..<end)
        let zero = bytes.firstIndex(of: 0) ?? bytes.endIndex
        guard zero > bytes.startIndex,
              let name = String(data: bytes.prefix(upTo: zero), encoding: .utf8),
              !name.isEmpty else { return nil }
        return name
    }

    // MARK: - Bytes

    private static func read(_ handle: FileHandle, offset: UInt64, count: Int) -> Data? {
        guard count > 0 else { return nil }
        do {
            try handle.seek(toOffset: offset)
            if #available(macOS 10.15.4, *) {
                return try handle.read(upToCount: count)
            }
            return handle.readData(ofLength: count)
        } catch {
            return nil
        }
    }

    private static func cString(_ data: Data, _ offset: Int, length: Int) -> String {
        guard offset >= 0, offset + length <= data.count else { return "" }
        let slice = data.subdata(in: offset..<(offset + length))
        let zero = slice.firstIndex(of: 0) ?? slice.endIndex
        return String(data: slice.prefix(upTo: zero), encoding: .utf8) ?? ""
    }

    private static func readU32(_ data: Data, _ offset: Int, swap: Bool) -> UInt32 {
        let value = readU32LE(data, offset)
        return swap ? value.byteSwapped : value
    }

    private static func readU64(_ data: Data, _ offset: Int, swap: Bool) -> UInt64 {
        let value = readU64LE(data, offset)
        return swap ? value.byteSwapped : value
    }

    private static func readU32LE(_ data: Data, _ offset: Int) -> UInt32 {
        guard offset + 4 <= data.count else { return 0 }
        return UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }

    private static func readU32BE(_ data: Data, _ offset: Int) -> UInt32 {
        guard offset + 4 <= data.count else { return 0 }
        return (UInt32(data[offset]) << 24)
            | (UInt32(data[offset + 1]) << 16)
            | (UInt32(data[offset + 2]) << 8)
            | UInt32(data[offset + 3])
    }

    private static func readU64LE(_ data: Data, _ offset: Int) -> UInt64 {
        guard offset + 8 <= data.count else { return 0 }
        var value: UInt64 = 0
        for i in 0..<8 {
            value |= UInt64(data[offset + i]) << (8 * i)
        }
        return value
    }

    private static func readU64BE(_ data: Data, _ offset: Int) -> UInt64 {
        guard offset + 8 <= data.count else { return 0 }
        var value: UInt64 = 0
        for i in 0..<8 {
            value = (value << 8) | UInt64(data[offset + i])
        }
        return value
    }
}
