import XCTest
@testable import FrameworkScanner

final class FrameworkDetectorTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("FrameworkDetectorTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        BinaryFingerprintScanner.clearCache()
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempRoot)
        BinaryFingerprintScanner.clearCache()
    }

    // MARK: - Positive fixtures

    func testTauriV2_binaryMarkersWithoutResourceFiles() throws {
        // Neutral executable name — must not substring-match "tauri".
        let app = try FixtureAppFactory.make(.init(
            name: "DeskApp",
            executableContents: """
            padding_padding
            crates/tauri/src/lib.rs
            tauri_runtime::webview
            wry::webview
            """
        ), in: tempRoot)

        XCTAssertEqual(FrameworkDetector.detect(at: app), .tauri)
    }

    func testWailsV3_binaryMarkersWithoutWailsJSON() throws {
        let app = try FixtureAppFactory.make(.init(
            name: "GoDeskApp",
            executableContents: """
            padding_padding
            github.com/wailsapp/wails/v3
            wails.io/pkg
            """
        ), in: tempRoot)

        XCTAssertEqual(FrameworkDetector.detect(at: app), .go)
    }

    func testElectrobun_webviewPackaging() throws {
        let app = try FixtureAppFactory.make(.init(
            name: "BunDeskApp",
            executableContents: """
            padding_padding
            electrobun runtime bootstrap
            """
        ), in: tempRoot)

        XCTAssertEqual(FrameworkDetector.detect(at: app), .electrobun)
    }

    func testElectrobun_cefBackendStillPrimaryElectrobun() throws {
        let app = try FixtureAppFactory.make(.init(
            name: "BunCEFApp",
            executableContents: """
            padding_padding
            electrobun cef host
            """,
            frameworks: ["Chromium Embedded Framework.framework"]
        ), in: tempRoot)

        let all = FrameworkDetector.detectAll(at: app)
        XCTAssertEqual(all.first, .electrobun)
        XCTAssertTrue(all.contains(.cef))
    }

    func testDeno_webviewBackend() throws {
        let app = try FixtureAppFactory.make(.init(
            name: "JSDeskApp",
            executableContents: """
            padding_padding
            denort desktop launcher
            """
        ), in: tempRoot)

        XCTAssertEqual(FrameworkDetector.detect(at: app), .deno)
    }

    func testDeno_cefBackendStillPrimaryDeno() throws {
        let app = try FixtureAppFactory.make(.init(
            name: "JSCEFApp",
            executableContents: """
            padding_padding
            denort cef backend
            """,
            frameworks: ["Chromium Embedded Framework.framework"]
        ), in: tempRoot)

        let all = FrameworkDetector.detectAll(at: app)
        XCTAssertEqual(all.first, .deno)
        XCTAssertTrue(all.contains(.cef))
    }

    func testValdi_moduleResource() throws {
        let app = try FixtureAppFactory.make(.init(
            name: "ValdiSample",
            executableContents: "padding_padding_plain_binary",
            resources: ["main.valdimodule"]
        ), in: tempRoot)

        XCTAssertEqual(FrameworkDetector.detect(at: app), .valdi)
    }

    func testNWJS_frameworkArtifact() throws {
        let app = try FixtureAppFactory.make(.init(
            name: "NWSample",
            executableContents: "padding_padding_plain_binary",
            frameworks: ["nwjs Framework.framework"],
            resources: ["nw.pak"]
        ), in: tempRoot)

        XCTAssertEqual(FrameworkDetector.detect(at: app), .nwjs)
    }

    func testNeutralino_resourcesNeu() throws {
        let app = try FixtureAppFactory.make(.init(
            name: "NeutralinoSample",
            executableContents: "padding_padding_plain_binary",
            resources: ["resources.neu"]
        ), in: tempRoot)

        XCTAssertEqual(FrameworkDetector.detect(at: app), .neutralino)
    }

    func testPhotino_dllSidecar() throws {
        let app = try FixtureAppFactory.make(.init(
            name: "PhotinoSample",
            executableContents: "padding_padding_plain_binary",
            macOSSidecars: ["Photino.NET.dll", "Photino.Native.dylib"]
        ), in: tempRoot)

        XCTAssertEqual(FrameworkDetector.detect(at: app), .photino)
    }

    func testAvalonia_nativeDylibAndDlls() throws {
        let app = try FixtureAppFactory.make(.init(
            name: "AvaloniaSample",
            executableContents: "padding_padding_plain_binary",
            macOSSidecars: ["Avalonia.dll", "Avalonia.Base.dll", "libAvaloniaNative.dylib"]
        ), in: tempRoot)

        let all = FrameworkDetector.detectAll(at: app)
        XCTAssertEqual(all.first, .avalonia)
        XCTAssertFalse(all.contains(.dotNet), "Avalonia should suppress generic .NET")
    }

    func testCompose_skikoDylib() throws {
        let app = try FixtureAppFactory.make(.init(
            name: "ComposeSample",
            executableContents: "padding_padding_plain_binary",
            macOSSidecars: ["libskiko-macos-arm64.dylib"]
        ), in: tempRoot)

        let all = FrameworkDetector.detectAll(at: app)
        XCTAssertEqual(all.first, .compose)
        XCTAssertFalse(all.contains(.javaJVM))
    }

    func testGPUI_binaryMarker() throws {
        let app = try FixtureAppFactory.make(.init(
            name: "EditorApp",
            executableContents: """
            padding_padding
            crates/gpui/src/app.rs
            gpui::Window
            """
        ), in: tempRoot)

        XCTAssertEqual(FrameworkDetector.detect(at: app), .gpui)
    }

    func testSlint_binaryMarker() throws {
        let app = try FixtureAppFactory.make(.init(
            name: "UIToolkitApp",
            executableContents: """
            padding_padding
            slint::ComponentHandle
            libslint_cpp
            """
        ), in: tempRoot)

        XCTAssertEqual(FrameworkDetector.detect(at: app), .slint)
    }

    func testEgui_binaryMarker() throws {
        let app = try FixtureAppFactory.make(.init(
            name: "ImmediateModeApp",
            executableContents: """
            padding_padding
            egui::Context
            eframe::run_native
            """
        ), in: tempRoot)

        XCTAssertEqual(FrameworkDetector.detect(at: app), .egui)
    }

    func testUltralight_framework() throws {
        let app = try FixtureAppFactory.make(.init(
            name: "UltralightSample",
            executableContents: "padding_padding_plain_binary",
            frameworks: ["Ultralight.framework", "UltralightCore.framework"]
        ), in: tempRoot)

        XCTAssertEqual(FrameworkDetector.detect(at: app), .ultralight)
    }

    func testSciter_dylibName() throws {
        let app = try FixtureAppFactory.make(.init(
            name: "SciterSample",
            executableContents: "padding_padding_plain_binary",
            macOSSidecars: ["libsciter.dylib"]
        ), in: tempRoot)

        XCTAssertEqual(FrameworkDetector.detect(at: app), .sciter)
    }

    func testGodot_pckResource() throws {
        let app = try FixtureAppFactory.make(.init(
            name: "GodotSample",
            executableContents: "padding_padding_plain_binary",
            resources: ["game.pck"]
        ), in: tempRoot)

        XCTAssertEqual(FrameworkDetector.detect(at: app), .godot)
    }

    func testMAUI_dllMarker() throws {
        let app = try FixtureAppFactory.make(.init(
            name: "MAUISample",
            executableContents: "padding_padding_plain_binary",
            macOSSidecars: ["Microsoft.Maui.dll", "Microsoft.Maui.Controls.dll"]
        ), in: tempRoot)

        let all = FrameworkDetector.detectAll(at: app)
        XCTAssertEqual(all.first, .maui)
        XCTAssertFalse(all.contains(.dotNet))
    }

    func testSystemWebView_unknownFallback() throws {
        // Bundle with embedded WebKit framework name but no known runtime markers.
        let app = try FixtureAppFactory.make(.init(
            name: "WebViewOnly",
            executableContents: "padding_padding_plain_binary_no_markers",
            frameworks: ["WebKit.framework"]
        ), in: tempRoot)

        XCTAssertEqual(FrameworkDetector.detect(at: app), .systemWebView)
    }

    // MARK: - Negative / non-regression

    func testGenericDotNet_notAvaloniaOrPhotinoOrMAUI() throws {
        let app = try FixtureAppFactory.make(.init(
            name: "PlainDotNet",
            executableContents: "padding_padding_plain_binary",
            macOSSidecars: ["MyApp.dll", "libcoreclr.dylib", "libhostfxr.dylib"]
        ), in: tempRoot)

        let all = FrameworkDetector.detectAll(at: app)
        XCTAssertEqual(all.first, .dotNet)
        XCTAssertFalse(all.contains(.avalonia))
        XCTAssertFalse(all.contains(.photino))
        XCTAssertFalse(all.contains(.maui))
    }

    func testCEF_notMisclassifiedAsDeno() throws {
        let app = try FixtureAppFactory.make(.init(
            name: "PlainCEF",
            executableContents: "padding_padding_plain_cef_host_without_deno",
            frameworks: ["Chromium Embedded Framework.framework"]
        ), in: tempRoot)

        let all = FrameworkDetector.detectAll(at: app)
        XCTAssertEqual(all.first, .cef)
        XCTAssertFalse(all.contains(.deno))
        XCTAssertFalse(all.contains(.electrobun))
    }

    func testElectron_stillPrimaryAndNotDeno() throws {
        let app = try FixtureAppFactory.make(.init(
            name: "ElectronSample",
            executableContents: "padding_padding_electron_main",
            frameworks: ["Electron Framework.framework"],
            resources: ["app.asar"]
        ), in: tempRoot)

        let all = FrameworkDetector.detectAll(at: app)
        XCTAssertEqual(all.first, .electron)
        XCTAssertFalse(all.contains(.deno))
        XCTAssertFalse(all.contains(.tauri))
    }

    func testPlainAppKit_noFalseSystemWebView() throws {
        let app = try FixtureAppFactory.make(.init(
            name: "PlainAppKit",
            executableContents: "padding_padding_plain_appkit_binary"
        ), in: tempRoot)

        XCTAssertEqual(FrameworkDetector.detect(at: app), .appKit)
    }

    func testExistingFlutter_stillDetected() throws {
        let app = try FixtureAppFactory.make(.init(
            name: "FlutterSample",
            executableContents: "padding_padding_flutter",
            frameworks: ["FlutterMacOS.framework", "App.framework"]
        ), in: tempRoot)

        XCTAssertEqual(FrameworkDetector.detect(at: app), .flutter)
    }

    // MARK: - Real apps (skip when not installed)

    func testRealZed_isGPUI() throws {
        let app = URL(fileURLWithPath: "/Applications/Zed.app")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: app.path))
        XCTAssertEqual(FrameworkDetector.detect(at: app), .gpui)
    }

    func testRealKafkaAssistant_isAvalonia() throws {
        let app = URL(fileURLWithPath: "/Applications/Kafka Assistant.app")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: app.path))
        let all = FrameworkDetector.detectAll(at: app)
        XCTAssertEqual(all.first, .avalonia)
        XCTAssertFalse(all.contains(.dotNet))
    }

    func testRealCursor_isElectron() throws {
        let app = URL(fileURLWithPath: "/Applications/Cursor.app")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: app.path))
        XCTAssertEqual(FrameworkDetector.detect(at: app), .electron)
    }
}
