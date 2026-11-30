import Foundation

// MARK: - Security Issue

struct SecurityIssue: Identifiable, Equatable, Codable {
    enum Severity: String, Equatable, Codable {
        case critical = "critical"
        case high = "high"
        case medium = "medium"
        case low = "low"
    }

    let id: String
    let cveId: String
    let severity: Severity
    let summary: String
    let affectedVersionRange: String
    let recordedAt: String
    /// 受影响的框架标识，与 FrameworkVersionExtractor 的 key 一致
    let framework: String
    let sourceURL: String?
    let publishedAt: String?

    var severityColor: String {
        switch severity {
        case .critical: return "red"
        case .high: return "orange"
        case .medium: return "yellow"
        case .low: return "blue"
        }
    }

    init(
        id: String,
        cveId: String,
        severity: Severity,
        summary: String,
        affectedVersionRange: String,
        recordedAt: String,
        framework: String,
        sourceURL: String? = nil,
        publishedAt: String? = nil
    ) {
        self.id = id
        self.cveId = cveId
        self.severity = severity
        self.summary = summary
        self.affectedVersionRange = affectedVersionRange
        self.recordedAt = recordedAt
        self.framework = framework
        self.sourceURL = sourceURL
        self.publishedAt = publishedAt
    }

    // 旧 JSON 文件中没有 framework 字段，解码时默认为 "electron"
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let cveId = try c.decode(String.self, forKey: .cveId)
        let framework = try c.decodeIfPresent(String.self, forKey: .framework) ?? "electron"
        let rawId = try c.decode(String.self, forKey: .id)
        // 稳定唯一 id：同一 CVE 可出现在多个 framework 文件中
        let stableId = "\(framework):\(cveId)"
        id = rawId.contains(":") ? rawId : stableId
        self.cveId = cveId
        severity = try c.decode(Severity.self, forKey: .severity)
        summary = try c.decode(String.self, forKey: .summary)
        affectedVersionRange = try c.decode(String.self, forKey: .affectedVersionRange)
        recordedAt = try c.decode(String.self, forKey: .recordedAt)
        self.framework = framework
        sourceURL = try c.decodeIfPresent(String.self, forKey: .sourceURL)
        publishedAt = try c.decodeIfPresent(String.self, forKey: .publishedAt)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(cveId, forKey: .cveId)
        try c.encode(severity, forKey: .severity)
        try c.encode(summary, forKey: .summary)
        try c.encode(affectedVersionRange, forKey: .affectedVersionRange)
        try c.encode(recordedAt, forKey: .recordedAt)
        try c.encode(framework, forKey: .framework)
        try c.encodeIfPresent(sourceURL, forKey: .sourceURL)
        try c.encodeIfPresent(publishedAt, forKey: .publishedAt)
    }

    enum CodingKeys: String, CodingKey {
        case id, cveId, severity, summary, affectedVersionRange, recordedAt, framework, sourceURL, publishedAt
    }
}

struct SecurityDataStatus: Equatable {
    let version: String
    let lastReviewedAt: String
    let daysSinceReview: Int
    let reminderThresholdDays: Int

    var isStale: Bool {
        daysSinceReview >= reminderThresholdDays
    }

    var daysUntilReminder: Int {
        max(0, reminderThresholdDays - daysSinceReview)
    }
}

// MARK: - Security Analyzer

struct SecurityAnalyzer {
    // SECURITY_RULES_METADATA_START
    private static let securityRulesVersion = "2026.11.30"
    private static let securityRulesLastReviewedAt = "2026-11-30"
    private static let securityRulesReminderThresholdDays = 30
    // SECURITY_RULES_METADATA_END

    // 已知安全的最低 Electron 主版本（由 scripts/update_security_rules.sh 根据 CVE 数据自动计算）
    private static let minSafeElectronMajor = 45

    /// FrameworkType → CVE JSON `framework` key。systemWebView 明确排除。
    static func cveFrameworkKey(for type: FrameworkType) -> String? {
        switch type {
        case .electron: return "electron"
        case .qt: return "qt"
        case .python: return "python"
        case .cef, .nwjs: return "cef"
        case .javaJVM, .compose: return "jvm"
        case .dotNet, .maui, .avalonia, .photino: return "dotnet"
        case .unity: return "unity"
        case .flutter: return "flutter"
        case .unreal: return "unreal"
        case .godot: return "godot"
        case .systemWebView:
            return nil
        default:
            return nil
        }
    }

