import Foundation
import Darwin

struct FileSizeCalculator {
    /// 递归计算目录总大小。不跟随符号链接，避免 Homebrew cellar 被重复走一遍。
    static func directorySize(at url: URL) -> Int64 {
        if let size = ftsDirectorySize(at: url) {
            return size
        }
        return enumeratorDirectorySize(at: url)
    }

    private static func ftsDirectorySize(at url: URL) -> Int64? {
        var total: Int64 = 0
        var opened = false
        url.path.withCString { cString in
            let pointer = UnsafeMutablePointer(mutating: cString)
            var argv: [UnsafeMutablePointer<CChar>?] = [pointer, nil]
            argv.withUnsafeMutableBufferPointer { buffer in
                guard let base = buffer.baseAddress,
                      let fts = fts_open(base, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else {
                    return
                }
                opened = true
                defer { fts_close(fts) }
                while let entry = fts_read(fts) {
                    let info = entry.pointee.fts_info
                    let hidden = Self.isHidden(entry)
                    if hidden {
                        if info == FTS_D {
                            fts_set(fts, entry, FTS_SKIP)
                        }
                        continue
                    }
                    if info == FTS_F, let stat = entry.pointee.fts_statp {
                        total += Int64(stat.pointee.st_size)
                    }
                }
            }
        }
        return opened ? total : nil
    }

    private static func isHidden(_ entry: UnsafeMutablePointer<FTSENT>) -> Bool {
        guard entry.pointee.fts_level > 0, let path = entry.pointee.fts_path else { return false }
        let pathLen = Int(entry.pointee.fts_pathlen)
        let nameLen = Int(entry.pointee.fts_namelen)
        guard nameLen > 0, pathLen >= nameLen else { return false }
        return path[pathLen - nameLen] == 46
    }

    private static func enumeratorDirectorySize(at url: URL) -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles],
            errorHandler: nil
        ) else {
            return 0
        }

        var totalSize: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let size = try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize else {
                continue
            }
            totalSize += Int64(size)
        }
        return totalSize
    }
}
