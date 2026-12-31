import SwiftUI
import AVFoundation
import os

/// Mix on iPhone: transitions you pick for each pair of songs in a playlist (Auto, Fade, Rise,
/// Blend, Cut) and how long they last. Stash for Windows also works out tempo and key and lines
/// the beats up; here the transitions shape volume, bass and a filter sweep, without tempo
/// changes (AVPlayer can't change speed and keep the pitch steady enough for that).
enum MixStyle: String, Codable, CaseIterable, Identifiable {
    case auto, fade, rise, blend, cut
    var id: String { rawValue }
    var label: String {
        switch self {
        case .auto: return "Auto"
        case .fade: return "Fade"
        case .rise: return "Rise"
        case .blend: return "Blend"
        case .cut: return "Cut"
        }
    }
    var about: String {
        switch self {
        case .auto: return "Starts as the song winds down (AutoMix), then fades"
        case .fade: return "One song fades out as the next fades in"
        case .rise: return "Both play; the first is filtered away, the bass hands over at the end"
        case .blend: return "Both play at full volume, the basslines swap halfway"
        case .cut: return "Switches over halfway, in a moment"
        }
    }
    var defaultSeconds: Double { self == .cut ? 4 : 8 }
}

struct MixChoice: Codable, Equatable {
    var style: MixStyle = .auto
    var seconds: Double = 8
}

struct PlaylistMix: Codable {
    var on = false
    var pairs: [String: MixChoice] = [:]
}

/// Every playlist's Mix settings, kept on the phone.
@MainActor
final class MixStore: ObservableObject {
    static let shared = MixStore()
    @Published private(set) var mixes: [String: PlaylistMix] = [:]
    private let defaultsKey = "playlistMixes"

    init() {
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let saved = try? JSONDecoder().decode([String: PlaylistMix].self, from: data) { mixes = saved }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(mixes) { UserDefaults.standard.set(data, forKey: defaultsKey) }
    }

    func isOn(_ playlistKey: String?) -> Bool { playlistKey.map { mixes[$0]?.on ?? false } ?? false }
    func setOn(_ playlistKey: String, _ on: Bool) { mixes[playlistKey, default: PlaylistMix()].on = on; save() }

    static func pairKey(_ a: String, _ b: String) -> String { "\(a)>\(b)" }
    func choice(_ playlistKey: String, from a: String, to b: String) -> MixChoice {
        mixes[playlistKey]?.pairs[Self.pairKey(a, b)] ?? MixChoice()
    }
    func set(_ choice: MixChoice, _ playlistKey: String, from a: String, to b: String) {
        mixes[playlistKey, default: PlaylistMix(on: true)].pairs[Self.pairKey(a, b)] = choice
        save()
    }
}

/// A transition's filter and bass moves for one playing item, read by its effects tap on the
/// audio thread. Neutral (nothing applied) outside transitions.
final class TransitionFX: @unchecked Sendable {
    private var lock = os_unfair_lock()
    private var lowpassHz: Double = 22_000
    private var bassDb: Double = 0

    func set(lowpassHz: Double, bassDb: Double) {
        os_unfair_lock_lock(&lock)
        self.lowpassHz = lowpassHz; self.bassDb = bassDb
        os_unfair_lock_unlock(&lock)
    }
    func reset() { set(lowpassHz: 22_000, bassDb: 0) }

    var values: (lowpassHz: Double, bassDb: Double) {
        os_unfair_lock_lock(&lock)
        defer { os_unfair_lock_unlock(&lock) }
        return (lowpassHz, bassDb)
    }

    @MainActor private static let all = NSMapTable<AVPlayerItem, TransitionFX>.weakToStrongObjects()
    @MainActor static func register(_ fx: TransitionFX, for item: AVPlayerItem) { all.setObject(fx, forKey: item) }
    @MainActor static func of(_ item: AVPlayerItem?) -> TransitionFX? { item.flatMap { all.object(forKey: $0) } }
}

/// The volume, bass and filter of both songs at a point in a transition (t from 0 to 1).
struct MixShape {
    let style: MixStyle

    func volumes(_ t: Double) -> (out: Double, in: Double) {
        switch style {
        case .auto, .fade:
            return (cos(t * .pi / 2), sin(t * .pi / 2))
        case .rise, .blend:
            let out = t < 0.75 ? 1 : cos((t - 0.75) / 0.25 * .pi / 2)
            let inn = t < 0.25 ? sin(t / 0.25 * .pi / 2) : 1
            return (out, inn)
        case .cut:
            return t < 0.5 ? (1, 0) : (0, 1)
        }
    }

    /// Bass cut on each song (dB, 0 = untouched): the basslines hand over so they never clash.
    func bass(_ t: Double) -> (out: Double, in: Double) {
        let cut = -26.0
        switch style {
        case .blend: return t < 0.5 ? (0, cut) : (cut, 0)
        case .rise: return t < 0.98 ? (0, cut) : (cut, 0)
        default: return (0, 0)
        }
    }

    /// The outgoing song's low-pass sweep (Rise): 22 kHz down to 260 Hz.
    func lowpass(_ t: Double) -> Double {
        style == .rise ? 22_000 * pow(260.0 / 22_000, t) : 22_000
    }
}

/// The Mix sheet on a playlist: Mix on or off, and the transition for each pair of songs.
struct MixSheet: View {
    let playlist: Playlist
    @ObservedObject private var store = MixStore.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let tracks = playlist.orderedTracks
        NavigationStack {
            List {
                Section {
                    Toggle("Mix this playlist", isOn: Binding(get: { store.isOn(playlist.key) },
                                                              set: { store.setOn(playlist.key, $0) }))
                } footer: {
                    Text("Songs play into each other with the transitions below when you play this playlist in order. Shuffle plays them normally. Stash for Windows can also line up the beats.")
                }
                if store.isOn(playlist.key), tracks.count > 1 {
                    Section("Transitions") {
                        ForEach(0..<(tracks.count - 1), id: \.self) { i in
                            pairRow(tracks[i], tracks[i + 1])
                        }
                    }
                }
            }
            .navigationTitle("Mix")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    @ViewBuilder
    private func pairRow(_ a: Track, _ b: Track) -> some View {
        let choice = store.choice(playlist.key, from: a.key, to: b.key)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(a.title).lineLimit(1)
                Image(systemName: "arrow.right").font(.caption).foregroundStyle(Palette.secondary)
                Text(b.title).lineLimit(1)
            }
            .font(.subheadline.weight(.semibold))
            HStack {
                Menu {
                    ForEach(MixStyle.allCases) { style in
                        Button {
                            store.set(MixChoice(style: style, seconds: style.defaultSeconds), playlist.key, from: a.key, to: b.key)
                        } label: { Label(style.label, systemImage: choice.style == style ? "checkmark" : "") }
                    }
                } label: {
                    Label(choice.style.label, systemImage: choice.style == .auto ? "sparkles" : "slider.horizontal.3")
                        .font(.subheadline)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Palette.cardRaised, in: Capsule())
                }
                if choice.style != .auto {
                    Menu {
                        ForEach([2.0, 4, 8, 12, 16], id: \.self) { s in
                            Button("\(Int(s)) seconds") {
                                store.set(MixChoice(style: choice.style, seconds: s), playlist.key, from: a.key, to: b.key)
                            }
                        }
                    } label: {
                        Text("\(Int(choice.seconds)) s").font(.subheadline)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Palette.cardRaised, in: Capsule())
                    }
                }
                Spacer()
            }
            Text(choice.style.about).font(.caption).foregroundStyle(Palette.secondary)
        }
        .padding(.vertical, 2)
    }
}
