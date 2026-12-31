import AppKit
import SwiftUI

struct ContentView: View {
    @ObservedObject var monitor: ExtensionStateMonitor

    var body: some View {
        VStack(spacing: 18) {
            appIconView

            VStack(spacing: 6) {
                Text("Snowflake for Safari")
                    .font(.title2.weight(.semibold))

                Text(versionLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            statusBadge

            Text("Help people in censored countries reach the Tor network by enabling the Snowflake proxy extension in Safari.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 10) {
                Button(action: { monitor.openSafariExtensionSettings() }) {
                    Label("Open Safari Extensions Settings…", systemImage: "safari")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                HStack(spacing: 12) {
                    Button(action: { monitor.refresh() }) {
                        Label("Refresh Status", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)

                    if let websiteURL = URL(string: "https://snowflake.torproject.org/") {
                        Link(destination: websiteURL) {
                            Label("Learn More", systemImage: "arrow.up.right.square")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.regular)
                    }
                }
            }

            if let actionError = monitor.actionError {
                Text(actionError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(28)
        .frame(width: 440)
        .onAppear {
            monitor.refresh()
        }
    }

    private var versionLine: String {
        if let extVersion = monitor.webExtensionVersion {
            return "App v\(monitor.appVersion) • Snowflake WebExt v\(extVersion)"
        }
        return "App v\(monitor.appVersion)"
    }

    @ViewBuilder
    private var appIconView: some View {
        if let icon = NSImage(named: NSImage.applicationIconName) {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 88, height: 88)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
        }
    }

    @ViewBuilder
    private var statusBadge: some View {
        HStack(spacing: 8) {
            switch monitor.status {
            case .checking:
                ProgressView()
                    .controlSize(.small)
                Text("Checking Safari extension status…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            case .enabled:
                Circle()
                    .fill(Color.green)
                    .frame(width: 9, height: 9)
                Text("Safari Extension is Enabled")
                    .font(.subheadline.weight(.medium))
            case .disabled:
                Circle()
                    .fill(Color.orange)
                    .frame(width: 9, height: 9)
                Text("Safari Extension is Disabled")
                    .font(.subheadline.weight(.medium))
            case .error(let message):
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
            Capsule(style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            Capsule(style: .continuous)
                .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
        )
    }
}