    // 从 Resources/CVE/*.json 加载所有框架的 CVE 数据
    // 注意：XcodeGen 以文件引用方式打包资源，构建产物中 CVE 的 JSON 会被平铺到
    // Resources 根目录而非 CVE/ 子目录，因此需在子目录不存在时回退到资源根目录。
    private static let allVulnerabilities: [SecurityIssue] = loadAllCVEs()

    private static func loadAllCVEs() -> [SecurityIssue] {
        guard let resourceURL = Bundle.main.resourceURL else {
            return []
        }
        let cveDir = resourceURL.appendingPathComponent("CVE")
        let searchDir = FileManager.default.fileExists(atPath: cveDir.path) ? cveDir : resourceURL
        let jsonFiles = (try? FileManager.default.contentsOfDirectory(
            at: searchDir,
            includingPropertiesForKeys: nil
        ).filter { $0.pathExtension == "json" }) ?? []

        let decoder = JSONDecoder()
        return jsonFiles.sorted { $0.lastPathComponent < $1.lastPathComponent }.flatMap { url -> [SecurityIssue] in
            guard let data = try? Data(contentsOf: url),
                  let issues = try? decoder.decode([SecurityIssue].self, from: data) else {
                return []
            }
            return issues.map { issue in
                let stableId = "\(issue.framework):\(issue.cveId)"
                guard issue.id != stableId else { return issue }
                return SecurityIssue(
                    id: stableId,
                    cveId: issue.cveId,
                    severity: issue.severity,
                    summary: issue.summary,
                    affectedVersionRange: issue.affectedVersionRange,
                    recordedAt: issue.recordedAt,
                    framework: issue.framework,
                    sourceURL: issue.sourceURL,
                    publishedAt: issue.publishedAt
                )
            }
        }
    }

