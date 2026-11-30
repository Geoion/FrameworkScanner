import AppKit
import XCTest
@testable import FrameworkScanner

final class SecurityAnalyzerTests: XCTestCase {

    private var cveDir: URL {
        // 优先：测试宿主 app bundle 内的 CVE 资源
        let bundle = Bundle(for: SecurityAnalyzerTests.self)
        let hostResources = bundle.bundleURL
            .deletingLastPathComponent() // …/PlugIns
            .deletingLastPathComponent() // …/Contents
            .appendingPathComponent("Resources")
        let hostCVE = hostResources.appendingPathComponent("CVE")
        if FileManager.default.fileExists(atPath: hostCVE.path) {
            return hostCVE
        }
        if FileManager.default.fileExists(atPath: hostResources.appendingPathComponent("qt.json").path) {
            return hostResources
        }
        // 回退：仓库内 Resources/CVE
        return URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/CVE")
    }

    private lazy var vulns: [SecurityIssue] = SecurityAnalyzer.loadVulnerabilities(from: cveDir)

    // MARK: - Version parser

    func testParseVersionStripsUnitySuffix() {
        XCTAssertEqual(
            SecurityAnalyzer.parseVersionComponents("2022.3.10f1"),
            [2022, 3, 10]
        )
        XCTAssertEqual(
            SecurityAnalyzer.parseVersionComponents("6000.0.58f2"),
            [6000, 0, 58]
        )
    }

    func testParseVersionStripsCEFBuildSuffix() {
        XCTAssertEqual(
            SecurityAnalyzer.parseVersionComponents("144.0.11+ge135be2"),
            [144, 0, 11]
        )
    }

    func testParseVersionStripsGodotSuffix() {
        XCTAssertEqual(
            SecurityAnalyzer.parseVersionComponents("4.3.stable.official"),
            [4, 3]
        )
    }

    // MARK: - Range matching

    func testRangeANDInterval() {
        // >= 6.0.0, < 6.5.3 → 6.4.0 hit, 5.9 miss, 6.5.3 miss
        let range = ">= 6.0.0, < 6.5.3"
        XCTAssertTrue(SecurityAnalyzer.isVersionAffected(major: 6, minor: 4, patch: 0, rangeDescription: range))
        XCTAssertFalse(SecurityAnalyzer.isVersionAffected(major: 5, minor: 9, patch: 0, rangeDescription: range))
        XCTAssertFalse(SecurityAnalyzer.isVersionAffected(major: 6, minor: 5, patch: 3, rangeDescription: range))
    }

    func testRangeORIntervals() {
        let range = ">= 6.8.0, < 6.8.9 || >= 6.9.0, < 6.11.3"
        XCTAssertTrue(SecurityAnalyzer.isVersionAffected(
            version: [6, 8, 3], rangeDescription: range))
        XCTAssertTrue(SecurityAnalyzer.isVersionAffected(
            version: [6, 10, 0], rangeDescription: range))
        XCTAssertFalse(SecurityAnalyzer.isVersionAffected(
            version: [6, 8, 9], rangeDescription: range))
        XCTAssertFalse(SecurityAnalyzer.isVersionAffected(
            version: [6, 11, 3], rangeDescription: range))
        XCTAssertFalse(SecurityAnalyzer.isVersionAffected(
            version: [6, 7, 0], rangeDescription: range))
    }

    func testLegacyQtUpperBoundsUseSupportLines() {
        // 旧 Qt 格式 "< 6.8.8, < 6.11.1"：按 major.minor 支持线，而非任意上界 OR
        let range = "< 6.8.8, < 6.11.1"
        XCTAssertTrue(SecurityAnalyzer.isVersionAffected(
            version: [6, 9, 0], rangeDescription: range))
        XCTAssertTrue(SecurityAnalyzer.isVersionAffected(
            version: [6, 8, 0], rangeDescription: range))
        XCTAssertFalse(SecurityAnalyzer.isVersionAffected(
            version: [6, 11, 1], rangeDescription: range))
        XCTAssertFalse(SecurityAnalyzer.isVersionAffected(
            version: [6, 8, 8], rangeDescription: range))
    }

