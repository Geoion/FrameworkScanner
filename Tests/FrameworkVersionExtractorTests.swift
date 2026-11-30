import XCTest
@testable import FrameworkScanner

final class FrameworkVersionExtractorTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("FrameworkVersionExtractorTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempRoot)
    }

    func testExtractCEFVersionFromPlist() throws {
        let app = try makeAppSkeleton(name: "CEFApp")
        let fw = app.appendingPathComponent(
            "Contents/Frameworks/Chromium Embedded Framework.framework/Resources"
        )
        try FileManager.default.createDirectory(at: fw, withIntermediateDirectories: true)
        try writePlist(
            at: fw.appendingPathComponent("Info.plist"),
            short: "127.0.0.0",
            version: "0.0"
        )

        let versions = FrameworkVersionExtractor.extract(at: app, for: [.cef])
        XCTAssertEqual(versions["cef"], "127.0.0.0")
    }

    func testExtractQtPrefersFullerBundleVersion() throws {
        let app = try makeAppSkeleton(name: "QtApp")
        let fw = app.appendingPathComponent(
            "Contents/Frameworks/QtCore.framework/Versions/A/Resources"
        )
        try FileManager.default.createDirectory(at: fw, withIntermediateDirectories: true)
        try writePlist(
            at: fw.appendingPathComponent("Info.plist"),
            short: "6.9",
            version: "6.9.3"
        )

        let versions = FrameworkVersionExtractor.extract(at: app, for: [.qt])
        XCTAssertEqual(versions["qt"], "6.9.3")
    }

    func testExtractJVMFromReleaseFile() throws {
        let app = try makeAppSkeleton(name: "JVMApp")
        let home = app.appendingPathComponent(
            "Contents/PlugIns/Runtime.jre/Contents/Home"
        )
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try """
        JAVA_VERSION="17.0.8"
        OS_NAME="Darwin"
        """.write(to: home.appendingPathComponent("release"), atomically: true, encoding: .utf8)

        let versions = FrameworkVersionExtractor.extract(at: app, for: [.javaJVM])
        XCTAssertEqual(versions["jvm"], "17.0.8")
    }

    func testExtractDotNetFromRuntimeConfig() throws {
        let app = try makeAppSkeleton(name: "DotNetApp")
        let macOS = app.appendingPathComponent("Contents/MacOS")
        let json = """
        {
          "runtimeOptions": {
            "tfm": "net8.0",
            "includedFrameworks": [
              { "name": "Microsoft.NETCore.App", "version": "8.0.11" }
            ]
          }
        }
        """
        try json.write(
            to: macOS.appendingPathComponent("App.runtimeconfig.json"),
            atomically: true,
            encoding: .utf8
        )

        let versions = FrameworkVersionExtractor.extract(at: app, for: [.dotNet])
        XCTAssertEqual(versions["dotnet"], "8.0.11")
    }

    func testExtractDotNetForAvaloniaUsesSameKey() throws {
        let app = try makeAppSkeleton(name: "AvaloniaApp")
        let macOS = app.appendingPathComponent("Contents/MacOS")
        let json = """
        {
          "runtimeOptions": {
            "framework": { "name": "Microsoft.NETCore.App", "version": "8.0.5" }
          }
        }
        """
        try json.write(
            to: macOS.appendingPathComponent("App.runtimeconfig.json"),
            atomically: true,
            encoding: .utf8
        )

        let versions = FrameworkVersionExtractor.extract(at: app, for: [.avalonia])
        XCTAssertEqual(versions["dotnet"], "8.0.5")
    }

    func testExtractUnityFromGlobalGameManagersBytes() throws {
        let app = try makeAppSkeleton(name: "UnityApp")
        let dataDir = app.appendingPathComponent("Contents/Resources/Data")
        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        var bytes = Data(repeating: 0, count: 64)
        bytes.append(contentsOf: "padding_2022.3.10f1_more".utf8)
        try bytes.write(to: dataDir.appendingPathComponent("globalgamemanagers"))

        let versions = FrameworkVersionExtractor.extract(at: app, for: [.unity])
        XCTAssertEqual(versions["unity"], "2022.3.10f1")
    }

    // MARK: - Helpers

    private func makeAppSkeleton(name: String) throws -> URL {
        let app = tempRoot.appendingPathComponent("\(name).app")
        let macOS = app.appendingPathComponent("Contents/MacOS")
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        try Data().write(to: macOS.appendingPathComponent(name))
        let plist: [String: Any] = [
            "CFBundleExecutable": name,
            "CFBundleIdentifier": "test.\(name)",
            "CFBundlePackageType": "APPL",
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: app.appendingPathComponent("Contents/Info.plist"))
        return app
    }

    private func writePlist(at url: URL, short: String, version: String) throws {
        let plist: [String: Any] = [
            "CFBundleShortVersionString": short,
            "CFBundleVersion": version,
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: url)
    }
}
