import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    // SwiftUI can materialize the application-delegate adaptor more than once
    // while constructing its scene graph. Keep process ownership global so
    // every delegate/content/commands path reaches the same retained child.
    static let sharedSupervisor = BackendSupervisor()
    let supervisor = AppDelegate.sharedSupervisor

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        supervisor.startIfNeeded()
        NSApp.activate()
    }

    func applicationWillTerminate(_ notification: Notification) {
        supervisor.shutdownForApplicationTermination()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(
        _ sender: NSApplication,
        hasVisibleWindows flag: Bool
    ) -> Bool {
        if !flag,
           let window = sender.windows.first(where: { !($0 is NSPanel) }) {
            window.makeKeyAndOrderFront(nil)
        }
        sender.activate()
        return true
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }
}

@main
struct LatticeScribeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup("LatticeScribe", id: "main") {
            ContentView(supervisor: appDelegate.supervisor)
        }
        .defaultSize(width: 1_200, height: 800)
        .windowResizability(.contentMinSize)
        .commands {
            AppCommands(supervisor: appDelegate.supervisor)
        }
    }
}