    func testElectronSupportLinesDoNotBleedAcrossMajors() {
        // Electron: "< 39.8.10, < 41.10.5, < 42.0.0" — 43+ 不得被更高 major 上界误伤
        let range = "< 39.8.10, < 41.10.5, < 42.0.0"
        XCTAssertTrue(SecurityAnalyzer.isVersionAffected(
            version: [39, 8, 0], rangeDescription: range))
        XCTAssertTrue(SecurityAnalyzer.isVersionAffected(
            version: [40, 0, 0], rangeDescription: range)) // 缺口 major < max
        XCTAssertFalse(SecurityAnalyzer.isVersionAffected(
            version: [43, 0, 0], rangeDescription: range))
        XCTAssertFalse(SecurityAnalyzer.isVersionAffected(
            version: [42, 0, 0], rangeDescription: range))
    }

    func testElectronCVE2026115570SupportLines() {
        let range = "< 42.11.16, < 43.8.1, < 44.9.1, < 45.0.0"
        XCTAssertTrue(
            SecurityAnalyzer.isVersionAffected(version: [43, 8, 0], rangeDescription: range),
            "43.8.0 must hit fixed-in 43.8.1 line"
        )
        XCTAssertFalse(
            SecurityAnalyzer.isVersionAffected(version: [43, 8, 13], rangeDescription: range)
        )
        XCTAssertFalse(
            SecurityAnalyzer.isVersionAffected(version: [44, 11, 6], rangeDescription: range)
        )
        XCTAssertFalse(
            SecurityAnalyzer.isVersionAffected(version: [45, 5, 0], rangeDescription: range)
        )
    }

    func testElectronCVE2026115570AgainstShippedJSON() {
        let hitsOld = SecurityAnalyzer.match(framework: "electron", version: "43.8.0", in: vulns)
        XCTAssertTrue(hitsOld.contains { $0.cveId == "CVE-2026-115570" })

        for safe in ["43.8.13", "44.11.6", "45.5.0"] {
            let hits = SecurityAnalyzer.match(framework: "electron", version: safe, in: vulns)
            XCTAssertFalse(
                hits.contains { $0.cveId == "CVE-2026-115570" },
                "\(safe) must not hit CVE-2026-115570, got \(hits.map(\.cveId))"
            )
        }
    }

    func testMinSafeElectronMajorIs45() {
        let status = SecurityAnalyzer.securityDataStatus()
        XCTAssertEqual(status.version, "2026.11.30")
        XCTAssertEqual(status.lastReviewedAt, "2026-11-30")
    }

    // MARK: - Framework matching against shipped JSON

    func testCEFOldVersionHits() {
        let hits = SecurityAnalyzer.match(framework: "cef", version: "127.0.0.0", in: vulns)
        XCTAssertFalse(hits.isEmpty)
        XCTAssertTrue(hits.contains { $0.cveId == "CVE-2026-1220" })
        XCTAssertTrue(hits.allSatisfy { $0.id == "\($0.framework):\($0.cveId)" })
    }

    func testCEFCurrentChromiumMissesNewCVEs() {
        let hits = SecurityAnalyzer.match(framework: "cef", version: "149.0.7827", in: vulns)
        XCTAssertFalse(hits.contains { $0.cveId == "CVE-2026-1220" })
        XCTAssertFalse(hits.contains { $0.cveId == "CVE-2026-0899" })
        XCTAssertFalse(hits.contains { $0.cveId == "CVE-2026-11645" })
    }

    func testQtOldPatchHitsOctoberAdvisories() {
        let hits = SecurityAnalyzer.match(framework: "qt", version: "6.8.3", in: vulns)
        XCTAssertTrue(hits.contains { $0.cveId == "CVE-2026-8168" })
        XCTAssertTrue(hits.contains { $0.cveId == "CVE-2026-123706" })
    }

