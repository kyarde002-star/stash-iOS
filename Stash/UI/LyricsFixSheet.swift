import SwiftUI

/// "Wrong lyrics?": LRCLIB's other lyrics for the song (or for words you type). The one you
/// pick, or "No lyrics for this song", is kept for this song until you go back to automatic.
struct LyricsFixSheet: View {
    let item: QueueItem
    let picked: Bool
    let onDone: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [LyricsCandidate] = []
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Search other words (song and artist)", text: $query)
                        .submitLabel(.search)
                        .autocorrectionDisabled()
                        .onSubmit { Task { await search() } }
                } footer: {
                    Text("Pick the right lyrics for \(item.title) · \(item.artist). Stash keeps your pick for this song.")
                }
                Section("LRCLIB") {
                    if loading {
                        HStack { Spacer(); ProgressView(); Spacer() }
                    } else if let error {
                        Text(error).foregroundStyle(Palette.secondary)
                    } else if results.isEmpty {
                        Text("LRCLIB has nothing for that. Try other words, like the song's name in its own language.")
                            .foregroundStyle(Palette.secondary)
                    }
                    ForEach(results) { c in
                        Button { Task { await choose(c) } } label: { row(c) }
                            .buttonStyle(.plain)
                    }
                }
                Section {
                    if picked {
                        Button { Task { await finish("Back to the automatic lyrics") { await LyricsService.shared.automatic(item.key) } } } label: {
                            Label("Back to automatic", systemImage: "arrow.uturn.backward")
                        }
                    }
                    Button(role: .destructive) {
                        Task { await finish("No lyrics for this song. Find lyrics brings them back.") { await LyricsService.shared.hide(item.key) } }
                    } label: { Label("No lyrics for this song", systemImage: "eye.slash") }
                }
            }
            .navigationTitle("Wrong lyrics?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .task { await search() }
        }
    }

    private func row(_ c: LyricsCandidate) -> some View {
        let secs = Double(item.durationMs) / 1000
        let sameLength = secs > 0 && c.duration > 0 && abs(c.duration - secs) <= 3
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(c.title).font(.body.weight(.semibold)).lineLimit(1)
                Text(c.instrumental ? "Instrumental" : c.synced ? "Synced" : "Plain")
                    .font(.caption2.weight(.bold)).padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.white.opacity(0.12), in: Capsule())
            }
            Text([c.artist, c.album, c.duration > 0 ? Self.clock(c.duration) + (sameLength ? " (same length)" : "") : ""]
                .filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.caption).foregroundStyle(Palette.secondary).lineLimit(1)
            if !c.preview.isEmpty {
                Text(c.preview).font(.caption).italic().foregroundStyle(Palette.secondary.opacity(0.8)).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private static func clock(_ s: Double) -> String {
        let t = Int(s.rounded())
        return "\(t / 60):" + String(format: "%02d", t % 60)
    }

    @MainActor private func search() async {
        loading = true
        error = nil
        do {
            results = try await LyricsService.shared.candidates(for: item, query: query)
        } catch {
            results = []
            self.error = "Couldn't reach LRCLIB. Check your connection."
        }
        loading = false
    }

    @MainActor private func choose(_ c: LyricsCandidate) async {
        await finish("Using these lyrics for this song") { await LyricsService.shared.choose(item.key, c) }
    }

    @MainActor private func finish(_ message: String, _ action: () async -> Void) async {
        await action()
        UIRouter.shared.showToast(message)
        onDone()
        dismiss()
    }
}
