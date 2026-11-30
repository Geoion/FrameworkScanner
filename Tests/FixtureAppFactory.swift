import Foundation

/// Builds minimal fake `.app` bundles under a temp directory for detector tests.
enum FixtureAppFactory {

    struct Spec {
        var name: String
        var executableContents: String
        var frameworks: [String] = []
        var resources: [String] = []
        var macOSFiles: [String] = []
        /// Extra empty files created next to the executable (e.g. Avalonia*.dll).
        var macOSSidecars: [String] = []
    }

    @discardableResult
    static func make(_ spec: Spec, in root: URL) throws -> URL {
        let fm = FileManager.default
        let appURL = root.appendingPathComponent("\(spec.name).app")
        let contents = appURL.appendingPathComponent("Contents")
        let macOS = contents.appendingPathComponent("MacOS")
        let frameworks = contents.appendingPathComponent("Frameworks")
        let resources = contents.appendingPathComponent("Resources")

        try fm.createDirectory(at: macOS, withIntermediateDirectories: true)
        try fm.createDirectory(at: frameworks, withIntermediateDirectories: true)
        try fm.createDirectory(at: resources, withIntermediateDirectories: true)

        let exeName = spec.name
        let exeURL = macOS.appendingPathComponent(exeName)
        try spec.executableContents.write(to: exeURL, atomically: true, encoding: .utf8)

        let plist: [String: Any] = [
            "CFBundleExecutable": exeName,
            "CFBundleIdentifier": "test.fixture.\(spec.name)",
            "CFBundleName": spec.name,
            "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": "1.0",
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try plistData.write(to: contents.appendingPathComponent("Info.plist"))

        for fw in spec.frameworks {
            let fwURL = frameworks.appendingPathComponent(fw)
            try fm.createDirectory(at: fwURL, withIntermediateDirectories: true)
        }

        for name in spec.resources {
            let url = resources.appendingPathComponent(name)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: url)
        }

        for name in spec.macOSFiles {
            try Data().write(to: macOS.appendingPathComponent(name))
        }

        for name in spec.macOSSidecars {
            try Data().write(to: macOS.appendingPathComponent(name))
        }

        return appURL
    }
}
