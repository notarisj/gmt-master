import SwiftUI

/// Where to type a time server, in Settings and in the screen saver's Options.
struct TimeServerField: View {
    @Binding var server: String
    private let time = ExactTime.shared

    var body: some View {
        TextField(text: $server, prompt: Text("None")) {
            Text("Time server")
            Text(status)
                .lineLimit(1)
        }
        .autocorrectionDisabled()
        .task(id: server) {
            // Nothing may be drawn that would notice it's time to ask.
            try? await Task.sleep(for: .seconds(1.1))
            if !Task.isCancelled { _ = time.date() }
        }
    }

    private var status: LocalizedStringKey {
        switch time.status {
        case .off: "Uses this Mac’s clock"
        case .checking: "Checking…"
        case .answered: "The watch follows this server"
        case .unanswered: "No answer. Uses this Mac’s clock"
        }
    }
}
