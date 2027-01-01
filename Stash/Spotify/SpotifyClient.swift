import Foundation

/// Spotify library reads over the web player's Partner API (GraphQL persisted queries),
/// ported from `SpotifyApiClient.kt`. Read-only apart from the heart button.
actor SpotifyClient {
    static let shared = SpotifyClient()
    private let auth = SpotifyAuth.shared
    private var liveHashes: [String: String] = [:]

    // MARK: Library

    /// Every playlist in the library, folders walked.
    func userPlaylists() async throws -> [RemotePlaylist] {
        var out: [RemotePlaylist] = []
        var folders: [String?] = [nil]
        var seenFolders = Set<String>()
        let me = (try? await auth.accessToken().username) ?? ""
        while let folder = folders.popLast() {
            var offset = 0
            while true {
                var vars: JSONObject = [
                    "filters": ["Playlists"], "order": NSNull(), "textFilter": "",
                    "features": ["LIKED_SONGS", "YOUR_EPISODES"], "limit": 50, "offset": offset,
                ]
                if let folder { vars["folderUri"] = folder }
                let json = try await graphQL("libraryV3", vars, seed: SpotifyAuth.Config.hashLibraryV3)
                guard let items = json.pathArr("data", "me", "libraryV3", "items") else { break }
                for wrapper in items.objects {
                    guard let data = wrapper.pathObj("item", "data") else { continue }
                    let type = data.str("__typename")
                    let uri = data.str("uri") ?? ""
                    if type == "Folder" || uri.contains(":folder:") {
                        if seenFolders.insert(uri).inserted { folders.append(uri) }
                        continue
                    }
                    guard type == "Playlist", uri.hasPrefix("spotify:playlist:") else { continue }
                    let id = String(uri.dropFirst("spotify:playlist:".count))
                    let art = Self.largestSource((data.obj("images")?.arr("items")?.first as? JSONObject)?.arr("sources"))
                    let owner = data.pathObj("ownerV2", "data")
                    let ownerId = owner?.str("username") ?? owner?.str("id")
                        ?? (owner?.str("uri") ?? "").replacingOccurrences(of: "spotify:user:", with: "")
                    let collaborative = (data["collaborative"] as? Bool) == true
                    out.append(RemotePlaylist(
                        id: id, name: data.str("name") ?? "Untitled", artURL: art,
                        trackCount: data.obj("content")?.int("totalCount"),
                        kind: .custom, revision: data.str("revisionId"),
                        editable: (!me.isEmpty && ownerId == me) || collaborative
                    ))
                }
                if items.count < 50 { break }
                offset += 50
            }
        }
        var seen = Set<String>()
        return out.filter { seen.insert($0.id).inserted }
    }

    /// Spotify-made mixes from the home feed (Daily Mix N, Discover Weekly, Release Radar ...).
    func homeMixes() async throws -> [RemotePlaylist] {
        let vars: JSONObject = [
            "homeEndUserIntegration": "INTEGRATION_WEB_PLAYER",
            "timeZone": TimeZone.current.identifier, "sp_t": "", "facet": NSNull(),
            "sectionItemsLimit": 40, "includeEpisodeContentRatingsV2": false,
        ]
        let json = try await graphQL("home", vars, seed: SpotifyAuth.Config.hashHome)
        var out: [RemotePlaylist] = []
        for section in json.pathArr("data", "home", "sectionContainer", "sections", "items")?.objects ?? [] {
            for item in section.pathArr("sectionItems", "items")?.objects ?? [] {
                guard let data = item.pathObj("content", "data"), data.str("__typename") == "Playlist",
                      let name = data.str("name"), let uri = data.str("uri") else { continue }
                let owner = data.pathObj("ownerV2", "data")
                guard let ownerId = owner?.str("username") ?? owner?.str("id")
                        ?? owner?.str("uri")?.replacingOccurrences(of: "spotify:user:", with: "") else { continue }
                let id = uri.replacingOccurrences(of: "spotify:playlist:", with: "")
                guard Self.isSpotifyMix(name: name, ownerId: ownerId, playlistId: id) else { continue }
                out.append(RemotePlaylist(
                    id: id, name: name,
                    artURL: Self.largestSource((data.obj("images")?.arr("items")?.first as? JSONObject)?.arr("sources")),
                    trackCount: data.obj("content")?.int("totalCount"), kind: .dailyMix
                ))
            }
        }
        var seen = Set<String>()
        return out.filter { seen.insert($0.id).inserted }
    }

    static func isSpotifyMix(name: String, ownerId: String, playlistId: String) -> Bool {
        let lower = name.lowercased()
        if lower.range(of: #"^daily mix \d+$"#, options: .regularExpression) != nil { return true }
        let named: Set<String> = ["discover weekly", "release radar", "on repeat", "repeat rewind",
                                  "time capsule", "daylist", "your top songs", "liked songs mix"]
        if named.contains(lower) { return true }
        if playlistId.hasPrefix("37i9dQZF1D") { return false }   // editorial, not made for you
        return ownerId == "spotify"
    }

    /// Liked Songs, every page.
    func likedSongs() async throws -> [RemoteTrack] {
        var out: [RemoteTrack] = []
        var offset = 0
        while true {
            let json = try await graphQL("fetchLibraryTracks", ["offset": offset, "limit": 50],
                                         seed: SpotifyAuth.Config.hashFetchLibraryTracks)
            let container = json.pathObj("data", "me", "library", "tracks") ?? json.pathObj("data", "me", "libraryTracks")
            guard let items = container?.arr("items") else {
                if offset == 0 { throw SpotifyError.requestFailed("Spotify sent liked songs in a shape Stash can't read.") }
                break
            }
            for w in items.objects {
                let data = w.pathObj("track", "data") ?? w.pathObj("item", "data") ?? w.pathObj("itemV2", "data")
                let uri = data?.str("uri") ?? w.obj("track")?.str("_uri")
                if let data, let uri, let t = Self.track(from: data, uri: uri) { out.append(t) }
            }
            if items.count < 50 { break }
            offset += 50
        }
        return out
    }

    /// A playlist's songs. Pages end on the RAW item count (a filtered local file or episode
    /// must not end the walk early — the Android app's 99-track bug).
    func playlistTracks(_ playlistId: String) async throws -> [RemoteTrack] {
        var out: [RemoteTrack] = []
        var offset = 0
        let pageSize = 100
        while true {
            let vars: JSONObject = ["uri": "spotify:playlist:\(playlistId)", "offset": offset,
                                    "limit": pageSize, "enableWatchFeedEntrypoint": false]
            let json = try await graphQL("fetchPlaylist", vars, seed: SpotifyAuth.Config.hashFetchPlaylist)
            guard let items = json.pathArr("data", "playlistV2", "content", "items") else {
                if offset == 0, json.pathObj("data", "playlistV2", "content")?.int("totalCount") == 0 { return [] }
                if offset == 0 { throw SpotifyError.requestFailed("Couldn't read playlist \(playlistId).") }
                break
            }
            for w in items.objects {
                guard let data = w.pathObj("itemV2", "data"), let uri = data.str("uri") else { continue }
                if let t = Self.track(from: data, uri: uri) { out.append(t) }
            }
            if items.count < pageSize { break }
            offset += pageSize
        }
        return out
    }

    func search(_ query: String, limit: Int = 20) async throws -> [RemoteTrack] {
        let vars: JSONObject = ["searchTerm": query, "offset": 0, "limit": limit, "numberOfTopResults": 5,
                                "includeAudiobooks": false, "includePreReleases": false]
        let json = try await graphQL("searchDesktop", vars, seed: SpotifyAuth.Config.hashSearchDesktop)
        let items = json.pathArr("data", "searchV2", "tracksV2", "items") ?? json.pathArr("data", "search", "tracks", "items") ?? []
        return items.objects.compactMap { w in
            let data = w.obj("track") ?? w.pathObj("item", "data") ?? w.obj("data")
            guard let data, let uri = data.str("uri") else { return nil }
            return Self.track(from: data, uri: uri)
        }
    }

    // MARK: Albums

    /// Albums saved in the library (libraryV3 with the "Albums" filter). Pre-releases skipped.
    func savedAlbums() async throws -> [RemoteAlbum] {
        var out: [RemoteAlbum] = []
        var offset = 0
        while true {
            let vars: JSONObject = [
                "filters": ["Albums"], "order": NSNull(), "textFilter": "",
                "features": ["LIKED_SONGS", "YOUR_EPISODES"], "limit": 50, "offset": offset,
            ]
            let json = try await graphQL("libraryV3", vars, seed: SpotifyAuth.Config.hashLibraryV3)
            guard let items = json.pathArr("data", "me", "libraryV3", "items") else { break }
            for w in items.objects {
                guard let data = w.pathObj("item", "data"), data.str("__typename") == "Album",
                      let uri = data.str("uri"), uri.hasPrefix("spotify:album:"),
                      let name = data.str("name") else { continue }
                if let end = data.pathStr("preReleaseEndDateTime", "isoString"),
                   let date = ISO8601DateFormatter().date(from: end), date > Date() { continue }
                let artists = (data.pathArr("artists", "items") ?? []).objects.compactMap { $0.pathStr("profile", "name") }
                out.append(RemoteAlbum(
                    source: .spotify, albumId: String(uri.dropFirst("spotify:album:".count)), title: name,
                    artist: artists.joined(separator: ", "),
                    artURL: Self.largestSource(data.pathArr("coverArt", "sources")),
                    releaseDate: data.pathStr("date", "isoString")
                ))
            }
            if items.count < 50 { break }
            offset += 50
        }
        return out
    }

    func albumTracks(_ albumId: String) async throws -> (RemoteAlbum, [RemoteTrack]) {
        var tracks: [RemoteTrack] = []
        var offset = 0
        var album = RemoteAlbum(source: .spotify, albumId: albumId, title: "", artist: "")
        while true {
            let vars: JSONObject = ["uri": "spotify:album:\(albumId)", "locale": "", "offset": offset, "limit": 50]
            let json = try await graphQL("getAlbum", vars, seed: SpotifyAuth.Config.hashGetAlbum)
            guard let union = json.pathObj("data", "albumUnion"), let items = union.pathArr("tracksV2", "items") else { break }
            if offset == 0 {
                let artists = (union.pathArr("artists", "items") ?? []).objects.compactMap { $0.pathStr("profile", "name") }
                album = RemoteAlbum(source: .spotify, albumId: albumId, title: union.str("name") ?? "",
                                    artist: artists.joined(separator: ", "),
                                    artURL: Self.largestSource(union.pathArr("coverArt", "sources")),
                                    releaseDate: union.pathStr("date", "isoString"),
                                    trackCount: union.pathObj("tracksV2")?.int("totalCount"))
            }
            for w in items.objects {
                guard let t = w.obj("track"), let uri = t.str("uri"), uri.hasPrefix("spotify:track:") else { continue }
                let artists = (t.pathArr("artists", "items") ?? []).objects.compactMap { $0.pathStr("profile", "name") }
                tracks.append(RemoteTrack(
                    title: t.str("name") ?? "", artist: artists.joined(separator: ", "), album: album.title,
                    durationMs: t.pathObj("duration")?.int("totalMilliseconds") ?? 0, spotifyUri: uri,
                    explicit: t.pathStr("contentRating", "label").map { $0 == "EXPLICIT" }, artURL: album.artURL
                ))
            }
            if items.count < 50 { break }
            offset += 50
        }
        return (album, tracks)
    }

    // MARK: Heart button

    func setLiked(_ uri: String, liked: Bool) async throws {
        let op = liked ? "addToLibrary" : "removeFromLibrary"
        var hash = liveHashes["libraryMutation"] ?? SpotifyAuth.Config.hashLibraryMutation
        for attempt in 0..<2 {
            let s = try await auth.accessToken()
            let body: JSONObject = [
                "operationName": op,
                "variables": ["libraryItemUris": [uri]],
                "extensions": ["persistedQuery": ["version": 1, "sha256Hash": hash]],
            ]
            let (data, resp) = try await HTTP.postJSON(SpotifyAuth.Config.graphQLEndpoint, body: body,
                                                       headers: try await headers(token: s.accessToken))
            let text = String(decoding: data, as: UTF8.self)
            if resp.statusCode == 200, !text.contains("PersistedQueryNotFound") { return }
            if attempt == 0, let fresh = await auth.freshHash(for: op, stale: hash) {
                hash = fresh
                liveHashes["libraryMutation"] = fresh
                continue
            }
            throw SpotifyError.requestFailed("Spotify didn't save the change (HTTP \(resp.statusCode)).")
        }
    }

    // MARK: Editing your playlists
    // Changes go to Spotify itself, so every Stash app (and Spotify) gets them at its next sync.
    // Spotify's public Web API first; if it turns the web player's sign-in away, the same
    // GraphQL mutations the web player sends.

    private func api(_ method: String, _ path: String, body: Any? = nil) async throws -> (Int, Any?) {
        for attempt in 0..<2 {
            let s = try await auth.accessToken(forceRefresh: attempt > 0)
            var req = URLRequest(url: URL(string: "https://api.spotify.com/v1" + path)!)
            req.httpMethod = method
            req.setValue("Bearer \(s.accessToken)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue(HTTP.desktopUA, forHTTPHeaderField: "User-Agent")
            if let body {
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.httpBody = try JSONSerialization.data(withJSONObject: body)
            }
            let (data, resp) = try await HTTP.send(req)
            if resp.statusCode == 401, attempt == 0 { continue }
            return (resp.statusCode, try? JSONSerialization.jsonObject(with: data))
        }
        return (401, nil)
    }

    private func mutate(_ op: String, _ variables: JSONObject) async throws {
        var found = liveHashes[op]
        if found == nil { found = await auth.freshHash(for: op, stale: "") }
        guard let hash = found else {
            throw SpotifyError.requestFailed("Spotify's web player doesn't offer that change right now.")
        }
        liveHashes[op] = hash
        let s = try await auth.accessToken()
        let body: JSONObject = ["operationName": op, "variables": variables,
                                "extensions": ["persistedQuery": ["version": 1, "sha256Hash": hash]]]
        let (data, resp) = try await HTTP.postJSON(SpotifyAuth.Config.graphQLEndpoint, body: body, headers: try await headers(token: s.accessToken))
        let text = String(decoding: data, as: UTF8.self)
        if resp.statusCode != 200 || text.contains("PersistedQueryNotFound") || text.range(of: #""errors"\s*:\s*\[\s*\{"#, options: .regularExpression) != nil {
            throw SpotifyError.requestFailed("Spotify didn't save that (HTTP \(resp.statusCode)).")
        }
    }

    private func notYours(_ status: Int, _ json: Any?) -> Bool {
        guard status == 403, let json, let data = try? JSONSerialization.data(withJSONObject: json) else { return false }
        return String(decoding: data, as: UTF8.self).range(of: "owner|permission|not allowed", options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Adds songs (Spotify track URIs) to the end of one of your playlists.
    func addToPlaylist(_ playlistId: String, uris: [String]) async throws {
        let (status, json) = try await api("POST", "/playlists/\(playlistId)/tracks", body: ["uris": uris])
        if (200..<300).contains(status) { return }
        if notYours(status, json) { throw SpotifyError.requestFailed("That playlist isn't yours to edit.") }
        try await mutate("addToPlaylist", ["playlistItemUris": uris, "playlistUri": "spotify:playlist:\(playlistId)",
                                           "newPosition": ["moveType": "BOTTOM_OF_PLAYLIST", "fromUid": NSNull()]])
    }

    /// Takes songs (Spotify track URIs) out of one of your playlists (every copy of each).
    func removeFromPlaylist(_ playlistId: String, uris: [String]) async throws {
        let (status, json) = try await api("DELETE", "/playlists/\(playlistId)/tracks", body: ["tracks": uris.map { ["uri": $0] }])
        if (200..<300).contains(status) { return }
        if notYours(status, json) { throw SpotifyError.requestFailed("That playlist isn't yours to edit.") }
        // The web player removes by each entry's uid, so read the playlist to find them.
        var uids: [String] = []
        var offset = 0
        while true {
            let page = try await graphQL("fetchPlaylist", ["uri": "spotify:playlist:\(playlistId)", "offset": offset, "limit": 100,
                                                           "enableWatchFeedEntrypoint": false], seed: SpotifyAuth.Config.hashFetchPlaylist)
            let items = page.pathArr("data", "playlistV2", "content", "items")?.objects ?? []
            for w in items { if let uri = w.pathStr("itemV2", "data", "uri"), uris.contains(uri), let uid = w.str("uid") { uids.append(uid) } }
            if items.count < 100 { break }
            offset += 100
        }
        if uids.isEmpty { return }
        try await mutate("removeFromPlaylist", ["playlistUri": "spotify:playlist:\(playlistId)", "uids": uids])
    }

    /// The Spotify copy of a song that came from YouTube Music, or nil when nothing is
    /// confidently the same recording (title and artist words, then the length).
    func findTrack(title: String, artist: String, durationMs: Int) async throws -> RemoteTrack? {
        let primary = artist.components(separatedBy: CharacterSet(charactersIn: ",&")).first?.trimmingCharacters(in: .whitespaces) ?? artist
        let q = "\(title) \(primary)".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        var candidates: [RemoteTrack] = []
        let (status, json) = try await api("GET", "/search?type=track&limit=10&q=\(q)")
        if status == 200, let items = ((json as? JSONObject)?["tracks"] as? JSONObject)?["items"] as? JSONArray {
            for x in items.objects {
                guard let uri = x.str("uri") else { continue }
                let artists = (x["artists"] as? JSONArray)?.objects.compactMap { $0.str("name") }.joined(separator: ", ") ?? ""
                let album = x["album"] as? JSONObject
                let art = (album?["images"] as? JSONArray)?.objects.first?.str("url")
                candidates.append(RemoteTrack(title: x.str("name") ?? "", artist: artists, album: album?.str("name") ?? "",
                                              durationMs: x.int("duration_ms") ?? 0, spotifyUri: uri, artURL: art))
            }
        } else {
            candidates = (try? await search("\(title) \(primary)", limit: 10)) ?? []
        }
        let scored = candidates.map { ($0, YTMusicClient.score($0, kind: .song, artist: artist, title: title, durationMs: durationMs, explicit: nil).score) }
        guard let best = scored.max(by: { $0.1 < $1.1 }), best.1 >= 0.75 else { return nil }
        return best.0
    }

    // MARK: GraphQL plumbing

    private func headers(token: String) async throws -> [String: String] {
        [
            "Authorization": "Bearer \(token)",
            "Client-Token": try await auth.clientTokenValue(),
            "Accept": "application/json",
            "App-Platform": "WebPlayer",
            "Spotify-App-Version": await auth.webClientVersion(),
            "Origin": "https://open.spotify.com",
            "Referer": "https://open.spotify.com/",
            "User-Agent": HTTP.desktopUA,
        ]
    }

    private func graphQL(_ operation: String, _ variables: JSONObject, seed: String, retried: Bool = false) async throws -> JSONObject {
        let hash = liveHashes[operation] ?? seed
        let s = try await auth.accessToken()
        let url = SpotifyAuth.Config.graphQLEndpoint.appending(query: [
            "operationName": operation,
            "variables": JSON.string(variables),
            "extensions": JSON.string(["persistedQuery": ["version": 1, "sha256Hash": hash]]),
        ])
        var (data, resp) = try await HTTP.get(url, headers: try await headers(token: s.accessToken))
        if resp.statusCode == 401, !retried {
            _ = try await auth.accessToken(forceRefresh: true)
            await auth.resetClientToken()
            return try await graphQL(operation, variables, seed: seed, retried: true)
        }
        if resp.statusCode == 429 {
            let wait = Double(resp.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 5
            if wait <= 30, !retried {
                try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                (data, resp) = try await HTTP.get(url, headers: try await headers(token: s.accessToken))
            }
        }
        let text = String(decoding: data, as: UTF8.self)
        if text.contains("PersistedQueryNotFound"), !retried,
           let fresh = await auth.freshHash(for: operation, stale: hash) {
            liveHashes[operation] = fresh
            return try await graphQL(operation, variables, seed: seed, retried: true)
        }
        guard resp.statusCode == 200, let json = JSON.parse(data) else {
            throw SpotifyError.requestFailed("Spotify \(operation) failed (HTTP \(resp.statusCode)).")
        }
        return json
    }

    // MARK: Parsing

    static func track(from data: JSONObject, uri: String) -> RemoteTrack? {
        if let type = data.str("__typename"), type != "Track", type != "TrackResponseWrapper" { return nil }
        guard uri.hasPrefix("spotify:track:") else { return nil }
        let duration = data.pathObj("trackDuration")?.int("totalMilliseconds")
            ?? data.pathObj("duration")?.int("totalMilliseconds") ?? 0
        let artists = (data.pathArr("artists", "items") ?? []).objects
            .compactMap { $0.pathStr("profile", "name") }
        let album = data.obj("albumOfTrack") ?? data.obj("album")
        return RemoteTrack(
            title: data.str("name") ?? "Unknown",
            artist: artists.joined(separator: ", "),
            album: album?.str("name") ?? "",
            durationMs: duration,
            spotifyUri: uri,
            explicit: data.pathStr("contentRating", "label").map { $0 == "EXPLICIT" },
            artURL: largestSource(album?.pathArr("coverArt", "sources"))
        )
    }

    static func largestSource(_ sources: JSONArray?) -> String? {
        (sources ?? []).objects
            .compactMap { s -> (String, Int)? in
                guard let url = s.str("url"), url.hasPrefix("https://") else { return nil }
                return (url, s.int("width") ?? 0)
            }
            .max { $0.1 < $1.1 }?.0
    }
}
