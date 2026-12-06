import SwiftUI
import AppKit
import ApplicationServices
import Combine

@main
struct iPhoneMagicTrackpadReceiverApp: App {
    @StateObject private var server = UDPMouseServer()

    var body: some Scene {
        MenuBarExtra {
            ReceiverMenuBarView(server: server)
        } label: {
            MenuBarStatusIcon(server: server)
        }
        .menuBarExtraStyle(.window)
    }
}

struct MenuBarStatusIcon: View {
    @ObservedObject var server: UDPMouseServer

    @State private var didStartServer = false

    var body: some View {
        Image(systemName: "cursorarrow")
            .onAppear {
                guard !didStartServer else { return }

                didStartServer = true
                server.start()
            }
    }
}

struct ReceiverMenuBarView: View {
    @ObservedObject var server: UDPMouseServer

    @State private var accessibilityAllowed = AXIsProcessTrusted()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("iPhone Trackpad Receiver")
                .font(.headline)

            Divider()

            HStack(spacing: 8) {
                Circle()
                    .fill(server.status.contains("Failed") || server.status.contains("Stopped") ? Color.orange : Color.green)
                    .frame(width: 10, height: 10)

                Text(server.status)
                    .font(.subheadline)
                    .bold()
            }

            HStack(spacing: 10) {
                Text("Accessibility:")
                    .font(.subheadline)

                Text(accessibilityAllowed ? "Allowed" : "Check Settings")
                    .font(.subheadline)
                    .bold()
                    .foregroundStyle(accessibilityAllowed ? Color.green : Color.orange)

                Spacer()

                Button("Open") {
                    openAccessibilitySettings()

                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                        accessibilityAllowed = AXIsProcessTrusted()
                    }
                }
            }

            Divider()

            if server.status == "Stopped" {
                Button("Start Receiver") {
                    server.start()
                }
            } else {
                Button("Stop Receiver") {
                    server.stop()
                }
            }

            Divider()

            Button("Quit App") {
                server.shutdown()
                NSApplication.shared.terminate(nil)
            }
        }
        .padding(16)
        .frame(width: 340)
        .onAppear {
            accessibilityAllowed = AXIsProcessTrusted()
        }
        .onReceive(
            Timer.publish(every: 1.0, on: .main, in: .common).autoconnect()
        ) { _ in
            accessibilityAllowed = AXIsProcessTrusted()
        }
    }

    private func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
