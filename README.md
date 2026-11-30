# FrameworkScanner

A macOS app that scans installed applications and identifies the development frameworks they use — Electron, SwiftUI, Flutter, Qt, Unity, and more.

![macOS 13.0+](https://img.shields.io/badge/macOS-13.0%2B-blue) ![Swift 5.9](https://img.shields.io/badge/Swift-5.9-orange)

![Screenshot](image/c49ed43a-27c7-4909-ab99-e0c1230af6fe.png)

![Screenshot](image/ae71de4240184af79294164daa641bca.png)


## Features

- Scans `/Applications` and `~/Applications` with up to 8 concurrent tasks
- Detects 17 framework types: Electron, CEF, Flutter, Qt, Unity, Unreal Engine, .NET/MAUI, Java/JVM, Tauri, Catalyst, SwiftUI, AppKit, Python, Go/Wails, React Native, Capacitor, and Unknown
- Electron apps show Electron / Chromium / Node.js version details
- Security analysis: flags Electron apps with known CVEs (color-coded by severity)
- Expandable rows reveal embedded frameworks, code signing info, and Info.plist details
- Search, multi-filter, and sort by name / size / date / framework
- Stats bar with a Charts button — opens a window with pie chart, bar chart, and disk usage chart
- Export results as CSV or JSON
- Light / Dark / System appearance, 8 languages supported

## Requirements

- macOS 13.0 (Ventura) or later

## Installation

### Homebrew (Recommended)

```bash
brew tap Geoion/tap
brew install --cask frameworkscanner
```

Or download the signed DMG from [Releases](https://github.com/Geoion/FrameworkScanner/releases).

### Build from Source

Requires Xcode 15+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
git clone https://github.com/Geoion/FrameworkScanner.git
cd FrameworkScanner
xcodegen generate
open FrameworkScanner.xcodeproj
```

## Usage

1. Launch **FrameworkScanner**
2. Click **Grant Access** and select your `/Applications` folder when prompted
3. The app scans all `.app` bundles and displays results in a sortable list
4. Click any row to expand and view embedded frameworks
5. Use the search bar and filter menu to narrow results
6. Use the **Export** button to save results as CSV or JSON

## Security Rules Maintenance

Electron CVEs are intentionally hardcoded. The app stores rule metadata (`version`, `last reviewed date`, `reminder threshold`) and shows a reminder when rules are stale.

Use this script to update the metadata in `Sources/Services/SecurityAnalyzer.swift`:

```bash
scripts/update_security_rules.sh
```

Common examples:

```bash
scripts/update_security_rules.sh --date 2026-03-15 --version 2026.03.15 --stamp-cves
scripts/update_security_rules.sh --threshold 21
```

## Changelog

### v1.1.5

- **New frameworks**: Layered signatures + binary fingerprints; added Electrobun, Deno desktop, Valdi, NW.js and related 2026 desktop detections
- **CVE coverage**: Security analysis now covers Qt / CEF / JVM / .NET / Unity kernels in addition to Electron
- **CVE refresh**: Added 14 Electron advisories published after 2026-08-28 (CVE-2026-102672…102677, CVE-2026-113796…113800, CVE-2026-114121/114122/114124, CVE-2026-115570); `minSafeElectronMajor` raised to 45
- **Data freshness**: Security rules reviewed 2026-11-30 (`securityRulesVersion` 2026.11.30)
- **Fix**: Version-range matching now compares within support lines (per major for Electron; per major.minor for Python/Qt) so patched releases on an older line are not flagged via a newer line's upper bound
- **UX / perf**: Dedicated app detail window; Mach-O-based architecture and linked-lib reads; faster directory size calculation

### v1.1.4

- **CVE refresh**: Updated Electron vulnerability list with 16 new advisories (2026-08, CVE-2026-70597…70612) and added missing critical CVE-2026-54257; `minSafeElectronMajor` raised to 43
- **Data freshness**: Security rules reviewed 2026-08-28 (`securityRulesVersion` 2026.08.28)
- **Fix**: CVE data was never loaded in packaged builds — XcodeGen flattens `Resources/CVE/*.json` into the bundle resource root, so the `CVE/` subdirectory lookup always came up empty. The analyzer now falls back to the resource root

### v1.1.3

- **CVE refresh**: Updated Electron / Qt / Python / CEF vulnerability lists (2026-07); `minSafeElectronMajor` raised to 41
- **Security tooling**: Fixed `compute_min_safe_electron_major` for prerelease version ranges, added unit tests
- **Distribution**: Developer ID signed + notarized release builds (Gatekeeper-ready; no `xattr` workaround)

### v1.1.1

- **i18n fix**: Complete localization for all 8 languages — Japanese, Korean, German, Spanish, Italian, and Russian translations were missing for the new keys added in v1.1.0 (security analysis, code signing detail, and charts)

### v1.1.0

- **New frameworks**: Added detection for Python (PyInstaller), Go/Wails, React Native macOS, and Capacitor (now 17 framework types)
- **Security analysis**: Electron apps with known CVEs are flagged with a shield icon, color-coded by severity (critical / high / medium / low)
- **Charts window**: Click the chart button in the stats bar to open a dedicated window with a pie chart, bar chart, and disk usage chart (requires macOS 14+)
- **Expanded detail drawer**: Expanding an app row now shows code signing status (authority, Team ID, notarization), key Info.plist fields, and security issues alongside the embedded framework list

### v1.0.0

- Initial release

## License

MIT
