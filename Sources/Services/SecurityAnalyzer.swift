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
    /// 受影响的框架标识，与 FrameworkVersionExtractor 的 key 一致（"electron"/"qt"/"python"/"cef"）
    let framework: String

    var severityColor: String {
        switch severity {
        case .critical: return "red"
        case .high: return "orange"
        case .medium: return "yellow"
        case .low: return "blue"
        }
    }

    // 旧 JSON 文件中没有 framework 字段，解码时默认为 "electron"
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id                   = try c.decode(String.self,   forKey: .id)
        cveId                = try c.decode(String.self,   forKey: .cveId)
        severity             = try c.decode(Severity.self, forKey: .severity)
        summary              = try c.decode(String.self,   forKey: .summary)
        affectedVersionRange = try c.decode(String.self,   forKey: .affectedVersionRange)
        recordedAt           = try c.decode(String.self,   forKey: .recordedAt)
        framework            = try c.decodeIfPresent(String.self, forKey: .framework) ?? "electron"
    }

    enum CodingKeys: String, CodingKey {
        case id, cveId, severity, summary, affectedVersionRange, recordedAt, framework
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
            return issues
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

        // Electron
        if app.detectedFrameworks.contains(.electron),
           let versionStr = app.electronDetail?.electronVersion {
            let comps = versionStr.split(separator: ".").compactMap { Int($0) }
            if let major = comps.first, major < minSafeElectronMajor {
                issues.append(contentsOf: matchedIssues(
                    framework: "electron",
                    major: major,
                    minor: comps.count > 1 ? comps[1] : 0,
                    patch: comps.count > 2 ? comps[2] : 0
                ))
            }
        }

        // Qt
        if app.detectedFrameworks.contains(.qt),
           let versionStr = app.frameworkVersions["qt"] {
            let comps = versionStr.split(separator: ".").compactMap { Int($0) }
            if let major = comps.first {
                issues.append(contentsOf: matchedIssues(
                    framework: "qt",
                    major: major,
                    minor: comps.count > 1 ? comps[1] : 0,
                    patch: comps.count > 2 ? comps[2] : 0
                ))
            }
        }

        // Python
        if app.detectedFrameworks.contains(.python),
           let versionStr = app.frameworkVersions["python"] {
            let comps = versionStr.split(separator: ".").compactMap { Int($0) }
            if let major = comps.first {
                issues.append(contentsOf: matchedIssues(
                    framework: "python",
                    major: major,
                    minor: comps.count > 1 ? comps[1] : 0,
                    patch: comps.count > 2 ? comps[2] : 0
                ))
            }
        }

        return issues
    }

    private static func matchedIssues(framework: String, major: Int, minor: Int, patch: Int) -> [SecurityIssue] {
        allVulnerabilities.filter { issue in
            issue.framework == framework &&
            isVersionAffected(major: major, minor: minor, patch: patch, rangeDescription: issue.affectedVersionRange)
        }
    }

    static func highestSeverity(issues: [SecurityIssue]) -> SecurityIssue.Severity? {
        if issues.contains(where: { $0.severity == .critical }) { return .critical }
        if issues.contains(where: { $0.severity == .high }) { return .high }
        if issues.contains(where: { $0.severity == .medium }) { return .medium }
        if issues.contains(where: { $0.severity == .low }) { return .low }
        return nil
    }

    // 版本范围解析：检查 "< X.Y.Z" 格式（逗号分隔的多条支持线）
    // Electron 风格（每个 major 一条）：只与同 major 的修复点比较；无对应线时，
    // major 低于所列最高 major 视为受影响（EOL / 缺口版本）。
    // Python/Qt 风格（同一 major 多条 minor 线）：按 major.minor 匹配支持线。
    private static func isVersionAffected(major: Int, minor: Int, patch: Int, rangeDescription: String) -> Bool {
        var limits: [(major: Int, minor: Int, patch: Int)] = []
        for part in rangeDescription.components(separatedBy: ", ") {
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("< ") else { continue }
            let versionPart = String(trimmed.dropFirst(2))
            let vComponents = versionPart.split(separator: ".").compactMap { Int($0) }
            guard let limitMajor = vComponents.first else { continue }
            limits.append((
                limitMajor,
                vComponents.count > 1 ? vComponents[1] : 0,
                vComponents.count > 2 ? vComponents[2] : 0
            ))
        }
        guard !limits.isEmpty else { return false }

        let uniqueMajors = Set(limits.map(\.major))
        if uniqueMajors.count == limits.count {
            // One bound per major (Electron-style support lines).
            if let bound = limits.first(where: { $0.major == major }) {
                if minor != bound.minor { return minor < bound.minor }
                return patch < bound.patch
            }
            guard let maxMajor = limits.map(\.major).max() else { return false }
            return major < maxMajor
        }

        // Multiple bounds share a major (Python/Qt-style major.minor lines).
        if let bound = limits.first(where: { $0.major == major && $0.minor == minor }) {
            return patch < bound.patch
        }
        guard let maxLine = limits.max(by: {
            ($0.major, $0.minor) < ($1.major, $1.minor)
        }) else { return false }
        return (major, minor) < (maxLine.major, maxLine.minor)
    }

    private static func parseDate(_ value: String) -> Date? {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: value)
    }
}
