import SwiftUI

struct DebugLogView: View {
    @State private var lines: [String] = []

    var body: some View {
        List {
            if lines.isEmpty {
                ContentUnavailableView(
                    "No Logs Yet",
                    systemImage: "doc.text",
                    description: Text("Press Play — entries appear here with thread and queue info.")
                )
            } else {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)
                }
            }
        }
        .navigationTitle("Debug Log")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Clear") {
                    Task {
                        await PlayerDebugLog.clear()
                        lines = []
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Copy") {
                    UIPasteboard.general.string = lines.joined(separator: "\n")
                }
                .disabled(lines.isEmpty)
            }
        }
        .task {
            while !Task.isCancelled {
                lines = await PlayerDebugLog.recentLines()
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }
}
