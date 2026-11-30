import Foundation

/// 从非 Electron 框架的 bundle 中提取版本信息
struct FrameworkVersionExtractor {

    /// 返回 framework name → version string 的字典
    static func extract(at appURL: URL, for frameworkTypes: [FrameworkType]) -> [String: String] {
        var versions: [String: String] = [:]
        let types = Set(frameworkTypes)

        if types.contains(.qt) {
            if let v = qtVersion(at: appURL) { versions["qt"] = v }
        }
        if types.contains(.python) {
            if let v = pythonVersion(at: appURL) { versions["python"] = v }
        }
        if types.contains(.cef) || types.contains(.nwjs) {
            if let v = cefVersion(at: appURL) { versions["cef"] = v }
        }
        if types.contains(.javaJVM) || types.contains(.compose) {
            if let v = jvmVersion(at: appURL) { versions["jvm"] = v }
        }
        if types.contains(.dotNet) || types.contains(.maui)
            || types.contains(.avalonia) || types.contains(.photino) {
            if let v = dotNetVersion(at: appURL) { versions["dotnet"] = v }
        }
        if types.contains(.unity) {
            if let v = unityVersion(at: appURL) { versions["unity"] = v }
        }
        if types.contains(.flutter) {
            if let v = flutterVersion(at: appURL) { versions["flutter"] = v }
        }
        if types.contains(.unreal) {
            if let v = unrealVersion(at: appURL) { versions["unreal"] = v }
        }
        if types.contains(.godot) {
            if let v = godotVersion(at: appURL) { versions["godot"] = v }
        }
        return versions
    }

    // MARK: - Qt

    private static func qtVersion(at appURL: URL) -> String? {
        let fwDir = appURL.appendingPathComponent("Contents/Frameworks/QtCore.framework")
        let candidates = [
            fwDir.appendingPathComponent("Versions/A/Resources/Info.plist"),
            fwDir.appendingPathComponent("Resources/Info.plist"),
        ]
        for url in candidates {
            if let v = readPlistBestVersion(at: url) { return v }
        }
        return nil
    }

    // MARK: - Python

    private static func pythonVersion(at appURL: URL) -> String? {
        let versionsDir = appURL.appendingPathComponent("Contents/Frameworks/Python.framework/Versions")
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(atPath: versionsDir.path) else { return nil }

        let versionDirs = entries
            .filter { $0 != "Current" }
            .sorted { versionGreater($0, $1) }

        for dir in versionDirs {
            let base = versionsDir.appendingPathComponent(dir)
            let candidates = [
                base.appendingPathComponent("Resources/Info.plist"),
                base.appendingPathComponent("lib/python\(dir)/site-packages/Info.plist"),
            ]
            for url in candidates {
                if let v = readPlistBestVersion(at: url) { return v }
            }
            if fm.fileExists(atPath: base.appendingPathComponent("Python").path) {
                return dir
            }
        }
        return nil
    }

    // MARK: - CEF

    private static func cefVersion(at appURL: URL) -> String? {
        let fwDir = appURL.appendingPathComponent("Contents/Frameworks/Chromium Embedded Framework.framework")
        let candidates = [
            fwDir.appendingPathComponent("Versions/A/Resources/Info.plist"),
            fwDir.appendingPathComponent("Resources/Info.plist"),
        ]
        for url in candidates {
            if let v = readPlistBestVersion(at: url) { return v }
        }
        return nil
    }

    // MARK: - JVM

    private static func jvmVersion(at appURL: URL) -> String? {
        let fm = FileManager.default
        let roots = [
            appURL.appendingPathComponent("Contents/PlugIns"),
            appURL.appendingPathComponent("Contents/Frameworks"),
            appURL.appendingPathComponent("Contents/Java"),
        ]
        for root in roots {
            guard fm.fileExists(atPath: root.path) else { continue }
            if let v = findJavaReleaseVersion(under: root) { return v }
        }
        return nil
    }

    private static func findJavaReleaseVersion(under root: URL) -> String? {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return nil }

