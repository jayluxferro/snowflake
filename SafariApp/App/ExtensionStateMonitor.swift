import AppKit
import Foundation
import SafariServices

@MainActor
final class ExtensionStateMonitor: ObservableObject {
    enum Status: Equatable {
        case checking
        case enabled
        case disabled
        case error(String)
    }

    nonisolated static let extensionBundleIdentifier = "org.sperixlabs.torproject-snowflake.Extension"

    @Published private(set) var status: Status = .checking
    @Published private(set) var actionError: String?

    private var refreshTask: Task<Void, Never>?

    var appVersion: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(short) (\(build))"
    }

    var webExtensionVersion: String? {
        guard let plugInsURL = Bundle.main.builtInPlugInsURL else { return nil }
        let manifestURL = plugInsURL
            .appendingPathComponent("Snowflake Extension.appex")
            .appendingPathComponent("Contents/Resources/manifest.json")
        guard
            let data = try? Data(contentsOf: manifestURL),
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let version = json["version"] as? String
        else {
            return nil
        }
        return version
    }

    func refresh() {
        refreshTask?.cancel()
        status = .checking
        let identifier = Self.extensionBundleIdentifier
        refreshTask = Task { [weak self] in
            do {
                let isEnabled = try await Self.queryExtensionEnabled(identifier: identifier)
                guard !Task.isCancelled, let self else { return }
                self.status = isEnabled ? .enabled : .disabled
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.status = .error(error.localizedDescription)
            }
        }
    }

    func openSafariExtensionSettings() {
        actionError = nil
        let identifier = Self.extensionBundleIdentifier
        Task { [weak self] in
            do {
                try await Self.openExtensionPreferences(identifier: identifier)
            } catch {
                guard let self else { return }
                self.actionError = error.localizedDescription
            }
        }
    }

    private nonisolated static func queryExtensionEnabled(identifier: String) async throws -> Bool {
        let state = try await SFSafariExtensionManager.stateOfSafariExtension(withIdentifier: identifier)
        return state.isEnabled
    }

    private nonisolated static func openExtensionPreferences(identifier: String) async throws {
        try await SFSafariApplication.showPreferencesForExtension(withIdentifier: identifier)
    }
}
