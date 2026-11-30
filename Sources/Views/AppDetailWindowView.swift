import SwiftUI
import AppKit

struct AppDetailWindowView: View {
    @EnvironmentObject private var viewModel: ScannerViewModel

    var body: some View {
        Group {
            if let app = viewModel.selectedDetailApp {
                AppDetailContentView(app: app)
                    .id(app.id)
                    .background(WindowTitleUpdater(title: app.name))
            } else {
                emptyState
                    .background(WindowTitleUpdater(title: L("App Details")))
            }
        }
        .frame(minWidth: 680, minHeight: 440)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "app.dashed")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text(L("Select an app from the list to view details."))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}

// MARK: - Detail Content

private struct AppDetailContentView: View {
    let app: AppInfo

    @State private var embeddedFrameworks: [EmbeddedFramework]?
    @State private var appDetail: AppDetail?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            HSplitView {
                embeddedFrameworksPanel
                    .frame(minWidth: 280)
                appInfoPanel
                    .frame(minWidth: 260)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task(id: app.id) {
            await loadDetails()
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.path.path))
                .resizable()
                .interpolation(.high)
                .frame(width: 56, height: 56)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(app.name)
                        .font(.title3)
                        .fontWeight(.semibold)
                        .lineLimit(1)

                    Text("v\(app.version)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 3))

                    if app.isSystemApp {
                        SystemAppLabel()
                    }

                    if app.isFromHomebrew {
                        HomebrewLabel()
                    }
                }

                Text(app.bundleIdentifier)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .lineLimit(1)

                HStack(spacing: 10) {
                    Text(app.formattedSize)
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Text(app.formattedDate)
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Text(app.architecture.rawValue)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 8) {
                FrameworkTag(
                    type: app.frameworkType,
                    electronDetail: app.electronDetail,
                    securityIssues: app.securityIssues,
                    additionalCount: max(0, app.detectedFrameworks.count - 1)
                )

                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([app.path])
                } label: {
                    Label(L("Show in Finder"), systemImage: "folder")
                }
                .controlSize(.small)
            }
        }
        .padding(16)
    }

    // MARK: - Embedded Frameworks

    private var embeddedFrameworksPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L("Embedded Frameworks"))
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 6)

            if let frameworks = embeddedFrameworks {
                if frameworks.isEmpty {
                    Text(L("No embedded frameworks"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(frameworks) { fw in
                                frameworkRow(fw)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 6)
                                Divider()
                                    .padding(.leading, 16)
                            }
                        }
                        .padding(.bottom, 12)
                    }
                }
            } else {
                HStack {
                    ProgressView()
                        .scaleEffect(0.7)
                    Spacer()
                }
                .padding(16)
                Spacer()
            }
        }
    }

    private func frameworkRow(_ fw: EmbeddedFramework) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(fw.name)
                        .font(.caption)
                        .fontWeight(.medium)
                        .lineLimit(1)

                    Text(fw.version)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 3))
                }

                Text(fw.path)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }

            Spacer(minLength: 8)

            Text(fw.formattedSize)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - App Info

    private var appInfoPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                detectedFrameworksSection

                if !app.securityIssues.isEmpty {
                    securitySection
                }

                codeSignSection
                plistSection
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var detectedFrameworksSection: some View {
        DetailSectionHeader(title: L("Detected Frameworks"))

        if app.detectedFrameworks.isEmpty {
            Text("–")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            Text(app.detectedFrameworks.map(\.displayName).joined(separator: ", "))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }

        Divider().padding(.vertical, 10)
    }

    @ViewBuilder
    private var securitySection: some View {
        DetailSectionHeader(title: L("Security Issues"))

        ForEach(app.securityIssues) { issue in
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.shield.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(severityColor(issue.severity))
                VStack(alignment: .leading, spacing: 2) {
                    Text(issue.cveId)
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(severityColor(issue.severity))
                    Text(issue.summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
            .padding(.vertical, 3)
        }

        Divider().padding(.vertical, 10)
    }

    @ViewBuilder
    private var codeSignSection: some View {
        DetailSectionHeader(title: L("Code Signing"))

        if let detail = appDetail {
            if let cs = detail.codeSign {
                DetailRow(key: L("Status"), value: cs.status)
                if let team = cs.teamIdentifier {
                    DetailRow(key: L("Team ID"), value: team)
                }
                if let auth = cs.authority {
                    DetailRow(key: L("Authority"), value: auth)
                }
                DetailRow(key: L("Notarized"), value: cs.isNotarized ? "✓" : "–")
            } else {
                Text(L("Not Signed"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else {
            ProgressView()
                .scaleEffect(0.6)
                .frame(height: 18)
        }

        Divider().padding(.vertical, 10)
    }

    @ViewBuilder
    private var plistSection: some View {
        DetailSectionHeader(title: "Info.plist")

        if let detail = appDetail {
            ForEach(detail.infoPlistEntries, id: \.key) { entry in
                DetailRow(key: entry.key, value: entry.value)
            }
        } else {
            ProgressView()
                .scaleEffect(0.6)
                .frame(height: 18)
        }
    }

    private func severityColor(_ severity: SecurityIssue.Severity) -> Color {
        switch severity {
        case .critical: return .red
        case .high: return .orange
        case .medium: return .yellow
        case .low: return .blue
        }
    }

    private func loadDetails() async {
        embeddedFrameworks = nil
        appDetail = nil

        let appURL = app.path
        let appSnapshot = app
        let currentID = app.id

        async let frameworksResult: [EmbeddedFramework] = Task.detached(priority: .userInitiated) {
            EmbeddedFrameworkScanner.scan(appURL: appURL)
        }.value
        async let detailResult = AppDetailService.load(app: appSnapshot)

        let frameworks = await frameworksResult
        let detail = await detailResult

        guard !Task.isCancelled, currentID == app.id else { return }
        embeddedFrameworks = frameworks
        appDetail = detail
    }
}

// MARK: - Detail Row Components

struct DetailSectionHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.caption)
            .fontWeight(.semibold)
            .foregroundStyle(.secondary)
            .padding(.bottom, 4)
    }
}

private struct WindowTitleUpdater: NSViewRepresentable {
    let title: String

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        apply(on: view)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        apply(on: nsView)
    }

    private func apply(on view: NSView) {
        DispatchQueue.main.async {
            view.window?.title = title
        }
    }
}

struct DetailRow: View {
    let key: String
    let value: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(key)
                .font(.caption)
                .foregroundStyle(.tertiary)
                .frame(width: 110, alignment: .trailing)
                .lineLimit(1)
            Text(value)
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }
}
