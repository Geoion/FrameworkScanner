import Foundation

/// Signature layers for framework detection, ordered by confidence:
/// bundle artifacts → resource markers → linked libraries → binary string markers.
struct FrameworkSignatures {

    struct Rule {
        let type: FrameworkType
        /// Exact or prefix match against `Contents/Frameworks` entry names.
        let bundleArtifacts: [BundleArtifact]
        /// File-name markers under Resources / MacOS / Contents.
        let resourceMarkers: [ResourceMarker]
        /// Substrings expected in `otool -L` output of the main executable.
        let linkedLibraries: [String]
        /// Substrings expected in `strings -a -n 6` of the main executable.
        let binaryMarkers: [String]
        /// When true, a match here suppresses the listed generic types from the result.
        let suppresses: [FrameworkType]
    }

    enum BundleArtifact {
        case exact(String)
        case prefix(String)
        case contains(String)
    }

    enum ResourceMarker {
        case exact(String)
        case suffix(String)
        case contains(String)
        case prefix(String)
        /// Match against file names in MacOS (not only Resources).
        case macOSExact(String)
        case macOSContains(String)
        case macOSSuffix(String)
        case macOSPrefix(String)
        case anyContains(String)
    }

    /// Detection order. Comments call out priority constraints from EW-275.
    static let orderedRules: [Rule] = [
        // Electrobun before CEF — may ship optional bundled CEF.
        Rule(
            type: .electrobun,
            bundleArtifacts: [],
            resourceMarkers: [
                .contains("electrobun"),
                .macOSContains("electrobun"),
            ],
            linkedLibraries: [],
            binaryMarkers: ["electrobun"],
            suppresses: []
        ),
        // Deno desktop before CEF — CEF backend would otherwise win as CEF.
        Rule(
            type: .deno,
            bundleArtifacts: [],
            resourceMarkers: [
                .contains("denort"),
                .macOSContains("denort"),
            ],
            linkedLibraries: [],
            binaryMarkers: ["denort", "deno_desktop", "deno desktop"],
            suppresses: []
        ),
        Rule(
            type: .electron,
            bundleArtifacts: [.prefix("Electron")],
            resourceMarkers: [.exact("app.asar")],
            linkedLibraries: ["Electron Framework"],
            binaryMarkers: [],
            suppresses: []
        ),
        Rule(
            type: .nwjs,
            bundleArtifacts: [.contains("nwjs"), .contains("node-webkit")],
            resourceMarkers: [
                .exact("nw.pak"),
                .contains("nw.pak"),
                .contains("node-webkit"),
            ],
            linkedLibraries: ["nwjs"],
            binaryMarkers: ["node-webkit", "nwjc"],
            suppresses: []
        ),
        Rule(
            type: .ultralight,
            bundleArtifacts: [
                .exact("Ultralight.framework"),
                .exact("UltralightCore.framework"),
                .prefix("Ultralight"),
            ],
            resourceMarkers: [],
            linkedLibraries: ["Ultralight"],
            binaryMarkers: ["UltralightCore"],
            suppresses: []
        ),
        Rule(
            type: .sciter,
            bundleArtifacts: [],
            resourceMarkers: [
                .contains("sciter"),
                .macOSContains("sciter"),
                .macOSContains("libsciter"),
            ],
            linkedLibraries: ["sciter"],
            binaryMarkers: ["libsciter", "SCITER_"],
            suppresses: []
        ),
        Rule(
            type: .cef,
            bundleArtifacts: [.exact("Chromium Embedded Framework.framework")],
            resourceMarkers: [],
            linkedLibraries: ["Chromium Embedded Framework"],
            binaryMarkers: [],
            suppresses: []
        ),
        Rule(
            type: .flutter,
            bundleArtifacts: [.exact("FlutterMacOS.framework")],
            resourceMarkers: [],
            linkedLibraries: ["FlutterMacOS"],
            binaryMarkers: [],
            suppresses: []
        ),
        Rule(
            type: .qt,
            bundleArtifacts: [.prefix("Qt")],
            resourceMarkers: [],
            linkedLibraries: ["QtCore"],
            binaryMarkers: [],
            suppresses: []
        ),
        Rule(
            type: .unity,
            bundleArtifacts: [.contains("UnityPlayer")],
            resourceMarkers: [],
            linkedLibraries: ["UnityPlayer"],
            binaryMarkers: [],
            suppresses: []
        ),
        Rule(
            type: .unreal,
            bundleArtifacts: [.contains("UE4"), .contains("UE5"), .contains("UnrealEngine")],
            resourceMarkers: [],
            linkedLibraries: ["Unreal"],
            binaryMarkers: [],
            suppresses: []
        ),
        Rule(
            type: .godot,
            bundleArtifacts: [],
            resourceMarkers: [
                .suffix(".pck"),
                .macOSSuffix(".pck"),
                .contains("godot"),
                .macOSContains("godot"),
            ],
            linkedLibraries: [],
            binaryMarkers: ["Godot Engine", "godot.macos"],
            suppresses: []
        ),
        // Valdi before React Native — both may ship Hermes.
        Rule(
            type: .valdi,
            bundleArtifacts: [],
            resourceMarkers: [
                .suffix(".valdimodule"),
                .contains("valdi"),
                .macOSContains("valdi"),
            ],
            linkedLibraries: ["valdi"],
            binaryMarkers: ["valdi", ".valdimodule"],
            suppresses: []
        ),
        // Compose / Avalonia / Photino / MAUI before generic .NET / Java.
        Rule(
            type: .avalonia,
            bundleArtifacts: [],
            resourceMarkers: [
                .prefix("Avalonia"),
                .macOSPrefix("Avalonia"),
                .macOSContains("libAvaloniaNative"),
                .contains("Avalonia"),
            ],
            linkedLibraries: ["AvaloniaNative"],
            binaryMarkers: ["Avalonia.Native", "AvaloniaUI"],
            suppresses: [.dotNet]
        ),
        Rule(
            type: .photino,
            bundleArtifacts: [],
            resourceMarkers: [
                .contains("Photino"),
                .macOSContains("Photino"),
            ],
            linkedLibraries: ["Photino"],
            binaryMarkers: ["Photino.NET", "Photino.Native"],
            suppresses: [.dotNet]
        ),
        Rule(
            type: .maui,
            bundleArtifacts: [],
            resourceMarkers: [
                .contains("Microsoft.Maui"),
                .macOSContains("Microsoft.Maui"),
            ],
            linkedLibraries: [],
            binaryMarkers: ["Microsoft.Maui"],
            suppresses: [.dotNet]
        ),
        Rule(
            type: .compose,
            bundleArtifacts: [],
            resourceMarkers: [
                .contains("skiko"),
                .macOSContains("skiko"),
                .macOSContains("libskiko"),
            ],
            linkedLibraries: ["skiko"],
            binaryMarkers: ["org.jetbrains.skiko", "androidx.compose"],
            suppresses: [.javaJVM]
        ),
        Rule(
            type: .dotNet,
            bundleArtifacts: [.contains("Mono"), .contains("dotnet")],
            resourceMarkers: [
                .suffix(".dll"),
                .macOSSuffix(".dll"),
                .macOSContains("libcoreclr"),
                .macOSContains("libhostfxr"),
            ],
            linkedLibraries: ["coreclr", "libhostfxr"],
            binaryMarkers: [],
            suppresses: []
        ),
        Rule(
            type: .javaJVM,
            bundleArtifacts: [.contains("libjvm")],
            resourceMarkers: [
                .suffix(".jar"),
                .macOSSuffix(".jar"),
            ],
            linkedLibraries: ["libjvm", "JavaVM"],
            binaryMarkers: [],
            suppresses: []
        ),
        Rule(
            type: .reactNative,
            bundleArtifacts: [.contains("React"), .contains("RCT")],
            resourceMarkers: [
                .exact("main.jsbundle"),
                .suffix(".jsbundle"),
            ],
            linkedLibraries: ["React"],
            binaryMarkers: [],
            suppresses: []
        ),
        Rule(
            type: .capacitor,
            bundleArtifacts: [],
            resourceMarkers: [
                .exact("capacitor.config.json"),
                .contains("capacitor"),
            ],
            linkedLibraries: [],
            binaryMarkers: [],
            suppresses: []
        ),
        Rule(
            type: .neutralino,
            bundleArtifacts: [],
            resourceMarkers: [
                .exact("resources.neu"),
                .contains("neutralino"),
                .macOSContains("neutralino"),
            ],
            linkedLibraries: [],
            binaryMarkers: ["neutralino", "__neutralino_"],
            suppresses: []
        ),
        Rule(
            type: .slint,
            bundleArtifacts: [],
            resourceMarkers: [
                .macOSContains("libslint"),
                .contains("slint"),
            ],
            linkedLibraries: ["slint"],
            binaryMarkers: ["slint::", "libslint_cpp"],
            suppresses: []
        ),
        Rule(
            type: .egui,
            bundleArtifacts: [],
            resourceMarkers: [],
            linkedLibraries: [],
            binaryMarkers: ["egui::", "eframe::", "crates/egui", "crates/eframe"],
            suppresses: []
        ),
        Rule(
            type: .gpui,
            bundleArtifacts: [],
            resourceMarkers: [],
            linkedLibraries: [],
            binaryMarkers: ["crates/gpui", "gpui::"],
            suppresses: []
        ),
        Rule(
            type: .python,
            bundleArtifacts: [.prefix("Python")],
            resourceMarkers: [
                .suffix(".pyc"),
                .exact("python3"),
                .macOSExact("base_library.zip"),
            ],
            linkedLibraries: ["Python"],
            binaryMarkers: ["_MEIPASS", "PyInstaller"],
            suppresses: []
        ),
        // Wails v3: published apps usually omit wails.json — binary markers are primary.
        Rule(
            type: .go,
            bundleArtifacts: [],
            resourceMarkers: [
                .exact("wails.json"),
                .contains("wails"),
                .macOSContains("wails"),
            ],
            linkedLibraries: [],
            binaryMarkers: [
                "github.com/wailsapp",
                "wails.io",
                "wails/v3",
                "wails/v2",
            ],
            suppresses: []
        ),
        // Tauri v2: published apps usually omit tauri-named resource files.
        Rule(
            type: .tauri,
            bundleArtifacts: [],
            resourceMarkers: [
                .contains("tauri"),
                .contains("_lib_tauri"),
            ],
            linkedLibraries: [],
            binaryMarkers: [
                "tauri_runtime",
                "crates/tauri",
                "tauri::",
                "wry::",
                "crates/wry",
            ],
            suppresses: []
        ),
    ]
}
