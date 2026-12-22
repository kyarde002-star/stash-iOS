import Foundation

/// A translation of a song's lyrics, line by line, and its romanization (Japanese, Korean,
/// Chinese and other scripts in Latin letters) when it isn't already in Latin script.
struct LyricsTranslation: Sendable {
    var source: String
    var translated: [String]
    var romanized: [String]
    /// "Genius" or "Google Translate", for the note above the lyrics.
    var translatedBy = ""
    var romanizedBy = ""
    /// Every line came back unchanged: the lyrics really are in your language.
    var alreadyInLanguage = false
    /// Machine translation was tried and didn't answer.
    var translationFailed = false
}

/// Google Translate's public web endpoint, as Stash for Windows uses. Only the lyric lines
/// are sent; nothing about you or the song.
actor LyricsTranslator {
    static let shared = LyricsTranslator()
    private var cache: [String: LyricsTranslation] = [:]

    static var defaultTarget: String { Locale.current.language.languageCode?.identifier ?? "en" }

    /// Genius first (translations and romanizations people wrote), Google Translate for
    /// whatever Genius doesn't have.
    func translateLyrics(_ lines: [String], to target: String, artist: String, title: String, useGenius: Bool) async throws -> LyricsTranslation {
        let g = useGenius ? await Genius.shared.lookup(artist: artist, title: title, lines: lines, target: target) : nil
        var google: LyricsTranslation?
        var googleFailed = false
        if g?.translated == nil || g?.romanized == nil {
            do { google = try await translate(lines, to: target) } catch { if g == nil { throw error }; googleFailed = true }
        }
        var out = LyricsTranslation(source: google?.source ?? "",
                                    translated: g?.translated ?? google?.translated ?? [],
                                    romanized: g?.romanized ?? google?.romanized ?? [])
        out.translatedBy = g?.translated != nil ? "Genius" : (google?.translated.isEmpty == false ? "Google Translate" : "")
        out.romanizedBy = g?.romanized != nil ? "Genius" : (google?.romanized.isEmpty == false ? "Google Translate" : "")
        out.translationFailed = g?.translated == nil && googleFailed
        if g?.translated == nil, let google {
            let changed = zip(lines, google.translated).contains { orig, tr in
                !tr.isEmpty && tr.lowercased() != orig.lowercased()
            }
            out.alreadyInLanguage = !changed
        }
        return out
    }

    func translate(_ lines: [String], to target: String) async throws -> LyricsTranslation {
        let key = target + "\n" + lines.joined(separator: "\n")
        if let hit = cache[key] { return hit }
        // Whole lines, in chunks well under the endpoint's size limit.
        var chunks: [[String]] = [], current: [String] = [], size = 0
        for line in lines {
            if size + line.count > 1800, !current.isEmpty { chunks.append(current); current = []; size = 0 }
            current.append(line); size += line.count + 1
        }
        if !current.isEmpty { chunks.append(current) }

        var translated: [String] = [], romanized: [String] = [], source = ""
        for chunk in chunks {
            let r = try await one(chunk, target: target)
            if source.isEmpty { source = r.source }
            translated += Self.fit(r.translated, chunk.count)
            romanized += Self.fit(r.romanized, chunk.count)
        }
        let latin = try? Regex(#"^[\p{Script=Latin}\p{P}\p{N}\s]*$"#)
        let helpsToRomanize = romanized.indices.contains { i in
            !romanized[i].isEmpty && romanized[i].lowercased() != lines[i].lowercased()
                && (latin.map { lines[i].wholeMatch(of: $0) == nil } ?? true)
        }
        // Keep every line's translation even when the song as a whole looks like it's already in
        // your language: mixed songs (a few English lines) still need the rest translated.
        // Lines that come back unchanged are hidden on screen.
        let out = LyricsTranslation(source: source, translated: translated, romanized: helpsToRomanize ? romanized : [])
        cache[key] = out
        return out
    }

    private func one(_ lines: [String], target: String) async throws -> (source: String, translated: [String], romanized: [String]) {
        guard var comps = URLComponents(string: "https://translate.googleapis.com/translate_a/single") else { throw HTTPError.badResponse }
        comps.queryItems = [.init(name: "client", value: "gtx"), .init(name: "sl", value: "auto"), .init(name: "tl", value: target),
                            .init(name: "dj", value: "1"), .init(name: "ie", value: "UTF-8"), .init(name: "oe", value: "UTF-8"),
                            .init(name: "dt", value: "t"), .init(name: "dt", value: "rm")]
        guard let url = comps.url else { throw HTTPError.badResponse }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded;charset=UTF-8", forHTTPHeaderField: "Content-Type")
        // Only plain ASCII letters and digits go through unescaped: Japanese, Korean and other
        // scripts must be percent-encoded as UTF-8, or the translator misreads them.
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        let q = lines.joined(separator: "\n").addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        req.httpBody = Data("q=\(q)".utf8)
        req.timeoutInterval = 10
        let (data, resp) = try await HTTP.send(req)
        guard resp.statusCode == 200, let json = JSON.parse(data) else { throw HTTPError.status(resp.statusCode, "") }
        let sentences = (json.arr("sentences") ?? []).objects
        let translated = sentences.compactMap { $0.str("trans") }.joined().components(separatedBy: "\n")
        let roman = sentences.compactMap { $0.str("src_translit") }.joined()
        return (json.str("src") ?? "", translated, roman.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? [] : roman.components(separatedBy: "\n"))
    }

    /// Same number of lines as the original; blanks where the service merged or split lines.
    private static func fit(_ list: [String], _ n: Int) -> [String] {
        var out = Array(list.prefix(n)).map { $0.trimmingCharacters(in: .whitespaces) }
        while out.count < n { out.append("") }
        return out
    }
}

/// Translations and romanizations written by people on Genius (genius.com), lined up with the
/// timed lyrics. Genius has them for songs its community has translated.
actor Genius {
    static let shared = Genius()
    private static let ua = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_3 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Mobile/15E148 Safari/604.1"
    private var cache: [String: (translated: [String]?, romanized: [String]?)?] = [:]

    func lookup(artist: String, title: String, lines: [String], target: String) async -> (translated: [String]?, romanized: [String]?)? {
        let key = "\(artist)|\(title)|\(target)"
        if let hit = cache[key] { return hit }
        var out: (translated: [String]?, romanized: [String]?)?
        if let song = await findSong(artist: artist, title: title),
           let id = song.int("id"), let url = song.str("url"),
           let full = await json("https://genius.com/api/songs/\(id)")?.pathObj("response", "song") {
            let versions = (full.arr("translation_songs") ?? []).objects
            let lang = target.lowercased().components(separatedBy: "-").first ?? target
            let translation = versions.first { ($0.str("language") ?? "").lowercased() == lang && !($0.str("title") ?? "").lowercased().contains("romaniz") }
            let roman = versions.first { ($0.str("title") ?? "").lowercased().contains("romaniz") || ($0.str("language") ?? "").lowercased().contains("roman") }
            if translation != nil || roman != nil {
                let original = await pageLines(url)
                var tLines: [String] = [], rLines: [String] = []
                if let u = translation?.str("url") { tLines = await pageLines(u) }
                if let u = roman?.str("url") { rLines = await pageLines(u) }
                let t = translation == nil ? nil : Self.align(lines, original, tLines)
                let r = roman == nil ? nil : Self.align(lines, original, rLines)
                if t != nil || r != nil { out = (t, r) }
            }
        }
        cache[key] = .some(out)
        return out
    }

    private func json(_ url: String) async -> JSONObject? {
        guard let u = URL(string: url), let data = try? await HTTP.getOK(u, headers: ["User-Agent": Self.ua, "Accept": "application/json"]) else { return nil }
        return JSON.parse(data)
    }

    private func findSong(artist: String, title: String) async -> JSONObject? {
        let primary = artist.components(separatedBy: CharacterSet(charactersIn: ",&")).first?.components(separatedBy: " feat").first?
            .trimmingCharacters(in: .whitespaces) ?? artist
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        let q = "\(primary) \(title)".addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        guard let j = await json("https://genius.com/api/search/song?q=\(q)&per_page=10") else { return nil }
        let hits = (j.pathArr("response", "sections") ?? []).objects.flatMap { ($0.arr("hits") ?? []).objects }
            .compactMap { $0.obj("result") }
            .filter { r in
                let name = r.pathStr("primary_artist", "name") ?? ""
                return name.range(of: #"Genius .*(Translations?|Romanizations?)"#, options: .regularExpression) == nil
            }
        let scored = hits.map { r in (r, Self.overlap(r.str("title") ?? "", title) * 0.6 + Self.overlap(r.pathStr("primary_artist", "name") ?? "", primary) * 0.4) }
        guard let best = scored.max(by: { $0.1 < $1.1 }), best.1 >= 0.6 else { return nil }
        return best.0
    }

    /// The lyric lines on a Genius page, without [Verse 1]-style headers.
    private func pageLines(_ url: String) async -> [String] {
        guard let u = URL(string: url), let data = try? await HTTP.getOK(u, headers: ["User-Agent": Self.ua]) else { return [] }
        let html = String(decoding: data, as: UTF8.self) as NSString
        guard let open = try? NSRegularExpression(pattern: #"<div[^>]*data-lyrics-container="true"[^>]*>"#),
              let tag = try? NSRegularExpression(pattern: #"</?div\b[^>]*>"#) else { return [] }
        var parts: [String] = []
        for m in open.matches(in: html as String, range: NSRange(location: 0, length: html.length)) {
            let start = m.range.location + m.range.length
            var depth = 1, end = html.length
            for t in tag.matches(in: html as String, range: NSRange(location: start, length: html.length - start)) {
                depth += html.substring(with: t.range).hasPrefix("</") ? -1 : 1
                if depth == 0 { end = t.range.location; break }
            }
            parts.append(html.substring(with: NSRange(location: start, length: end - start)))
        }
        var text = parts.joined(separator: "\n")
        text = text.replacingOccurrences(of: #"<div[^>]*data-exclude-from-selection="true"[\s\S]*?</div>"#, with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        return Self.decode(text).components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !($0.hasPrefix("[") && $0.hasSuffix("]")) }
    }

    private static func decode(_ s: String) -> String {
        var out = s
        for (k, v) in [("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&nbsp;", " ")] {
            out = out.replacingOccurrences(of: k, with: v)
        }
        // Numeric entities: &#x27; and &#8217;
        if let re = try? NSRegularExpression(pattern: #"&#(x?)([0-9a-fA-F]+);"#) {
            let ns = out as NSString
            var result = ""
            var last = 0
            for m in re.matches(in: out, range: NSRange(location: 0, length: ns.length)) {
                result += ns.substring(with: NSRange(location: last, length: m.range.location - last))
                let hex = ns.substring(with: m.range(at: 1)) == "x"
                let num = UInt32(ns.substring(with: m.range(at: 2)), radix: hex ? 16 : 10)
                result += num.flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? ns.substring(with: m.range)
                last = m.range.location + m.range.length
            }
            result += ns.substring(from: last)
            out = result
        }
        return out.replacingOccurrences(of: "&amp;", with: "&")
    }

    private static func norm(_ s: String) -> [Character] {
        Array(s.precomposedStringWithCompatibilityMapping.lowercased().unicodeScalars
            .filter { !CharacterSet.whitespacesAndNewlines.contains($0) && !CharacterSet.punctuationCharacters.contains($0) && !CharacterSet.symbols.contains($0) }
            .map(Character.init))
    }

    private static func words(_ s: String) -> Set<String> {
        Set(s.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty })
    }

    private static func overlap(_ a: String, _ b: String) -> Double {
        let A = words(a), B = words(b)
        guard !A.isEmpty, !B.isEmpty else { return 0 }
        return Double(A.intersection(B).count) / Double(min(A.count, B.count))
    }

    private static func dice(_ a: [Character], _ b: [Character]) -> Double {
        if a == b { return 1 }
        guard a.count >= 2, b.count >= 2 else { return 0 }
        var grams: [String: Int] = [:]
        for i in 0..<(a.count - 1) { grams[String(a[i...i + 1]), default: 0] += 1 }
        var inter = 0
        for i in 0..<(b.count - 1) {
            let g = String(b[i...i + 1])
            if let n = grams[g], n > 0 { inter += 1; grams[g] = n - 1 }
        }
        return 2 * Double(inter) / Double(a.count - 1 + b.count - 1)
    }

    /// Each timed line matched to its Genius line in order (a repeated chorus maps to its own
    /// repeat), then the same line taken from the translation. Nil when too few lines match.
    static func align(_ lyricLines: [String], _ original: [String], _ translated: [String]) -> [String]? {
        guard !original.isEmpty, original.count == translated.count else { return nil }
        let O = original.map(norm)
        var out = Array(repeating: "", count: lyricLines.count)
        var pos = 0, hit = 0, counted = 0
        for (i, line) in lyricLines.enumerated() {
            let l = norm(line)
            guard !l.isEmpty else { continue }
            counted += 1
            var best = -1, bestScore = 0.55
            func search(_ range: Range<Int>) {
                for j in range {
                    let s = dice(l, O[j])
                    if s > bestScore { best = j; bestScore = s; if s == 1 { break } }
                }
            }
            search(pos..<min(O.count, pos + 12))
            if best < 0 { search(0..<O.count) }
            if best >= 0 { out[i] = translated[best]; pos = best + 1; hit += 1 }
        }
        return counted > 0 && Double(hit) / Double(counted) >= 0.5 ? out : nil
    }
}
