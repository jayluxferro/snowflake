# Snowflake for Safari

<p align="center">
  <img src="SafariApp/Extension/Resources/assets/toolbar-on-96.png" width="96" height="96" alt="Snowflake" />
</p>

Snowflake is a Tor Project pluggable transport that helps people in censored countries access the internet by routing their connection through volunteer WebRTC proxies. Learn more at https://snowflake.torproject.org.

This repository packages Tor Project's upstream [snowflake-webext](https://gitlab.torproject.org/tpo/anti-censorship/pluggable-transports/snowflake-webext) (`v0.10.3`) as a native macOS SwiftUI host application and Safari Web Extension (Manifest V2 persistent background page for WebRTC), with reproducible signing and packaging for Universal (`arm64` + `x86_64`) `.app`, `.zip`, `.dmg`, and `.pkg` distribution.

## Installation

### GitHub Releases (Direct Download)
1. Download the latest release from [GitHub Releases](https://github.com/jayluxferro/snowflake/releases/latest):
   - **`Snowflake-<version>.dmg`** — Disk image; drag `Snowflake.app` into **Applications**.
   - **`Snowflake-<version>.pkg`** — Signed macOS Installer; installs directly into `/Applications/Snowflake.app`.
   - **`Snowflake-<version>.zip`** — Signed `Snowflake.app` archive.
   - **`SHA256SUMS.txt`** — Checksums to verify downloads (`shasum -a 256 -c SHA256SUMS.txt`).
2. Launch **Snowflake** from `/Applications`.
3. Click **Open Safari Extensions Settings…** and enable **Snowflake**.
4. Click the **Snowflake** toolbar button in Safari and accept the privacy consent prompt to start volunteering.

### Mac App Store
- [Download Snowflake Safari Extension](https://apps.apple.com/us/app/torproject-snowflake/id1597501940)

## Requirements (Building from Source)

- macOS 13.0+ (built with Xcode 16+ / Swift 6)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)
- Node.js 20+ (used solely for pure-Node extension assembly and validation — no `npm install` or `gsed` required)
- Apple signing certificates in your Keychain (`Developer ID Application` and `Developer ID Installer` for direct distribution, or `Apple Distribution` / `3rd Party Mac Developer Installer` for Mac App Store)

## Quick Start

```bash
# 1. Sync latest upstream Tor snowflake-webext + translations
make sync

# 2. Build, sign, package (.app, .zip, .dmg, .pkg), and verify everything
make dist
```

Release artifacts are written to `dist/`:
- `dist/Snowflake.app` — Universal (`arm64` + `x86_64`) signed app bundle with Hardened Runtime
- `dist/Snowflake-<version>.zip` — Notarization-ready archive of `Snowflake.app`
- `dist/Snowflake-<version>.dmg` — Signed compressed disk image with `/Applications` link
- `dist/Snowflake-<version>.pkg` — Signed macOS Distribution Installer targeting `/Applications`
- `dist/SHA256SUMS.txt` — SHA-256 checksums for all archives

## Common Targets

| Command | Description |
|---|---|
| `make sync` | Clone or update upstream `snowflake-webext` + `translation` submodule into `src/` |
| `make webext` | Assemble & validate Safari MV2 WebExtension into `SafariApp/Extension/Resources/` |
| `make project` | Regenerate `Snowflake.xcodeproj` from `project.yml` |
| `make test` | Run `SnowflakeTests` via `xcodebuild test` |
| `make app` | Build & sign Universal Release `dist/Snowflake.app` + `.zip` |
| `make dmg` | Build & sign `dist/Snowflake-<version>.dmg` |
| `make pkg` | Build & sign `dist/Snowflake-<version>.pkg` |
| `make dist` | Run `app` → `dmg` → `pkg` → `verify` |
| `make appstore` | Build & sign for Mac App Store (`Apple Distribution` + `3rd Party Mac Developer Installer`) |
| `make upload-appstore` | Archive Universal Release and upload directly to App Store Connect |
| `make verify` | Verify architectures, strict deep code signatures, entitlements, locales, JS syntax, DMG, and PKG |
| `make clean` | Remove `dist/` and `tmp/` |

### Signing Modes & Overrides

Override `SIGN_MODE` (`developer-id`, `dev`, `app-store`, or `adhoc`) or explicit certificate hashes:

```bash
# Local ad-hoc unsigned build (no Apple Developer certificate needed)
make dist SIGN_MODE=adhoc

# Local Apple Development build
make app SIGN_MODE=dev

# Explicit signing identity overrides
APP_SIGN_IDENTITY="<SHA-1>" INSTALLER_SIGN_IDENTITY="<SHA-1>" make dist
```

### Notarization & Stapling

Store your Apple notarization credentials once in Keychain:

```bash
xcrun notarytool store-credentials snowflake-notary \
  --apple-id "you@example.com" \
  --team-id "3Y37VQ6H2R" \
  --password "<app-specific-password>"
```

Then notarize and staple the built `.dmg` and `.pkg`:

```bash
NOTARY_PROFILE=snowflake-notary make notarize
```

## Project Layout

- `Config/Version.xcconfig` — App version (`MARKETING_VERSION`), build number, Team ID, and bundle identifiers
- `project.yml` — XcodeGen specification (single source of truth for `Snowflake.xcodeproj`)
- `SafariApp/App/` — Native SwiftUI macOS host app (`SnowflakeApp.swift`, `ExtensionStateMonitor.swift`, `ContentView.swift`, entitlements, assets)
- `SafariApp/Extension/` — Safari Web Extension handler (`SafariWebExtensionHandler.swift`), entitlements, and generated `Resources/`
- `SafariApp/Tests/` — XCTest suite validating bundle integrity, manifest CSP, CSS asset references, macro expansion, and native handler safety
- `scripts/` — Reproducible sync, pure-Node WebExtension builder, Universal build/sign, DMG/PKG packagers, notarization, and verification scripts

## Preview

![Snowflake Safari Extension](docs/web.png)

## Upstream

- Tor Project Snowflake WebExtension: https://gitlab.torproject.org/tpo/anti-censorship/pluggable-transports/snowflake-webext
- Mac App Store: https://apps.apple.com/us/app/torproject-snowflake/id1597501940