        var best: String?
        for case let url as URL in enumerator {
            guard url.lastPathComponent == "release" else { continue }
            // 常见布局：…/Contents/Home/release 或 …/Home/release
            let parent = url.deletingLastPathComponent().lastPathComponent
            guard parent == "Home" || parent.hasPrefix("jdk") || parent.hasPrefix("jre") else {
                continue
            }
            if let v = parseJavaReleaseFile(at: url) {
                if best == nil || versionGreater(v, best!) {
                    best = v
                }
            }
        }
        return best
    }

    private static func parseJavaReleaseFile(at url: URL) -> String? {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("JAVA_VERSION=") else { continue }
            var value = String(trimmed.dropFirst("JAVA_VERSION=".count))
            if value.hasPrefix("\"") && value.hasSuffix("\"") && value.count >= 2 {
                value = String(value.dropFirst().dropLast())
            }
            return value.isEmpty ? nil : normalizeJavaVersion(value)
        }
        return nil
    }

    /// `1.8.0_412` → `8.0.412`；其余保持原样便于与 CVE 范围比较。
    private static func normalizeJavaVersion(_ raw: String) -> String {
        if raw.hasPrefix("1.8.0_") || raw.hasPrefix("1.8.0-") {
            let suffix = String(raw.dropFirst(6))
            let digits = suffix.prefix { $0.isNumber }
            if !digits.isEmpty {
                return "8.0.\(digits)"
            }
        }
        if raw == "1.8.0" || raw == "1.8" {
            return "8.0.0"
        }
        return raw
    }

    // MARK: - .NET

    private static func dotNetVersion(at appURL: URL) -> String? {
        let fm = FileManager.default
        let contents = appURL.appendingPathComponent("Contents")
        guard fm.fileExists(atPath: contents.path) else { return nil }

        // 1) *.runtimeconfig.json → includedFrameworks Microsoft.NETCore.App
        if let v = findDotNetRuntimeConfigVersion(under: contents) { return v }

        // 2) Microsoft.NETCore.App/<version> 目录名
        if let v = findMicrosoftNETCoreAppFolderVersion(under: contents) { return v }

        // 3) MonoBundle 旁的版本线索（粗粒度）
        let mono = contents.appendingPathComponent("MonoBundle")
        if fm.fileExists(atPath: mono.path) {
            return "mono"
        }
        return nil
    }

    private static func findDotNetRuntimeConfigVersion(under root: URL) -> String? {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return nil }

        var best: String?
        for case let url as URL in enumerator {
            guard url.lastPathComponent.hasSuffix(".runtimeconfig.json") else { continue }
            guard let data = try? Data(contentsOf: url),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let runtimeOptions = obj["runtimeOptions"] as? [String: Any]
            else { continue }

            var candidate: String?
            if let frameworks = runtimeOptions["includedFrameworks"] as? [[String: Any]] {
                for fw in frameworks {
                    if let name = fw["name"] as? String,
                       name == "Microsoft.NETCore.App",
                       let ver = fw["version"] as? String {
                        candidate = ver
                        break
                    }
                }
            }
            if candidate == nil,
               let frameworks = runtimeOptions["frameworks"] as? [[String: Any]] {
                for fw in frameworks {
                    if let name = fw["name"] as? String,
                       name == "Microsoft.NETCore.App",
                       let ver = fw["version"] as? String {
                        candidate = ver
                        break
                    }
                }
            }
            if candidate == nil,
               let framework = runtimeOptions["framework"] as? [String: Any],
               let name = framework["name"] as? String,
               name == "Microsoft.NETCore.App",
               let ver = framework["version"] as? String {
                candidate = ver
            }
            if let ver = candidate {
                if best == nil || versionGreater(ver, best!) {
                    best = ver
                }
            }
        }
        return best
    }

    private static func findMicrosoftNETCoreAppFolderVersion(under root: URL) -> String? {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return nil }

        var best: String?
        for case let url as URL in enumerator {
            if url.lastPathComponent == "Microsoft.NETCore.App" {
                if let children = try? fm.contentsOfDirectory(atPath: url.path) {
                    for child in children where looksLikeDotNetVersion(child) {
                        if best == nil || versionGreater(child, best!) {
                            best = child
                        }
                    }
                }
            }
            // shared/Microsoft.NETCore.App/8.0.11 布局
            let parent = url.deletingLastPathComponent().lastPathComponent
            if parent == "Microsoft.NETCore.App", looksLikeDotNetVersion(url.lastPathComponent) {
                let ver = url.lastPathComponent
                if best == nil || versionGreater(ver, best!) {
                    best = ver
                }
            }
        }
        return best
    }

    private static func looksLikeDotNetVersion(_ s: String) -> Bool {
        let parts = s.split(separator: ".")
        guard parts.count >= 2, parts.count <= 4 else { return false }
        return parts.allSatisfy { $0.allSatisfy(\.isNumber) }
    }

    // MARK: - Unity

    private static func unityVersion(at appURL: URL) -> String? {
        let candidates = [
            appURL.appendingPathComponent("Contents/Resources/Data/globalgamemanagers"),
            appURL.appendingPathComponent("Contents/Resources/Data/data.unity3d"),
            appURL.appendingPathComponent("Contents/Frameworks/UnityPlayer.dylib"),
            appURL.appendingPathComponent("Contents/MacOS/UnityPlayer.dylib"),
        ]
        for url in candidates {
            if let v = scanUnityVersion(in: url) { return v }
        }
        // 扫描 Frameworks 下含 UnityPlayer 的文件
        let fwDir = appURL.appendingPathComponent("Contents/Frameworks")
        if let entries = try? FileManager.default.contentsOfDirectory(atPath: fwDir.path) {
            for entry in entries where entry.contains("UnityPlayer") {
                let url = fwDir.appendingPathComponent(entry)
                if let v = scanUnityVersion(in: url) { return v }
            }
        }
        return nil
    }

    private static func scanUnityVersion(in url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        // 只读文件头 2MB，足够覆盖 globalgamemanagers / dylib 字符串表前段
        let data = handle.readData(ofLength: 2 * 1024 * 1024)
        guard !data.isEmpty, let text = String(data: data, encoding: .ascii) ?? String(data: data, encoding: .isoLatin1) else {
            return nil
        }
        // 2017.1.2f1 … 2022.3.67f2 或 6000.0.58f2
        let pattern = #"((?:20[1-3][0-9]|6000)\.[0-9]+\.[0-9]+[a-z][0-9]+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              let swiftRange = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[swiftRange])
    }

    // MARK: - Flutter

    private static func flutterVersion(at appURL: URL) -> String? {
        let fwDir = appURL.appendingPathComponent("Contents/Frameworks/FlutterMacOS.framework")
        let candidates = [
            fwDir.appendingPathComponent("Versions/A/Resources/Info.plist"),
            fwDir.appendingPathComponent("Resources/Info.plist"),
        ]
        for url in candidates {
            if let v = readPlistBestVersion(at: url) { return v }
        }
        return nil
    }

    // MARK: - Unreal / Godot（P2：尽量提取，无数据则不影响）

    private static func unrealVersion(at appURL: URL) -> String? {
        let candidates = [
            appURL.appendingPathComponent("Contents/UE/Engine/Build/Build.version"),
            appURL.appendingPathComponent("Contents/Engine/Build/Build.version"),
        ]
        for url in candidates {
            guard let data = try? Data(contentsOf: url),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                continue
            }
            let major = obj["MajorVersion"] as? Int
            let minor = obj["MinorVersion"] as? Int
            let patch = obj["PatchVersion"] as? Int
            if let major, let minor, let patch {
                return "\(major).\(minor).\(patch)"
            }
        }
        return nil
    }

    private static func godotVersion(at appURL: URL) -> String? {
        // 可执行文件 strings 中常见 "Godot Engine v4.3.stable"
        let macOS = appURL.appendingPathComponent("Contents/MacOS")
        guard let entries = try? FileManager.default.contentsOfDirectory(atPath: macOS.path) else {
            return nil
        }
        for entry in entries {
            let url = macOS.appendingPathComponent(entry)
            guard let handle = try? FileHandle(forReadingFrom: url) else { continue }
            defer { try? handle.close() }
            let data = handle.readData(ofLength: 4 * 1024 * 1024)
            guard let text = String(data: data, encoding: .ascii) ?? String(data: data, encoding: .isoLatin1)
            else { continue }
            let pattern = #"[Gg]odot(?: Engine)? v?([0-9]+\.[0-9]+(?:\.[0-9]+)?(?:\.[a-z0-9.]+)?)"#
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)),
               let r = Range(match.range(at: 1), in: text) {
                return String(text[r])
            }
        }
        return nil
    }

    // MARK: - Helpers

    private static func readPlistBestVersion(at url: URL) -> String? {
        guard let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        let short = plist["CFBundleShortVersionString"] as? String
        let build = plist["CFBundleVersion"] as? String
        return preferRicherVersion(short, build)
    }

    /// 优先返回分量更多的版本（如 Qt Short=6.9、Version=6.9.3 → 取 6.9.3）
    private static func preferRicherVersion(_ a: String?, _ b: String?) -> String? {
        switch (a, b) {
        case let (x?, y?):
            let cx = SecurityAnalyzer.parseVersionComponents(x)
            let cy = SecurityAnalyzer.parseVersionComponents(y)
            if cy.count > cx.count { return y }
            if cx.count > cy.count { return x }
            return versionGreater(y, x) ? y : x
        case let (x?, nil): return x
        case let (nil, y?): return y
        default: return nil
        }
    }

    /// 比较两个版本字符串（"3.12" > "3.11"，"3.9" > "2.7"）
    private static func versionGreater(_ a: String, _ b: String) -> Bool {
        let partsA = SecurityAnalyzer.parseVersionComponents(a)
        let partsB = SecurityAnalyzer.parseVersionComponents(b)
        let count = max(partsA.count, partsB.count)
        for i in 0..<count {
            let va = i < partsA.count ? partsA[i] : 0
            let vb = i < partsB.count ? partsB[i] : 0
            if va != vb { return va > vb }
        }
        return false
    }
}
