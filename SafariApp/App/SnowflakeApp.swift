import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct SnowflakeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var monitor = ExtensionStateMonitor()

    var body: some Scene {
        Window("Snowflake", id: "main") {
            ContentView(monitor: monitor)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    monitor.refresh()
                }
        }
        .windowResizability(.contentSize)
        .defaultPosition(.center)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .help) {
                if let url = URL(string: "https://snowflake.torproject.org/") {
                    Link("Snowflake Project Website", destination: url)
                }
            }
        }
    }
}
