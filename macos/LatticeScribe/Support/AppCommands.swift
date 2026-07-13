import AppKit
import SwiftUI

extension Notification.Name {
    static let latticeScribeOpenMedia = Notification.Name("LatticeScribe.OpenMedia")
    static let latticeScribeReloadInterface = Notification.Name("LatticeScribe.ReloadInterface")
    static let latticeScribeShowWebInspector = Notification.Name("LatticeScribe.ShowWebInspector")
}

struct AppCommands: Commands {
    let supervisor: BackendSupervisor

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About LatticeScribe") {
                NSApp.orderFrontStandardAboutPanel(options: [
                    .applicationName: "LatticeScribe",
                    .applicationVersion: Bundle.main.object(
                        forInfoDictionaryKey: "CFBundleShortVersionString"
                    ) as? String ?? "Development",
                    .credits: NSAttributedString(
                        string: "Private, local transcription for macOS."
                    ),
                ])
            }
        }

        CommandGroup(replacing: .newItem) {
            Button("Open Media…") {
                post(.latticeScribeOpenMedia)
            }
            .keyboardShortcut("o", modifiers: .command)
        }

        CommandGroup(after: .toolbar) {
            Button("Reload Interface") {
                post(.latticeScribeReloadInterface)
            }
            .keyboardShortcut("r", modifiers: .command)

            #if DEBUG
            Button("Show Web Inspector") {
                post(.latticeScribeShowWebInspector)
            }
            .keyboardShortcut("i", modifiers: [.command, .option])
            #endif
        }

        CommandGroup(replacing: .help) {
            Button("Open Logs Folder") {
                supervisor.openLogsFolder()
            }

            Button("Open Application Support Folder") {
                supervisor.openApplicationSupportFolder()
            }

            Divider()

            Button("LatticeScribe Documentation") {
                open("https://github.com/Foster1202/LatticeScribe#readme")
            }

            Button("LatticeScribe Project Page") {
                open("https://github.com/Foster1202/LatticeScribe")
            }
        }
    }

    private func post(_ name: Notification.Name) {
        NotificationCenter.default.post(name: name, object: nil)
    }

    private func open(_ address: String) {
        guard let url = URL(string: address) else { return }
        NSWorkspace.shared.open(url)
    }
}
