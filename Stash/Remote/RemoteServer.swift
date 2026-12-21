import Foundation
import Network
import SwiftData
import UIKit

/// Stash Remote: a small web server on the phone, so a browser on the same Wi-Fi can see
/// and control what's playing (like Spotify's "play on this device", in reverse).
///
/// - Off until you turn it on (Settings › Remote control).
/// - Every control request must carry the pairing code shown in Stash; the page itself has
///   no secrets in it. The code can be changed at any time, which unpairs every browser.
/// - Runs while Stash runs: always while music plays, and for a short while after pausing
///   with Stash in the background (then iOS suspends it).
@MainActor
final class RemoteServer: ObservableObject {
    static let shared = RemoteServer()
    static let port: UInt16 = 8790

    @Published private(set) var running = false
    @Published private(set) var address: String?
    @Published private(set) var problem: String?
    @Published private(set) var code: String

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "stash.remote")
    private var lastSearch: [RemoteTrack] = []

    private init() {
        if let saved = UserDefaults.standard.string(forKey: "remoteCode"), saved.count == 6 {
            code = saved
        } else {
            code = Self.newCode()
            UserDefaults.standard.set(code, forKey: "remoteCode")
        }
    }

    /// The link to open in the browser, pairing code included.
    var link: String? { address.map { "http://\($0):\(Self.port)/?k=\(code)" } }

    private static func newCode() -> String {
        let alphabet = Array("abcdefghjkmnpqrstuvwxyz23456789")
        return String((0..<6).map { _ in alphabet.randomElement()! })
    }

    func newPairingCode() {
        code = Self.newCode()
        UserDefaults.standard.set(code, forKey: "remoteCode")
    }

    // MARK: On / off

    func start() {
        guard listener == nil else { return }
        problem = nil
        address = Self.wifiAddress()
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let l = try NWListener(using: params, on: NWEndpoint.Port(rawValue: Self.port)!)
            l.stateUpdateHandler = { state in
                Task { @MainActor in
                    switch state {
                    case .ready: RemoteServer.shared.running = true
                    case .failed(let e):
                        RemoteServer.shared.problem = "Couldn't start: \(e.localizedDescription)"
                        RemoteServer.shared.stop()
                    case .cancelled: RemoteServer.shared.running = false
                    default: break
                    }
                }
            }
            l.newConnectionHandler = { [queue] conn in
                conn.start(queue: queue)
                HTTPConnection(conn).read()
            }
            l.start(queue: queue)
            listener = l
        } catch {
            problem = "Couldn't start: \(error.localizedDescription)"
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        running = false
    }

    /// Refresh the shown address (it changes when the phone joins another network).
    func refreshAddress() { address = Self.wifiAddress() }

    /// The phone's IPv4 address on Wi-Fi (en0), or any private LAN address.
    nonisolated static func wifiAddress() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var fallback: String?
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let iface = ptr.pointee
            guard let addr = iface.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: iface.ifa_name)
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let ip = String(cString: host)
            if name == "en0" { return ip }
            if fallback == nil, ip.hasPrefix("192.168.") || ip.hasPrefix("10.") || ip.hasPrefix("172.") { fallback = ip }
        }
        return fallback
    }

    // MARK: Requests

    struct Request: Sendable {
        let method: String
        let path: String
        let query: [String: String]
        let headers: [String: String]
        let body: Data
    }

    struct Response: Sendable {
        var status = 200
        var type = "application/json"
        var body = Data()

        static func json(_ object: Any, status: Int = 200) -> Response {
            Response(status: status, body: (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8))
        }
        static let ok = json(["ok": true])
    }

    func handle(_ req: Request) async -> Response {
        if req.method == "GET" && (req.path == "/" || req.path == "/index.html") {
            return Response(type: "text/html; charset=utf-8", body: Data(RemotePage.html.utf8))
        }
        if req.path == "/favicon.ico" { return Response(status: 204) }
        guard req.path.hasPrefix("/api/") else { return Response.json(["error": "not found"], status: 404) }
        // The pairing code, from the page's header.
        guard req.headers["x-stash-key"] == code else { return Response.json(["error": "pair"], status: 401) }

        let input = (try? JSONSerialization.jsonObject(with: req.body)) as? [String: Any] ?? [:]
        let player = PlayerEngine.shared
        switch (req.method, req.path) {
        case ("GET", "/api/state"):
            return .json(state())

        case ("POST", "/api/cmd"):
            switch input["action"] as? String ?? "" {
            case "toggle": player.togglePlay()
            case "play": player.resume()
            case "pause": player.pause()
            case "next": player.next()
            case "prev": player.previous()
            case "seek": if let t = input["value"] as? Double { player.seek(to: max(0, t)) }
            case "shuffle": player.shuffle.toggle()
            case "repeat": player.cycleRepeat()
            case "jump": if let i = input["value"] as? Int { player.jump(toUpNext: i) }
            case "remove": if let i = input["value"] as? Int { player.removeFromUpNext(at: i) }
            case "like":
                if let t = currentTrack() { await SyncEngine.shared.setLiked(t, t.likedAt == nil) }
            default: return .json(["error": "unknown action"], status: 400)
            }
            return .json(state())

        case ("GET", "/api/library"):
            // Everything Stash for Windows needs to show your library.
            return .json(library())

        case ("POST", "/api/play-tracks"):
            // Handoff from Stash for Windows: its queue, where it was, and how far in.
            let list = (input["tracks"] as? [[String: Any]]) ?? []
            let items = list.compactMap(Self.queueItem)
            guard !items.isEmpty else { return .json(["error": "empty"], status: 400) }
            let start = min(max(0, input["start"] as? Int ?? 0), items.count - 1)
            player.shuffle = false
            player.play(items, startAt: start, context: input["context"] as? String ?? "Stash for Windows")
            if let at = input["position"] as? Double, at > 1 {
                // Let the song load, then jump to where the computer was.
                Task {
                    try? await Task.sleep(for: .milliseconds(1500))
                    PlayerEngine.shared.seek(to: at)
                }
            }
            if input["paused"] as? Bool == true {
                Task {
                    try? await Task.sleep(for: .milliseconds(1700))
                    PlayerEngine.shared.pause()
                }
            }
            return .json(state())

        case ("POST", "/api/like"):
            // A like from Stash for Windows, for any song in the library.
            guard let key = input["key"] as? String,
                  let t = try? Storage.container.mainContext.fetch(FetchDescriptor<Track>(predicate: #Predicate { $0.key == key })).first
            else { return .json(["error": "not in library"], status: 404) }
            await SyncEngine.shared.setLiked(t, input["liked"] as? Bool ?? true)
            return .ok

        case ("GET", "/api/playlists"):
            return .json(playlists())

        case ("POST", "/api/play-playlist"):
            guard let key = input["key"] as? String, let p = playlist(key) else { return .json(["error": "no playlist"], status: 404) }
            let items = p.entries.sorted { $0.position < $1.position }.compactMap(\.track).filter { !$0.blocked }.map { QueueItem($0) }
            guard !items.isEmpty else { return .json(["error": "empty"], status: 400) }
            let shuffled = input["shuffle"] as? Bool ?? false
            let start = shuffled ? Int.random(in: 0..<items.count) : (input["index"] as? Int ?? 0)
            player.shuffle = shuffled
            player.play(items, startAt: min(max(0, start), items.count - 1), context: p.name)
            return .json(state())

        case ("GET", "/api/playlist"):
            guard let key = req.query["key"], let p = playlist(key) else { return .json(["error": "no playlist"], status: 404) }
            let tracks = p.entries.sorted { $0.position < $1.position }.compactMap(\.track).filter { !$0.blocked }
            return .json(["name": p.name, "tracks": tracks.map(trackJSON)])

        case ("GET", "/api/search"):
            let q = (req.query["q"] ?? "").trimmingCharacters(in: .whitespaces)
            guard !q.isEmpty else { return .json(["results": []]) }
            lastSearch = (try? await YTMusicClient.shared.searchSongs(q)) ?? []
            return .json(["results": lastSearch.enumerated().map { i, r in
                ["i": i, "title": r.title, "artist": r.artist, "album": r.album, "art": r.artURL ?? "", "duration": Double(r.durationMs) / 1000]
            }])

        case ("POST", "/api/play-search"):
            guard let i = input["i"] as? Int, lastSearch.indices.contains(i) else { return .json(["error": "gone"], status: 404) }
            let item = QueueItem(lastSearch[i])
            switch input["mode"] as? String {
            case "next": player.playNext(item)
            case "queue": player.addToQueue(item)
            default: player.play([item], context: "Search")
            }
            return .json(state())

        default:
            return .json(["error": "not found"], status: 404)
        }
    }

    // MARK: Data

    private func state() -> [String: Any] {
        let p = PlayerEngine.shared
        var out: [String: Any] = [
            "playing": p.isPlaying, "buffering": p.isBuffering,
            "position": p.position, "duration": p.duration,
            "shuffle": p.shuffle, "repeat": p.repeatMode.rawValue,
            "context": p.radioName ?? p.contextName,
            "device": UIDevice.current.name,
        ]
        if let c = p.current {
            var current = Self.itemJSON(c)
            current["liked"] = currentTrack()?.likedAt != nil
            current["quality"] = p.source?.qualityLine ?? ""
            out["current"] = current
        }
        out["upNext"] = p.upNext.prefix(100).map(Self.itemJSON)
        return out
    }

    /// A queue entry as the web page and Stash for Windows read it.
    private static func itemJSON(_ q: QueueItem) -> [String: Any] {
        var o: [String: Any] = ["key": q.key, "title": q.title, "artist": q.artist, "album": q.album,
                                "art": q.artURL ?? "", "durationMs": q.durationMs]
        if let y = q.youtubeId { o["youtubeId"] = y }
        return o
    }

    /// A song sent from Stash for Windows, as something the phone can play.
    private static func queueItem(_ o: [String: Any]) -> QueueItem? {
        guard let title = o["title"] as? String, !title.isEmpty else { return nil }
        var r = RemoteTrack(title: title, artist: o["artist"] as? String ?? "")
        r.album = o["album"] as? String ?? ""
        r.durationMs = o["durationMs"] as? Int ?? 0
        r.youtubeId = (o["youtubeId"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        r.artURL = (o["art"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        // A song from your library keeps its library identity (likes, downloads, history).
        if let key = o["key"] as? String, let t = try? Storage.container.mainContext.fetch(
            FetchDescriptor<Track>(predicate: #Predicate { $0.key == key })).first {
            return QueueItem(t)
        }
        return QueueItem(r)
    }

    private func library() -> [String: Any] {
        let context = Storage.container.mainContext
        let tracks = ((try? context.fetch(FetchDescriptor<Track>())) ?? []).filter { !$0.blocked }
        let playlists = (try? context.fetch(FetchDescriptor<Playlist>())) ?? []
        return [
            "device": UIDevice.current.name,
            "tracks": tracks.map { t -> [String: Any] in
                var o: [String: Any] = ["key": t.key, "title": t.title, "artist": t.artist, "album": t.album,
                                        "durationMs": t.durationMs, "art": t.artURL ?? "", "playCount": t.playCount,
                                        "added": t.dateAdded.timeIntervalSince1970]
                if let y = t.youtubeId { o["youtubeId"] = y }
                if let l = t.likedAt { o["likedAt"] = l.timeIntervalSince1970 }
                if let p = t.lastPlayed { o["lastPlayed"] = p.timeIntervalSince1970 }
                return o
            },
            "playlists": playlists.filter { !$0.entries.isEmpty }.map { p -> [String: Any] in
                ["key": p.key, "name": p.name, "kind": p.kind, "source": p.source, "art": p.artURL ?? "", "pinned": p.pinned,
                 "tracks": p.entries.sorted { $0.position < $1.position }.compactMap { $0.track?.key }]
            },
        ]
    }

    private func trackJSON(_ t: Track) -> [String: Any] {
        ["title": t.title, "artist": t.artist, "art": t.artURL ?? "", "duration": Double(t.durationMs) / 1000]
    }

    private func playlists() -> [[String: Any]] {
        let context = Storage.container.mainContext
        let all = (try? context.fetch(FetchDescriptor<Playlist>(sortBy: [SortDescriptor(\.name)]))) ?? []
        return all.filter { !$0.entries.isEmpty }
            .sorted { ($0.pinned ? 0 : 1, $0.name.lowercased()) < ($1.pinned ? 0 : 1, $1.name.lowercased()) }
            .map { ["key": $0.key, "name": $0.name, "count": $0.entries.count, "art": $0.artURL ?? "", "source": $0.source] }
    }

    private func playlist(_ key: String) -> Playlist? {
        try? Storage.container.mainContext.fetch(FetchDescriptor<Playlist>(predicate: #Predicate { $0.key == key })).first
    }

    private func currentTrack() -> Track? {
        guard let key = PlayerEngine.shared.current?.key else { return nil }
        return try? Storage.container.mainContext.fetch(FetchDescriptor<Track>(predicate: #Predicate { $0.key == key })).first
    }
}

/// One browser request: read it, answer it, close.
private final class HTTPConnection: @unchecked Sendable {
    private let conn: NWConnection
    private var buffer = Data()

    init(_ conn: NWConnection) { self.conn = conn }

    func read() {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [self] data, _, done, error in
            if let data { buffer.append(data) }
            if let req = parse() {
                Task { @MainActor in
                    let res = await RemoteServer.shared.handle(req)
                    self.send(res)
                }
            } else if done || error != nil || buffer.count > 1_000_000 {
                conn.cancel()
            } else {
                read()
            }
        }
    }

    private func parse() -> RemoteServer.Request? {
        guard let end = buffer.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let head = String(decoding: buffer[..<end.lowerBound], as: UTF8.self)
        var lines = head.components(separatedBy: "\r\n")
        let first = lines.removeFirst().split(separator: " ")
        guard first.count >= 2 else { return nil }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let length = Int(headers["content-length"] ?? "") ?? 0
        let bodyStart = end.upperBound
        guard buffer.count - bodyStart >= length else { return nil }
        let body = buffer[bodyStart..<(bodyStart + length)]
        let target = String(first[1])
        let comps = URLComponents(string: "http://phone" + target)
        var query: [String: String] = [:]
        comps?.queryItems?.forEach { query[$0.name] = $0.value ?? "" }
        return RemoteServer.Request(method: String(first[0]), path: comps?.path ?? target, query: query,
                                    headers: headers, body: Data(body))
    }

    private func send(_ res: RemoteServer.Response) {
        let reason = [200: "OK", 204: "No Content", 400: "Bad Request", 401: "Unauthorized", 404: "Not Found"][res.status] ?? "OK"
        var head = "HTTP/1.1 \(res.status) \(reason)\r\n"
        head += "Content-Type: \(res.type)\r\n"
        head += "Content-Length: \(res.body.count)\r\n"
        head += "Cache-Control: no-store\r\n"
        head += "Connection: close\r\n\r\n"
        var out = Data(head.utf8)
        out.append(res.body)
        conn.send(content: out, completion: .contentProcessed { [conn] _ in conn.cancel() })
    }
}
