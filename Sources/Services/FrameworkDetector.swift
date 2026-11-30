import Foundation

struct FrameworkDetector {

    static func detect(at appURL: URL) -> FrameworkType {
        detectAll(at: appURL).first ?? .appKit
    }

    static func detectAll(at appURL: URL) -> [FrameworkType] {
        let context = BundleContext(appURL: appURL)
        var detected: [FrameworkType] = []
        var suppressed = Set<FrameworkType>()
        var matchedTypes = Set<FrameworkType>()

        func append(_ framework: FrameworkType) {
            guard !suppressed.contains(framework), !matchedTypes.contains(framework) else { return }
            matchedTypes.insert(framework)
            detected.append(framework)
        }

        var linkedOutput: String?

        func ensureLinkedOutput() -> String {
            if let linkedOutput { return linkedOutput }
            guard let exe = context.executableURL else {
                linkedOutput = ""
                return ""
            }
            let output = LinkedLibraryProbe.otoolLibraries(at: exe)
            linkedOutput = output
            return output
        }

        // Pass 1: cheap bundle / resource / linked-library signals only.
        for rule in FrameworkSignatures.orderedRules {
            if matchesCheap(rule: rule, context: context, linkedOutput: ensureLinkedOutput) {
                append(rule.type)
                for s in rule.suppresses { suppressed.insert(s) }
            }
        }

        // Pass 2: binary fingerprints only when no exclusive bundle hit.
        // CEF alone is NOT exclusive — Deno/Electrobun CEF backends must still be disambiguated.
        // Markers are checked in rule priority order; the scanner stops after the first hit
        // so large Rust binaries (e.g. Zed) do not need a full multi-marker pass.
        let hasExclusive = detected.contains(where: { $0.isExclusiveBundleHit })
        if !hasExclusive, let exe = context.executableURL {
            let pendingRules = FrameworkSignatures.orderedRules.filter {
                !matchedTypes.contains($0.type) && !$0.binaryMarkers.isEmpty
            }
            let prioritizedMarkers = pendingRules.flatMap { rule in
                rule.binaryMarkers.map { ($0, rule.type) }
            }
            if let hitType = BinaryFingerprintScanner.firstMatchingType(
                prioritizedMarkers: prioritizedMarkers,
                executableURL: exe
            ), let rule = pendingRules.first(where: { $0.type == hitType }) {
                append(rule.type)
                for s in rule.suppresses { suppressed.insert(s) }
            }
        }

        detected.removeAll { suppressed.contains($0) }

        // Re-order by signature priority so binary hits (e.g. Deno) still beat CEF.
        let priority = Dictionary(
            uniqueKeysWithValues: FrameworkSignatures.orderedRules.enumerated().map {
                ($0.element.type, $0.offset)
            }
        )
        detected.sort { (priority[$0] ?? Int.max) < (priority[$1] ?? Int.max) }

        if let plist = context.infoPlist {
            if plist["LSRequiresIPhoneOS"] as? Bool == true ||
               plist["UIRequiredDeviceCapabilities"] != nil {
                append(.catalyst)
            }
        }

        if hasSwiftUI(context: context, linkedOutput: ensureLinkedOutput) {
            append(.swiftUI)
        }

        if detected.isEmpty {
            if hasWebKitLinkage(context: context, linkedOutput: ensureLinkedOutput) {
                append(.systemWebView)
            } else {
                append(.appKit)
            }
        }

        return detected
    }

    // MARK: - Cheap matching (no strings)

    private static func matchesCheap(
        rule: FrameworkSignatures.Rule,
        context: BundleContext,
        linkedOutput: () -> String
    ) -> Bool {
        if !rule.bundleArtifacts.isEmpty,
           matchBundleArtifacts(rule.bundleArtifacts, in: context.frameworkNames) {
            return true
        }

        if rule.type == .unity {
            let managed = context.contentsDir.appendingPathComponent("Data/Managed")
            if FileManager.default.fileExists(atPath: managed.path) {
                return true
            }
        }

        if rule.type == .javaJVM {
            let javaDir = context.contentsDir.appendingPathComponent("Java")
            if FileManager.default.fileExists(atPath: javaDir.path) {
                return true
            }
        }

        if !rule.resourceMarkers.isEmpty,
           matchResourceMarkers(rule.resourceMarkers, context: context) {
            return true
        }

        if !rule.linkedLibraries.isEmpty {
            let linked = linkedOutput()
            if rule.linkedLibraries.contains(where: { linked.localizedCaseInsensitiveContains($0) }) {
                return true
            }
        }

        return false
    }

