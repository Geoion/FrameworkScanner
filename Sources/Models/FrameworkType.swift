import Foundation

enum FrameworkType: String, CaseIterable, Identifiable, Codable {
    case electrobun = "Electrobun"
    case deno = "Deno"
    case electron = "Electron"
    case nwjs = "NW.js"
    case ultralight = "Ultralight"
    case sciter = "Sciter"
    case cef = "CEF"
    case flutter = "Flutter"
    case qt = "Qt"
    case unity = "Unity"
    case unreal = "Unreal Engine"
    case godot = "Godot"
    case valdi = "Valdi"
    case avalonia = "Avalonia"
    case photino = "Photino"
    case maui = "MAUI"
    case compose = "Compose"
    case dotNet = ".NET"
    case javaJVM = "Java/JVM"
    case reactNative = "React Native"
    case capacitor = "Capacitor"
    case neutralino = "Neutralino"
    case slint = "Slint"
    case egui = "egui"
    case gpui = "GPUI"
    case python = "Python"
    case go = "Go/Wails"
    case tauri = "Tauri"
    case catalyst = "Catalyst"
    case swiftUI = "SwiftUI"
    case systemWebView = "System WebView (Unknown)"
    case appKit = "AppKit"
    case unknown = "Unknown"

    var id: String { rawValue }

    var displayName: String { rawValue }

    var symbolName: String {
        switch self {
        case .electrobun: return "hare.fill"
        case .deno: return "leaf.fill"
        case .electron: return "bolt.fill"
        case .nwjs: return "globe.americas.fill"
        case .ultralight: return "sun.max.fill"
        case .sciter: return "doc.richtext"
        case .cef: return "network"
        case .flutter: return "bird.fill"
        case .qt: return "cube.fill"
        case .unity: return "gamecontroller.fill"
        case .unreal: return "film.fill"
        case .godot: return "hexagon.fill"
        case .valdi: return "puzzlepiece.extension.fill"
        case .avalonia: return "triangle.fill"
        case .photino: return "camera.fill"
        case .maui: return "shippingbox.fill"
        case .compose: return "rectangle.3.group.fill"
        case .dotNet: return "square.stack.3d.up.fill"
        case .javaJVM: return "cup.and.saucer.fill"
        case .reactNative: return "iphone"
        case .capacitor: return "bolt.circle.fill"
        case .neutralino: return "n.circle.fill"
        case .slint: return "rectangle.portrait.fill"
        case .egui: return "paintbrush.pointed.fill"
        case .gpui: return "sparkles"
        case .python: return "chevron.left.forwardslash.chevron.right"
        case .go: return "arrow.triangle.2.circlepath"
        case .tauri: return "globe"
        case .catalyst: return "iphone.and.arrow.forward"
        case .swiftUI: return "swift"
        case .systemWebView: return "safari.fill"
        case .appKit: return "macwindow"
        case .unknown: return "questionmark.app"
        }
    }

    var isElectron: Bool { self == .electron }

    /// Bundle-level hits that are strong enough to skip binary string scanning.
    var isExclusiveBundleHit: Bool {
        switch self {
        case .electron, .flutter, .qt, .unity, .unreal, .nwjs, .ultralight, .sciter, .godot:
            return true
        default:
            return false
        }
    }
}
