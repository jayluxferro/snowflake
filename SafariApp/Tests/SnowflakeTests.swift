import Foundation
import XCTest
@testable import Snowflake

final class SnowflakeTests: XCTestCase {

    func testExtensionBundleIdentifierMatchesAppNamespace() {
        let appID = Bundle.main.bundleIdentifier
        XCTAssertEqual(appID, "org.sperixlabs.torproject-snowflake")
        XCTAssertEqual(
            ExtensionStateMonitor.extensionBundleIdentifier,
            "org.sperixlabs.torproject-snowflake.Extension"
        )
    }

    func testEmbeddedSafariExtensionBundleAndManifestIntegrity() throws {
        let plugInsURL = try XCTUnwrap(Bundle.main.builtInPlugInsURL, "App missing PlugIns directory")
        let appexURL = plugInsURL.appendingPathComponent("Snowflake Extension.appex")
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: appexURL.path),
            "Missing embedded Snowflake Extension.appex at \(appexURL.path)"
        )

        let resourcesURL = appexURL.appendingPathComponent("Contents/Resources")
        let manifestURL = resourcesURL.appendingPathComponent("manifest.json")
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: manifestURL.path),
            "manifest.json must be at the top level of Contents/Resources"
        )

        let data = try Data(contentsOf: manifestURL)
        let manifest = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: data) as? [String: Any],
            "manifest.json must be a JSON object"
        )

        XCTAssertEqual(manifest["manifest_version"] as? Int, 2)
        let background = try XCTUnwrap(manifest["background"] as? [String: Any])
        XCTAssertEqual(background["persistent"] as? Bool, true)
        XCTAssertEqual(background["scripts"] as? [String], ["snowflake.js"])

        let csp = try XCTUnwrap(manifest["content_security_policy"] as? String)
        XCTAssertTrue(csp.contains("connect-src 'self'"), "CSP connect-src must include 'self' for locale fetch in consent.html")
        XCTAssertTrue(csp.contains("torproject.net"), "CSP must allow torproject.net endpoints")

        let requiredResources = [
            "snowflake.js",
            "embed.html",
            "embed.css",
            "embed.js",
            "popup.js",
            "consent.html",
            "consent.js",
            "index.js",
            "index.css",
            "bootstrap.css",
            "assets/toolbar-on-48.png",
            "assets/toolbar-on-96.png",
            "assets/toolbar-off-48.png",
            "assets/toolbar-running-48.png",
            "_locales/en_US/messages.json"
        ]

        for relativePath in requiredResources {
            let fileURL = resourcesURL.appendingPathComponent(relativePath)
            XCTAssertTrue(
                FileManager.default.fileExists(atPath: fileURL.path),
                "Missing required extension resource: \(relativePath)"
            )
        }

        // Regression test: ensure no unreplaced build macros remain in bundled JS files.
        let unreplacedMacros = [
            "USE_V3_MANIFEST",
            "USE_V3_INIT",
            "USE_V3_POPUP_INIT",
            "SUPPORTS_WEBEXT_OPTIONAL_BACKGROUND_PERMISSION"
        ]
        for jsName in ["snowflake.js", "embed.js", "popup.js", "consent.js"] {
            let jsText = try String(contentsOf: resourcesURL.appendingPathComponent(jsName), encoding: .utf8)
            for macro in unreplacedMacros {
                XCTAssertFalse(
                    jsText.contains(macro),
                    "Bundled \(jsName) contains unreplaced macro \(macro)"
                )
            }
        }

        // Regression test: ensure every local CSS url(...) resolves to a bundled file.
        let cssRegex = try NSRegularExpression(pattern: #"url\(\s*["']?([^"')]+)["']?\s*\)"#)
        for cssName in ["index.css", "embed.css", "bootstrap.css"] {
            let cssText = try String(contentsOf: resourcesURL.appendingPathComponent(cssName), encoding: .utf8)
            let range = NSRange(cssText.startIndex..<cssText.endIndex, in: cssText)
            for match in cssRegex.matches(in: cssText, range: range) {
                guard let refRange = Range(match.range(at: 1), in: cssText) else { continue }
                let ref = String(cssText[refRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                if ref.hasPrefix("data:") || ref.hasPrefix("http://") || ref.hasPrefix("https://") || ref.hasPrefix("#") {
                    continue
                }
                let cleaned = ref.hasPrefix("./") ? String(ref.dropFirst(2)) : ref
                let target = resourcesURL.appendingPathComponent(cleaned)
                XCTAssertTrue(
                    FileManager.default.fileExists(atPath: target.path),
                    "Broken CSS url('\(ref)') in \(cssName)"
                )
            }
        }

        // Regression test: App Store Connect requires every locale's appDesc <= 112 UTF-16 chars.
        let localesURL = resourcesURL.appendingPathComponent("_locales")
        let localeDirs = try FileManager.default.contentsOfDirectory(
            at: localesURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        XCTAssertGreaterThanOrEqual(localeDirs.count, 30)
        for localeDir in localeDirs {
            let messagesURL = localeDir.appendingPathComponent("messages.json")
            let messagesData = try Data(contentsOf: messagesURL)
            let messages = try XCTUnwrap(
                try JSONSerialization.jsonObject(with: messagesData) as? [String: Any],
                "Invalid messages.json in \(localeDir.lastPathComponent)"
            )
            let appDesc = try XCTUnwrap(
                (messages["appDesc"] as? [String: Any])?["message"] as? String,
                "Missing appDesc.message in \(localeDir.lastPathComponent)"
            )
            XCTAssertLessThanOrEqual(
                appDesc.utf16.count,
                112,
                "Locale \(localeDir.lastPathComponent) appDesc exceeds 112-char App Store limit (\(appDesc.utf16.count))"
            )
        }
    }

    func testWebExtensionHandlerPayloadHandlesAllInputShapes() {
        let nilResponse = SafariWebExtensionHandler.buildResponsePayload(for: nil)
        XCTAssertEqual(nilResponse["ok"] as? Bool, true)
        XCTAssertNil(nilResponse["echo"])

        let dictResponse = SafariWebExtensionHandler.buildResponsePayload(for: ["action": "ping"])
        XCTAssertEqual(dictResponse["ok"] as? Bool, true)
        XCTAssertEqual((dictResponse["echo"] as? [String: String])?["action"], "ping")

        let stringResponse = SafariWebExtensionHandler.buildResponsePayload(for: "status")
        XCTAssertEqual(stringResponse["ok"] as? Bool, true)
        XCTAssertEqual(stringResponse["echo"] as? String, "status")
    }
}