    private static func matchBundleArtifacts(
        _ artifacts: [FrameworkSignatures.BundleArtifact],
        in frameworkNames: [String]
    ) -> Bool {
        for artifact in artifacts {
            switch artifact {
            case .exact(let name):
                if frameworkNames.contains(name) { return true }
            case .prefix(let prefix):
                if frameworkNames.contains(where: {
                    $0.hasPrefix(prefix) && $0.hasSuffix(".framework")
                }) { return true }
            case .contains(let fragment):
                if frameworkNames.contains(where: {
                    $0.localizedCaseInsensitiveContains(fragment)
                }) { return true }
            }
        }
        return false
    }

    private static func matchResourceMarkers(
        _ markers: [FrameworkSignatures.ResourceMarker],
        context: BundleContext
    ) -> Bool {
        for marker in markers {
            switch marker {
            case .exact(let name):
                if context.resourceNames.contains(name) { return true }
            case .suffix(let suffix):
                if context.resourceNames.contains(where: { $0.hasSuffix(suffix) }) { return true }
            case .prefix(let prefix):
                if context.resourceNames.contains(where: { $0.hasPrefix(prefix) }) { return true }
            case .contains(let fragment):
                if context.resourceNames.contains(where: {
                    $0.localizedCaseInsensitiveContains(fragment)
                }) { return true }
            case .macOSExact(let name):
                if context.macOSNames.contains(name) { return true }
            case .macOSSuffix(let suffix):
                if context.macOSNames.contains(where: { $0.hasSuffix(suffix) }) { return true }
            case .macOSPrefix(let prefix):
                if context.macOSNames.contains(where: { $0.hasPrefix(prefix) }) { return true }
            case .macOSContains(let fragment):
                if context.macOSNames.contains(where: {
                    $0.localizedCaseInsensitiveContains(fragment)
                }) { return true }
            case .anyContains(let fragment):
                if context.resourceNames.contains(where: {
                    $0.localizedCaseInsensitiveContains(fragment)
                }) || context.macOSNames.contains(where: {
                    $0.localizedCaseInsensitiveContains(fragment)
                }) || context.frameworkNames.contains(where: {
                    $0.localizedCaseInsensitiveContains(fragment)
                }) {
                    return true
                }
            }
        }
        return false
    }

    // MARK: - SwiftUI / WebKit

    private static func hasSwiftUI(context: BundleContext, linkedOutput: () -> String) -> Bool {
        if context.frameworkNames.contains(where: { $0.contains("SwiftUI") }) {
            return true
        }
        return linkedOutput().contains("SwiftUI")
    }

    private static func hasWebKitLinkage(context: BundleContext, linkedOutput: () -> String) -> Bool {
        if context.frameworkNames.contains(where: { $0.contains("WebKit") }) {
            return true
        }
        return linkedOutput().localizedCaseInsensitiveContains("WebKit")
    }

    // MARK: - Bundle context

    struct BundleContext {
        let appURL: URL
        let contentsDir: URL
        let frameworkNames: [String]
        let resourceNames: [String]
        let macOSNames: [String]
        let infoPlist: [String: Any]?
        let executableURL: URL?

        init(appURL: URL) {
            self.appURL = appURL
            let contents = appURL.appendingPathComponent("Contents")
            self.contentsDir = contents
            let fm = FileManager.default
            self.frameworkNames = (try? fm.contentsOfDirectory(
                atPath: contents.appendingPathComponent("Frameworks").path
            )) ?? []
            self.resourceNames = (try? fm.contentsOfDirectory(
                atPath: contents.appendingPathComponent("Resources").path
            )) ?? []
            self.macOSNames = (try? fm.contentsOfDirectory(
                atPath: contents.appendingPathComponent("MacOS").path
            )) ?? []

            let plistURL = contents.appendingPathComponent("Info.plist")
            if let data = try? Data(contentsOf: plistURL),
               let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
                self.infoPlist = plist
            } else {
                self.infoPlist = nil
            }

            if let bundle = Bundle(url: appURL), let exe = bundle.executableURL,
               FileManager.default.fileExists(atPath: exe.path) {
                self.executableURL = exe
            } else if let exeName = infoPlist?["CFBundleExecutable"] as? String {
                let url = contents.appendingPathComponent("MacOS").appendingPathComponent(exeName)
                self.executableURL = FileManager.default.fileExists(atPath: url.path) ? url : nil
            } else {
                self.executableURL = nil
            }
        }
    }
}

// MARK: - Linked library probe

enum LinkedLibraryProbe {
    static func otoolLibraries(at executableURL: URL) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/otool")
        process.arguments = ["-L", executableURL.path]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8) ?? ""
        } catch {
            return ""
        }
    }
}