    /// 测试 / 脚本用：从任意目录加载 CVE JSON（绕过 Bundle）。
    static func loadVulnerabilities(from directory: URL) -> [SecurityIssue] {
        let jsonFiles = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        ).filter { $0.pathExtension == "json" }) ?? []
        let decoder = JSONDecoder()
        return jsonFiles.sorted { $0.lastPathComponent < $1.lastPathComponent }.flatMap { url -> [SecurityIssue] in
            guard let data = try? Data(contentsOf: url),
                  let issues = try? decoder.decode([SecurityIssue].self, from: data) else {
                return []
            }
            return issues.map { issue in
                SecurityIssue(
                    id: "\(issue.framework):\(issue.cveId)",
                    cveId: issue.cveId,
                    severity: issue.severity,
                    summary: issue.summary,
                    affectedVersionRange: issue.affectedVersionRange,
                    recordedAt: issue.recordedAt,
                    framework: issue.framework,
                    sourceURL: issue.sourceURL,
                    publishedAt: issue.publishedAt
                )
            }
        }
    }

    static func securityDataStatus(referenceDate: Date = Date()) -> SecurityDataStatus {
        let parsed = parseDate(securityRulesLastReviewedAt) ?? .distantPast
        let start = Calendar.current.startOfDay(for: parsed)
        let now = Calendar.current.startOfDay(for: referenceDate)
        let age = max(0, Calendar.current.dateComponents([.day], from: start, to: now).day ?? 0)

        return SecurityDataStatus(
            version: securityRulesVersion,
            lastReviewedAt: securityRulesLastReviewedAt,
            daysSinceReview: age,
            reminderThresholdDays: securityRulesReminderThresholdDays
        )
    }

    static func analyze(app: AppInfo) -> [SecurityIssue] {
        var issues: [SecurityIssue] = []
        var seenIds = Set<String>()

        // Electron：保留官方 advisory + minSafeElectronMajor 门槛
        if app.detectedFrameworks.contains(.electron),
           let versionStr = app.electronDetail?.electronVersion {
            let comps = parseVersionComponents(versionStr)
            if let major = comps.first, major < minSafeElectronMajor {
                for issue in matchedIssues(framework: "electron", version: comps) {
                    if seenIds.insert(issue.id).inserted {
                        issues.append(issue)
                    }
                }
            }
        }

        // 通用循环：按已提取版本 + 检测到的框架 key 匹配
        var keysToCheck: [String: [Int]] = [:]
        for (key, versionStr) in app.frameworkVersions {
            let comps = parseVersionComponents(versionStr)
            guard !comps.isEmpty else { continue }
            keysToCheck[key] = comps
        }
        for type in app.detectedFrameworks {
            guard let key = cveFrameworkKey(for: type), key != "electron" else { continue }
            if keysToCheck[key] == nil, let versionStr = app.frameworkVersions[key] {
                let comps = parseVersionComponents(versionStr)
                if !comps.isEmpty { keysToCheck[key] = comps }
            }
        }

        for (key, comps) in keysToCheck.sorted(by: { $0.key < $1.key }) {
            guard key != "electron" else { continue }
            for issue in matchedIssues(framework: key, version: comps) {
                if seenIds.insert(issue.id).inserted {
                    issues.append(issue)
                }
            }
        }

        return issues
    }

    /// 对给定 framework key + 版本字符串匹配 CVE（供测试直接调用）。
    static func match(framework: String, version: String, in vulnerabilities: [SecurityIssue]? = nil) -> [SecurityIssue] {
        let comps = parseVersionComponents(version)
        guard !comps.isEmpty else { return [] }
        let source = vulnerabilities ?? allVulnerabilities
        return source.filter { issue in
            issue.framework == framework &&
            isVersionAffected(version: comps, rangeDescription: issue.affectedVersionRange)
        }.map { issue in
            let stableId = "\(issue.framework):\(issue.cveId)"
            guard issue.id != stableId else { return issue }
            return SecurityIssue(
                id: stableId,
                cveId: issue.cveId,
                severity: issue.severity,
                summary: issue.summary,
                affectedVersionRange: issue.affectedVersionRange,
                recordedAt: issue.recordedAt,
                framework: issue.framework,
                sourceURL: issue.sourceURL,
                publishedAt: issue.publishedAt
            )
        }
    }

    private static func matchedIssues(framework: String, version: [Int]) -> [SecurityIssue] {
        allVulnerabilities.filter { issue in
            issue.framework == framework &&
            isVersionAffected(version: version, rangeDescription: issue.affectedVersionRange)
        }
    }

    static func highestSeverity(issues: [SecurityIssue]) -> SecurityIssue.Severity? {
        if issues.contains(where: { $0.severity == .critical }) { return .critical }
        if issues.contains(where: { $0.severity == .high }) { return .high }
        if issues.contains(where: { $0.severity == .medium }) { return .medium }
        if issues.contains(where: { $0.severity == .low }) { return .low }
        return nil
    }

    // MARK: - Version parsing & range matching

    /// 剥离 Unity `f1` / CEF `+g…` / Godot `.stable` 等后缀后，拆成整数分量。
    static func parseVersionComponents(_ raw: String) -> [Int] {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let plus = s.firstIndex(of: "+") {
            s = String(s[..<plus])
        }
        if let dash = s.firstIndex(of: "-") {
            s = String(s[..<dash])
        }
        // Unity: 2022.3.10f1 / 6000.0.58f2 → 丢掉字母及之后的构建号后缀，保留点分数字
        if let idx = s.firstIndex(where: { $0.isLetter }) {
            s = String(s[..<idx])
        }
        // 去掉末尾残留的点
        while s.hasSuffix(".") { s.removeLast() }
        let parts = s.split(separator: ".").compactMap { part -> Int? in
            let digits = part.prefix { $0.isNumber }
            return digits.isEmpty ? nil : Int(digits)
        }
        return parts
    }

    /// 版本范围语法：
    /// - 区间用 `||` 分隔（OR）
    /// - 区间内约束用 `,` 分隔（AND），支持 `>=` `>` `<=` `<`
    /// - 仅上界列表（Electron / Python / 旧 Qt）：按支持线语义匹配（PR #7），
    ///   不是简单「任意上界 OR」——避免 43.x 被 `< 45.0.0` 误伤
    static func isVersionAffected(version: [Int], rangeDescription: String) -> Bool {
        let trimmed = rangeDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !version.isEmpty else { return false }

        let intervals = trimmed.components(separatedBy: "||").map {
            $0.trimmingCharacters(in: .whitespaces)
        }.filter { !$0.isEmpty }

        return intervals.contains { interval in
            let constraints = splitConstraints(interval)
            guard !constraints.isEmpty else { return false }

            if constraints.allSatisfy({ isUpperBoundOnly($0) }) {
                return isAffectedBySupportLines(version: version, constraints: constraints)
            }

            return constraints.allSatisfy { matchesConstraint(version: version, constraint: $0) }
        }
    }

    /// 兼容旧调用点（major/minor/patch）。
    static func isVersionAffected(major: Int, minor: Int, patch: Int, rangeDescription: String) -> Bool {
        isVersionAffected(version: [major, minor, patch], rangeDescription: rangeDescription)
    }

    /// Electron：每个 major 一条修复线，只与同 major 比较；无对应线且 major 低于所列最高 major → 受影响。
    /// Python/Qt：同一 major 多条 minor 线，按 major.minor 匹配。
    private static func isAffectedBySupportLines(version: [Int], constraints: [String]) -> Bool {
        struct Bound {
            let components: [Int]
            let inclusive: Bool
            var major: Int { components[0] }
            var minor: Int { components.count > 1 ? components[1] : 0 }
        }

        var limits: [Bound] = []
        for constraint in constraints {
            let t = constraint.trimmingCharacters(in: .whitespaces)
            let inclusive: Bool
            let rest: String
            if t.hasPrefix("<=") {
                inclusive = true
                rest = String(t.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            } else if t.hasPrefix("<") {
                inclusive = false
                rest = String(t.dropFirst(1)).trimmingCharacters(in: .whitespaces)
            } else {
                continue
            }
            let comps = parseVersionComponents(rest)
            guard !comps.isEmpty else { continue }
            limits.append(Bound(components: comps, inclusive: inclusive))
        }
        guard !limits.isEmpty else { return false }

        let uniqueMajors = Set(limits.map(\.major))
        if uniqueMajors.count == limits.count {
            // One bound per major (Electron-style support lines).
            if let bound = limits.first(where: { $0.major == version[0] }) {
                let cmp = compareVersions(version, bound.components)
                return bound.inclusive ? cmp != .orderedDescending : cmp == .orderedAscending
            }
            guard let maxMajor = limits.map(\.major).max() else { return false }
            return version[0] < maxMajor
        }

        // Multiple bounds share a major (Python/Qt-style major.minor lines).
        if version.count >= 2,
           let bound = limits.first(where: { $0.major == version[0] && $0.minor == version[1] }) {
            let cmp = compareVersions(version, bound.components)
            return bound.inclusive ? cmp != .orderedDescending : cmp == .orderedAscending
        }
        guard let maxLine = limits.max(by: {
            ($0.major, $0.minor) < ($1.major, $1.minor)
        }) else { return false }
        let currentMinor = version.count > 1 ? version[1] : 0
        return (version[0], currentMinor) < (maxLine.major, maxLine.minor)
    }

    private static func splitConstraints(_ interval: String) -> [String] {
        var result: [String] = []
        var current = ""
        var i = interval.startIndex
        while i < interval.endIndex {
            if interval[i] == "," {
                let piece = current.trimmingCharacters(in: .whitespaces)
                if !piece.isEmpty { result.append(piece) }
                current = ""
                i = interval.index(after: i)
                if i < interval.endIndex && interval[i] == " " {
                    i = interval.index(after: i)
                }
            } else {
                current.append(interval[i])
                i = interval.index(after: i)
            }
        }
        let piece = current.trimmingCharacters(in: .whitespaces)
        if !piece.isEmpty { result.append(piece) }
        return result
    }

    private static func isUpperBoundOnly(_ constraint: String) -> Bool {
        let t = constraint.trimmingCharacters(in: .whitespaces)
        return t.hasPrefix("<=") || t.hasPrefix("<")
    }

    private static func matchesConstraint(version: [Int], constraint: String) -> Bool {
        let t = constraint.trimmingCharacters(in: .whitespaces)
        let ops: [(String, (ComparisonResult) -> Bool)] = [
            (">=", { $0 != .orderedAscending }),
            ("<=", { $0 != .orderedDescending }),
            (">", { $0 == .orderedDescending }),
            ("<", { $0 == .orderedAscending }),
        ]
        for (op, predicate) in ops {
            if t.hasPrefix(op) {
                var rest = String(t.dropFirst(op.count))
                if rest.hasPrefix(" ") { rest = String(rest.dropFirst()) }
                let limit = parseVersionComponents(rest)
                guard !limit.isEmpty else { return false }
                return predicate(compareVersions(version, limit))
            }
        }
        return false
    }

    private static func compareVersions(_ a: [Int], _ b: [Int]) -> ComparisonResult {
        let count = max(a.count, b.count)
        for i in 0..<count {
            let va = i < a.count ? a[i] : 0
            let vb = i < b.count ? b[i] : 0
            if va < vb { return .orderedAscending }
            if va > vb { return .orderedDescending }
        }
        return .orderedSame
    }

    private static func parseDate(_ value: String) -> Date? {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: value)
    }
}
