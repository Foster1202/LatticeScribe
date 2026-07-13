import SwiftUI

struct ContentView: View {
    @ObservedObject var supervisor: BackendSupervisor

    var body: some View {
        Group {
            switch supervisor.phase {
            case .idle:
                StartupView(message: "Preparing LatticeScribe…")
            case let .starting(message):
                StartupView(message: message)
            case let .ready(baseURL):
                LatticeWebView(baseURL: baseURL)
            case let .failed(failure):
                FailureView(
                    failure: failure,
                    retry: supervisor.retry,
                    openLogs: supervisor.openLogsFolder,
                    quit: { NSApp.terminate(nil) }
                )
            }
        }
        .frame(minWidth: 840, minHeight: 600)
    }
}
