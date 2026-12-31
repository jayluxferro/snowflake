import Foundation
import OSLog
import SafariServices

final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    private let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "org.sperixlabs.torproject-snowflake.Extension",
        category: "WebExtension"
    )

    func beginRequest(with context: NSExtensionContext) {
        let requestItem = context.inputItems.first as? NSExtensionItem
        let message = requestItem?.userInfo?[SFExtensionMessageKey]
        logger.debug("Received native message from Safari Web Extension")

        let payload = Self.buildResponsePayload(for: message)
        let response = NSExtensionItem()
        response.userInfo = [SFExtensionMessageKey: payload]
        context.completeRequest(returningItems: [response], completionHandler: nil)
    }

    static func buildResponsePayload(for message: Any?) -> [String: Any] {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0"
        var response: [String: Any] = [
            "ok": true,
            "appVersion": version
        ]
        if let dict = message as? [String: Any] {
            response["echo"] = dict
        } else if let text = message as? String {
            response["echo"] = text
        }
        return response
    }
}
