import SwiftUI
import SwiftData

struct SearchSuggestions: Sendable {
    var queries: [String] = []
    var songs: [RemoteTrack] = []
    var artists: [RemoteArtist] = []
}

@MainActor
final class SearchModel: ObservableObject {
    @Published var suggestions = SearchSuggestions()
    @Published var recent: [String] = UserDefaults.standard.stringArray(forKey: "recentSearches") ?? []
    private var suggestTask: Task<Void, Never>?

    func suggest(_ raw: String) {
        suggestTask?.cancel()
        let q = raw.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { suggestions = SearchSuggestions(); return }
        suggestTask = Task {
            try? await Task.sleep(nanoseconds: 140_000_000)
            guard !Task.isCancelled, let found = try? await YTMusicClient.shared.suggestions(q), !Task.isCancelled else { return }
            suggestions = found
        }
    }

    func remember(_ raw: String) {
        let q = raw.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        recent = Array(([q] + recent.filter { $0.caseInsensitiveCompare(q) != .orderedSame }).prefix(8))
        UserDefaults.standard.set(recent, forKey: "recentSearches")
    }

    func forget(_ q: String) {
        recent.removeAll { $0 == q }
        UserDefaults.standard.set(recent, forKey: "recentSearches")
    }

    @Published var moods: [MoodTile] = []
    @Published var genres: [MoodTile] = []
    @Published var songs: [RemoteTrack] = []
    @Published var albums: [RemoteAlbum] = []
    @Published var artists: [RemoteArtist] = []
    @Published var loading = false
    @Published var error: String?
    private var task: Task<Void, Never>?

    nonisolated static func songs(_ q: String) async -> [RemoteTrack] { (try? await YTMusicClient.shared.searchSongs(q)) ?? [] }
    nonisolated static func artists(_ q: String) async -> [RemoteArtist] { (try? await YTMusicClient.shared.searchArtists(q)) ?? [] }
    nonisolated static func ytAlbums(_ q: String) async -> [RemoteAlbum] { (try? await YTMusicClient.shared.searchAlbums(q)) ?? [] }

    func loadTiles() async {
        guard moods.isEmpty, let grids = try? await YTMusicClient.shared.moodsAndGenres() else { return }
        moods = grids.moods
        genres = grids.genres
    }

    func search(_ raw: String, delay: UInt64 = 350_000_000) {
        task?.cancel()
        let q = raw.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { songs = []; albums = []; artists = []; error = nil; return }
        task = Task {
            try? await Task.sleep(nanoseconds: delay)
            guard !Task.isCancelled else { return }
            loading = true
            defer { loading = false }
            async let s = Self.songs(q)
            async let a = Self.artists(q)
            async let yAlbums = Self.ytAlbums(q)
            async let qAlbums = QobuzClient.shared.searchAlbums(q, limit: 8)
            let (songs, artists, ytAlbums, qobuzAlbums) = await (s, a, yAlbums, qAlbums)
            guard !Task.isCancelled else { return }
            self.songs = songs
            self.artists = Array(artists.prefix(6))
            // Qobuz first: those can play in lossless with your account.
            self.albums = Array((qobuzAlbums + ytAlbums).prefix(16))
            error = (self.songs.isEmpty && self.albums.isEmpty && self.artists.isEmpty) ? "Nothing found." : nil
        }
    }
}

