import SwiftUI
import WidgetKit

/// Opened by hand, it shows the status and a switch. Opened by the widget, it switches and quits.
@main
struct ServerModeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    var body: some Scene { Settings { EmptyView() } }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow?
    private var openedByAddress = false

    func application(_ application: NSApplication, open urls: [URL]) {
        openedByAddress = true
        switch urls.first?.host() {
        case "refresh": reload(); quitUnlessOpen()
        case "server": Task { await change(to: .server); quitUnlessOpen() }
        case "travel": Task { await change(to: .travel); quitUnlessOpen() }
        default: show()
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        reload()
        // An address arrives just after launch, so wait a moment before showing the window.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { if !self.openedByAddress { self.show() } }
    }

    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool { show(); return false }
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }

    private func reload() { WidgetCenter.shared.reloadAllTimelines() }

    private func quitUnlessOpen() {
        // Leave time for the refresh to reach macOS.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { if self.window?.isVisible != true { NSApp.terminate(nil) } }
    }

    /// Runs the same script as the Raycast command. macOS asks for a fingerprint or password.
    func change(to mode: Status.Mode) async {
        let script = NSString(string: "~/.dotfiles/scripts/raycast/\(mode.rawValue).zsh").expandingTildeInPath
        let problem: String? = await Task.detached {
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(filePath: "/bin/zsh")
            process.arguments = [script]
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = pipe
            process.standardError = pipe
            do { try process.run() } catch { return error.localizedDescription }
            let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            return process.terminationStatus == 0 ? nil : output
        }.value
        reload()
        // Cancelling the password window is not an error worth a second window.
        if let problem, !problem.contains("User canceled"), !problem.contains("-128") {
            let alert = NSAlert()
            alert.messageText = "Nothing was changed"
            alert.informativeText = problem
            NSApp.activate()
            alert.runModal()
        }
    }

    private func show() {
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: StatusView(change: change)))
            window.title = "Server Mode"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

struct StatusView: View {
    let change: (Status.Mode) async -> Void
    @State private var status = Status.current()
    @State private var busy = false

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: status.symbol).font(.largeTitle).foregroundStyle(status.mode == .server ? .green : .orange)
            Text(status.title).font(.title2.bold())
            Text(status.detail).foregroundStyle(.secondary)
            Text(status.power).font(.callout).foregroundStyle(status.needsAttention ? .orange : .secondary)
            Button(status.mode == .server ? "Switch to Travel Mode" : "Switch to Server Mode") {
                busy = true
                Task { await change(status.mode.other); status = .current(); busy = false }
            }
            .keyboardShortcut(.defaultAction)
            .disabled(busy)
            .padding(.top, 6)
        }
        .padding(28)
        .frame(width: 320)
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in status = .current() }
    }
}
