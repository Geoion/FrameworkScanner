import SwiftUI

struct AppRowView: View {
    let app: AppInfo
    var isSelected: Bool = false
    let onSelect: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onSelect) {
                summaryContent
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                NSWorkspace.shared.activateFileViewerSelecting([app.path])
            } label: {
                Image(systemName: "folder")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(L("Show in Finder"))
            .frame(width: 20)
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 4)
        .background(rowBackground, in: RoundedRectangle(cornerRadius: 6))
        .onHover { isHovered = $0 }
    }

    private var summaryContent: some View {
        HStack(spacing: 12) {
            Image(nsImage: app.icon)
                .interpolation(.high)
                .frame(width: 40, height: 40)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(app.name)
                        .font(.headline)
                        .lineLimit(1)

                    Text("v\(app.version)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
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
                    .lineLimit(1)
            }

            Spacer()

            FrameworkTag(
                type: app.frameworkType,
                electronDetail: app.electronDetail,
                securityIssues: app.securityIssues,
                additionalCount: max(0, app.detectedFrameworks.count - 1)
            )

            VStack(alignment: .trailing, spacing: 2) {
                Text(app.formattedSize)
                    .font(.caption)
                    .monospacedDigit()

                Text(app.formattedDate)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 90, alignment: .trailing)

            Text(app.architecture.rawValue)
                .font(.caption2)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.quaternary, in: Capsule())
                .frame(width: 90)
        }
    }

    private var rowBackground: Color {
        if isSelected {
            return Color.accentColor.opacity(0.12)
        }
        if isHovered {
            return Color.primary.opacity(0.05)
        }
        return .clear
    }
}

// MARK: - System App Label

struct SystemAppLabel: View {
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "apple.logo")
                .font(.system(size: 8))
            Text("System")
                .font(.system(size: 9, weight: .medium))
        }
        .foregroundStyle(Color.secondary)
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 3))
    }
}

// MARK: - Homebrew Label

struct HomebrewLabel: View {
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "mug.fill")
                .font(.system(size: 8))
            Text("Homebrew")
                .font(.system(size: 9, weight: .medium))
        }
        .foregroundStyle(Color(red: 0.86, green: 0.55, blue: 0.18))
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(
            Color(red: 0.86, green: 0.55, blue: 0.18).opacity(0.12),
            in: RoundedRectangle(cornerRadius: 3)
        )
    }
}

// MARK: - Framework Tag

struct FrameworkTag: View {
    let type: FrameworkType
    let electronDetail: ElectronDetail?
    var securityIssues: [SecurityIssue] = []
    var additionalCount: Int = 0

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            HStack(spacing: 4) {
                if let severity = SecurityAnalyzer.highestSeverity(issues: securityIssues) {
                    Image(systemName: "exclamationmark.shield.fill")
                        .font(.caption2)
                        .foregroundStyle(severityColor(severity))
                }
                Image(systemName: type.symbolName)
                    .font(.caption2)
                Text(type.displayName)
                    .font(.caption)
                    .fontWeight(.medium)
                if additionalCount > 0 {
                    Text("+\(additionalCount)")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tagBackground, in: Capsule())

            if type.isElectron, let detail = electronDetail {
                electronVersionInfo(detail)
            }
        }
        .frame(width: 140, alignment: .trailing)
    }

    private var tagBackground: Color {
        if let severity = SecurityAnalyzer.highestSeverity(issues: securityIssues) {
            return severityColor(severity).opacity(0.15)
        }
        return type.isElectron ? .orange.opacity(0.2) : .secondary.opacity(0.12)
    }

    private func severityColor(_ severity: SecurityIssue.Severity) -> Color {
        switch severity {
        case .critical: return .red
        case .high: return .orange
        case .medium: return .yellow
        case .low: return .blue
        }
    }

    @ViewBuilder
    private func electronVersionInfo(_ detail: ElectronDetail) -> some View {
        HStack(spacing: 6) {
            if let ev = detail.electronVersion {
                Text("e\(ev)")
                    .font(.system(size: 9))
            }
            if let cv = detail.chromiumVersion {
                Text("Cr \(cv)")
                    .font(.system(size: 9))
            }
            if let nv = detail.nodeVersion {
                Text("N \(nv)")
                    .font(.system(size: 9))
            }
        }
        .foregroundStyle(.orange)
    }
}