struct SearchView: View {
    @StateObject private var model = SearchModel()
    @State private var query = ""
    @FocusState private var focused: Bool
    @Query(filter: #Predicate<Track> { !$0.blocked }, sort: \Track.title) private var library: [Track]
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var accent: AccentStore
    @EnvironmentObject private var settings: AppSettings

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    private var libraryHits: [Track] {
        guard query.count >= 2 else { return [] }
        return library.filter { $0.title.localizedCaseInsensitiveContains(query) || $0.artist.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                searchBar
                if focused && !(query.trimmingCharacters(in: .whitespaces).isEmpty && model.recent.isEmpty) {
                    suggestionList
                } else if query.trimmingCharacters(in: .whitespaces).count < 2 {
                    if settings.moodsInSearch {
                        tiles("Moods & moments", model.moods)
                        tiles("Genres", model.genres)
                    }
                } else {
                    results
                }
            }
            .padding(.vertical, 8)
        }
        .scrollDismissesKeyboard(.immediately)
        .screenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .task { await model.loadTiles() }
        .onChange(of: query) { _, q in model.search(q); model.suggest(q) }
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(accent.color)
            TextField("Songs, artists, albums…", text: $query)
                .focused($focused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit { model.remember(query); model.search(query, delay: 0) }
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.tertiary) }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 13)
        .background(Palette.card, in: Capsule())
        .padding(.horizontal, 18)
    }

    /// While you type, like Spotify: ways to finish the search (↖ fills the box without searching),
    /// your own songs, then YouTube Music's top songs and artists. Empty box: recent searches.
    @ViewBuilder
    private var suggestionList: some View {
        let q = query.trimmingCharacters(in: .whitespaces)
        VStack(alignment: .leading, spacing: 0) {
            if q.isEmpty {
                if !model.recent.isEmpty {
                    Text("Recent searches").font(.headline).padding(.horizontal, 18).padding(.bottom, 6)
                    ForEach(model.recent, id: \.self) { r in
                        suggestionRow(r, icon: "clock.arrow.circlepath") {
                            Button { model.forget(r) } label: { Image(systemName: "xmark").foregroundStyle(Palette.secondary) }
                                .buttonStyle(.plain).accessibilityLabel("Remove \(r)")
                        }
                    }
                }
            } else {
                suggestionRow(q, icon: "magnifyingglass") { EmptyView() }
                ForEach(model.suggestions.queries.filter { $0.caseInsensitiveCompare(q) != .orderedSame }, id: \.self) { s in
                    suggestionRow(s, icon: "magnifyingglass") {
                        Button { query = s } label: { Image(systemName: "arrow.up.left").foregroundStyle(Palette.secondary) }
                            .buttonStyle(.plain).accessibilityLabel("Fill in \(s)")
                    }
                }
                ForEach(Array(libraryHits.prefix(2).enumerated()), id: \.offset) { i, t in
                    TrackRow(track: t) { model.remember(q); focused = false; player.play(libraryHits.map(QueueItem.init), startAt: i, context: "Search") }
                        .padding(.horizontal, 18)
                }
                ForEach(Array(model.suggestions.songs.enumerated()), id: \.offset) { i, r in
                    RemoteTrackRow(track: r) { model.remember(q); focused = false; player.play(model.suggestions.songs.map { QueueItem($0) }, startAt: i, context: "Search: \(q)") }
                        .padding(.horizontal, 18)
                }
                ForEach(model.suggestions.artists) { a in
                    NavigationLink { ArtistView(artist: a) } label: {
                        HStack(spacing: 12) {
                            Artwork(url: a.artURL, size: 48, corner: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(a.name).font(.body)
                                Text("Artist").font(.caption).foregroundStyle(Palette.secondary)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 18).padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .simultaneousGesture(TapGesture().onEnded { model.remember(q) })
                }
            }
        }
    }

    private func suggestionRow<Accessory: View>(_ text: String, icon: String, @ViewBuilder accessory: () -> Accessory) -> some View {
        HStack(spacing: 14) {
            Button {
                query = text
                model.remember(text)
                focused = false
                model.search(text, delay: 0)
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: icon).foregroundStyle(Palette.secondary).frame(width: 28)
                    highlighted(text).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            accessory()
        }
        .padding(.horizontal, 18).padding(.vertical, 11)
    }

    /// What you typed plain, the rest bold, as search boxes do.
    private func highlighted(_ text: String) -> Text {
        let typed = query.trimmingCharacters(in: .whitespaces)
        guard !typed.isEmpty, text.lowercased().hasPrefix(typed.lowercased()), text.count > typed.count else { return Text(text) }
        return Text(String(text.prefix(typed.count))) + Text(String(text.dropFirst(typed.count))).bold()
    }

    @ViewBuilder
    private func tiles(_ title: String, _ items: [MoodTile]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(title).font(.headline).padding(.horizontal, 18)
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(items) { tile in
                        NavigationLink { MoodPageView(tile: tile) } label: {
                            Text(tile.title).font(.subheadline.weight(.medium)).foregroundStyle(.white)
                                .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
                                .padding(.horizontal, 12)
                                .background(
                                    LinearGradient(colors: [Self.tileColor(tile).opacity(0.75), Self.tileColor(tile).opacity(0.3)],
                                                   startPoint: .leading, endPoint: .trailing),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 18)
            }
        } else if model.moods.isEmpty {
            ProgressView().frame(maxWidth: .infinity).padding(30)
        }
    }

    /// YouTube's stripe colour, muted like Android's tiles.
    static func tileColor(_ tile: MoodTile) -> Color {
        guard let argb = tile.color else { return Color(white: 0.3) }
        let r = Double((argb >> 16) & 0xFF) / 255, g = Double((argb >> 8) & 0xFF) / 255, b = Double(argb & 0xFF) / 255
        let mix = 0.55
        return Color(red: r * mix + 0.25 * (1 - mix), green: g * mix + 0.25 * (1 - mix), blue: b * mix + 0.28 * (1 - mix))
    }

    @ViewBuilder
    private var results: some View {
        if model.loading && model.songs.isEmpty { ProgressView().frame(maxWidth: .infinity).padding() }
        if let e = model.error, !model.loading { Text(e).foregroundStyle(Palette.secondary).padding(.horizontal, 18) }

        if !libraryHits.isEmpty {
            section("In your library") {
                ForEach(Array(libraryHits.prefix(5).enumerated()), id: \.offset) { i, t in
                    TrackRow(track: t) { player.play(libraryHits.map(QueueItem.init), startAt: i, context: "Search") }
                }
            }
        }
        if !model.artists.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                RailHeader(title: "Artists")
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 16) {
                        ForEach(model.artists) { a in
                            NavigationLink { ArtistView(artist: a) } label: {
                                VStack(spacing: 6) {
                                    Artwork(url: a.artURL, size: 88, corner: 44)
                                    Text(a.name).font(.caption).lineLimit(1).frame(width: 88)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 18)
                }
            }
        }
        if !model.songs.isEmpty {
            section("Songs") {
                ForEach(Array(model.songs.enumerated()), id: \.offset) { i, r in
                    RemoteTrackRow(track: r) { player.play(model.songs.map { QueueItem($0) }, startAt: i, context: "Search: \(query)") }
                }
            }
        }
        if !model.albums.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                RailHeader(title: "Albums")
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(model.albums) { a in
                            NavigationLink { AlbumDetailView(album: a) } label: {
                                CoverTile(title: a.title, subtitle: [a.year, a.artist].compactMap { $0 }.joined(separator: " • "),
                                          artURL: a.artURL, lossless: a.lossless)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 18)
                }
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            content()
        }
        .padding(.horizontal, 18)
    }
}