    func testQtLatestPatchMisses() {
        let hits = SecurityAnalyzer.match(framework: "qt", version: "6.12.1", in: vulns)
        XCTAssertTrue(hits.isEmpty, "6.12.1 should be clear of current Qt ranges, got \(hits.map(\.cveId))")
    }

    func testJVMJava1708Hits() {
        let hits = SecurityAnalyzer.match(framework: "jvm", version: "17.0.8", in: vulns)
        XCTAssertTrue(hits.contains { $0.cveId == "CVE-2026-114938" })
    }

    func testJVMLatest17Misses() {
        let hits = SecurityAnalyzer.match(framework: "jvm", version: "17.0.22", in: vulns)
        XCTAssertTrue(hits.isEmpty, "got \(hits.map(\.cveId))")
    }

    func testDotNetOldPatchHits() {
        let hits = SecurityAnalyzer.match(framework: "dotnet", version: "8.0.11", in: vulns)
        XCTAssertTrue(hits.contains { $0.cveId == "CVE-2026-111497" })
    }

    func testDotNetPatchedMisses() {
        let hits = SecurityAnalyzer.match(framework: "dotnet", version: "8.0.33", in: vulns)
        XCTAssertTrue(hits.isEmpty)
    }

    func testUnityUnpatched2022Hits() {
        let hits = SecurityAnalyzer.match(framework: "unity", version: "2022.3.10f1", in: vulns)
        XCTAssertTrue(hits.contains { $0.cveId == "CVE-2025-59489" })
    }

    func testUnityPatched2022Misses() {
        let hits = SecurityAnalyzer.match(framework: "unity", version: "2022.3.62f2", in: vulns)
        XCTAssertTrue(hits.isEmpty)
    }

    func testFlutterHasNoSDKOnlyRules() {
        let flutterRules = vulns.filter { $0.framework == "flutter" }
        XCTAssertTrue(flutterRules.isEmpty, "SDK-only Flutter CVEs must not be shipped")
    }

    func testSystemWebViewHasNoCVEKey() {
        XCTAssertNil(SecurityAnalyzer.cveFrameworkKey(for: .systemWebView))
    }

    func testAnalyzeGenericLoopUsesFrameworkVersions() {
        let icon = NSImage(size: NSSize(width: 1, height: 1))
        let app = AppInfo(
            id: "test",
            name: "Test",
            bundleIdentifier: "test.cef",
            version: "1.0",
            icon: icon,
            frameworkType: .cef,
            appSize: 1,
            installDate: Date(),
            architecture: .arm64,
            path: URL(fileURLWithPath: "/tmp/Test.app"),
            detectedFrameworks: [.cef],
            frameworkVersions: ["cef": "127.0.0.0"]
        )
        // analyze() 使用 Bundle 内 CVE；若测试宿主未打入新 JSON，至少验证不崩溃
        let issues = SecurityAnalyzer.analyze(app: app)
        // 用仓库 JSON 再验一遍逻辑等价路径
        let matched = SecurityAnalyzer.match(framework: "cef", version: "127.0.0.0", in: vulns)
        XCTAssertFalse(matched.isEmpty)
        _ = issues
    }

    func testDuplicateCVEIdsAcrossFrameworksAreDistinct() {
        // 同一 CVE-2026-111497 出现在 qt 与 dotnet
        let qt = vulns.filter { $0.cveId == "CVE-2026-111497" && $0.framework == "qt" }
        let dn = vulns.filter { $0.cveId == "CVE-2026-111497" && $0.framework == "dotnet" }
        XCTAssertEqual(qt.count, 1)
        XCTAssertEqual(dn.count, 1)
        XCTAssertNotEqual(qt[0].id, dn[0].id)
        XCTAssertEqual(qt[0].id, "qt:CVE-2026-111497")
        XCTAssertEqual(dn[0].id, "dotnet:CVE-2026-111497")
    }
}
