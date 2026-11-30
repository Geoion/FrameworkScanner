import Foundation

struct ArchitectureDetector {
    private static let cpuTypeARM64: Int32 = 0x0100_000C
    private static let cpuTypeX86_64: Int32 = 0x0100_0007

    static func detect(at appURL: URL) -> Architecture {
        guard let executableURL = executableURL(for: appURL) else {
            return .unknown
        }

        let cpuTypes = MachOReader.imageInfo(at: executableURL).cpuTypes
        let hasArm = cpuTypes.contains(cpuTypeARM64)
        let hasX86 = cpuTypes.contains(cpuTypeX86_64)

        if hasArm && hasX86 {
            return .universal
        } else if hasArm {
            return .arm64
        } else if hasX86 {
            return .x86_64
        }
        return .unknown
    }

    private static func executableURL(for appURL: URL) -> URL? {
        let plistURL = appURL
            .appendingPathComponent("Contents")
            .appendingPathComponent("Info.plist")
        guard let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let exeName = plist["CFBundleExecutable"] as? String else {
            return nil
        }
        let url = appURL
            .appendingPathComponent("Contents")
            .appendingPathComponent("MacOS")
            .appendingPathComponent(exeName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}
