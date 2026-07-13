import SwiftUI

struct FailureView: View {
    let failure: BackendFailure
    let retry: () -> Void
    let openLogs: () -> Void
    let quit: () -> Void

    @State private var showsDiagnostics = false

    var body: some View {
        VStack(spacing: 22) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 54))
                .foregroundStyle(.yellow)
                .accessibilityHidden(true)

            VStack(spacing: 10) {
                Text(failure.title)
                    .font(.title2.weight(.semibold))
                    .multilineTextAlignment(.center)
                Text(failure.summary)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: 620)

            if let diagnostics = failure.diagnosticHint, !diagnostics.isEmpty {
                DisclosureGroup("Technical details", isExpanded: $showsDiagnostics) {
                    ScrollView {
                        Text(diagnostics)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                    }
                    .frame(maxHeight: 150)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                    .padding(.top, 8)
                }
                .frame(maxWidth: 620)
            }

            HStack(spacing: 12) {
                Button("Open Logs", action: openLogs)
                Button("Quit", role: .destructive, action: quit)
                Button("Retry", action: retry)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(48)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
