import SwiftUI
import SwiftData

struct NowPlayingView: View {
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var accent: AccentStore
    @EnvironmentObject private var router: UIRouter
    @EnvironmentObject private var sync: SyncEngine
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var showLyrics = false
    @State private var showQueue = false
    @State private var showSleep = false
    @State private var showEQ = false
    @State private var showWrong = false
    @State private var fixing: QueueItem?
    @State private var lyrics: Lyrics?
    @State private var lyricsLoading = false
    @State private var translation: LyricsTranslation?
    @State private var translating = false
    @State private var translateError: String?
    @State private var fullLyrics = false
    @State private var fixLyrics = false
    @State private var albumTarget: RemoteAlbum?
    @State private var artistTarget: RemoteArtist?

    private var libraryTrack: Track? {
        guard let key = player.current?.key else { return nil }
        return try? context.fetch(FetchDescriptor<Track>(predicate: #Predicate { $0.key == key })).first
    }

    var body: some View {
        NavigationStack {
            Group {
                if let item = player.current {
                    content(item)
                } else {
                    Color.black.onAppear { dismiss() }
                }
            }
            .navigationDestination(item: $albumTarget) { AlbumDetailView(album: $0) }
            .navigationDestination(item: $artistTarget) { ArtistView(artist: $0) }
            .toolbar(.hidden, for: .navigationBar)
        }
        .sheet(isPresented: $showQueue) { QueueSheet() }
        .sheet(isPresented: $showSleep) { SleepTimerSheet() }
        .sheet(isPresented: $showEQ) { NavigationStack { EqualizerView() } }
        .sheet(item: $fixing) { BetterMatchSheet(item: $0) }
        .sheet(isPresented: $fixLyrics) {
            if let item = player.current {
                LyricsFixSheet(item: item, picked: lyrics?.picked == true) { Task { await loadLyrics(item) } }
            }
        }
        .modifier(WrongSongDialog(isPresented: $showWrong, item: player.current) { fixing = player.current })
    }

    @ViewBuilder
    private func content(_ item: QueueItem) -> some View {
        let fullBleed = settings.playerArtStyle == .fullBleed && !showLyrics
        ZStack(alignment: .top) {
            if fullBleed { FullArt(url: item.artURL) { withAnimation { showLyrics = true } } }

            VStack(spacing: 16) {
                topBar
                if showLyrics {
                    lyricsHeader(item)
                    LyricsTools(translating: translating, translation: translation, error: translateError,
                                picked: lyrics?.picked == true, onWrong: lyrics == nil && lyricsLoading ? nil : { fixLyrics = true }) { fullLyrics = true }
                    LyricsPane(lyrics: lyrics, loading: lyricsLoading, translation: translation) { fixLyrics = true }
                        .frame(maxHeight: .infinity)
                } else if fullBleed {
                    Spacer(minLength: 0)
                } else {
                    Spacer(minLength: 0)
                    Artwork(url: item.artURL, size: 340, corner: 14)
                        .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
                        .onTapGesture { withAnimation { showLyrics = true } }
                    Spacer(minLength: 0)
                }
                if !showLyrics { titleBlock(item) }
                progress
                controls
                if !showLyrics, let next = player.nextItem {
                    Button { showQueue = true } label: {
                        (Text("Up next").fontWeight(.semibold) + Text(" · \(next.title) — \(next.artist)"))
                            .font(.caption).foregroundStyle(Palette.secondary).lineLimit(1)
                    }
                    .buttonStyle(.plain)
                }
                if !showLyrics, settings.showLyrics {
                    LiveLyricsBar(lyrics: lyrics, live: settings.liveLyricsLine) { withAnimation { showLyrics = true } }
                }
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Behind everything, and sized by the screen: nothing in it can widen the layout.
        .background { AmbientBackground(artURL: item.artURL, dimmed: showLyrics) }
        .preferredColorScheme(.dark)
        .task(id: item.key) { await loadLyrics(item) }
        .task(id: "\(item.key)|\(settings.lyricsTranslate)|\(settings.lyricsRomanize)|\(settings.translateTo)|\(settings.geniusTranslations)|\(lyrics?.synced.count ?? -1)|\(lyrics?.plain?.count ?? -1)|\(lyrics?.picked == true)") {
            await loadTranslation()
        }
        .fullScreenCover(isPresented: $fullLyrics) {
            FullScreenLyrics(item: item, lyrics: lyrics, loading: lyricsLoading, translation: translation,
                             translating: translating, error: translateError) { Task { await loadLyrics(item) } }
        }
    }

    // MARK: Pieces

    private var topBar: some View {
        HStack(spacing: 6) {
            Button { dismiss() } label: { Image(systemName: "chevron.down") }
            Spacer()
            Button { if let c = player.current { router.radioSeeds = [c] } } label: { Image(systemName: "dot.radiowaves.left.and.right") }
            Button {
                withAnimation {
                    if showLyrics { showLyrics = false }
                    else {
                        settings.objectWillChange.send()
                        settings.playerArtStyle = settings.playerArtStyle == .card ? .fullBleed : .card
                    }
                }
            } label: {
                Image(systemName: settings.playerArtStyle == .card && !showLyrics
                      ? "arrow.up.left.and.arrow.down.right" : "arrow.down.right.and.arrow.up.left")
            }
            .accessibilityLabel(settings.playerArtStyle == .card ? "Full art" : "Cover card")
            Menu {
                Button { withAnimation { showLyrics.toggle() } } label: { Label(showLyrics ? "Hide lyrics" : "Show lyrics", systemImage: "quote.bubble") }
                if let item = player.current {
                    Button { goToAlbum(item) } label: { Label("Go to album", systemImage: "square.stack") }
                    Button { goToArtist(item) } label: { Label("Go to artist", systemImage: "person") }
                    Button { fixing = item } label: { Label("Find a better match", systemImage: "arrow.triangle.swap") }
                }
                if let t = libraryTrack {
                    Button { router.addToPlaylist = [t] } label: { Label("Add to playlist…", systemImage: "plus.circle") }
                }
                Button { showWrong = true } label: { Label("This song is wrong…", systemImage: "flag") }
                if settings.showLyrics {
                    Button { fixLyrics = true } label: { Label("Wrong lyrics…", systemImage: "text.badge.xmark") }
                }
                Button { showEQ = true } label: { Label("Equalizer", systemImage: "slider.vertical.3") }
            } label: { Image(systemName: "ellipsis").rotationEffect(.degrees(90)).frame(width: 24, height: 24) }
            Button { showQueue = true } label: { Image(systemName: "list.bullet") }
        }
        .font(.system(size: 18, weight: .medium))
        .foregroundStyle(.white)
        .buttonStyle(TopBarButtonStyle())
        .padding(.top, 6)
    }

    private func titleBlock(_ item: QueueItem) -> some View {
        let centered = settings.titleAlignment == .center
        return VStack(alignment: centered ? .center : .leading, spacing: 6) {
            HStack(spacing: 14) {
                if centered { titleButtons(item).hidden() }
                if centered { Spacer(minLength: 0) }
                Button { goToAlbum(item) } label: {
                    HStack(spacing: 6) {
                        Text(item.title).lookTitle(.title3.weight(.bold), size: 22).lineLimit(1)
                        Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Palette.secondary)
                    }
                }
                .buttonStyle(.plain)
                Spacer(minLength: 0)
                titleButtons(item)
            }
            .font(.system(size: 20))
            Text([item.artist, item.album].filter { !$0.isEmpty }.joined(separator: " • "))
                .font(.subheadline).foregroundStyle(Palette.secondary).lineLimit(1)
            qualityLine(item)
        }
        .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
    }

    @ViewBuilder
    private func titleButtons(_ item: QueueItem) -> some View {
        HStack(spacing: 14) {
            Button { showWrong = true } label: {
                Image(systemName: libraryTrack?.flaggedWrong == true ? "flag.fill" : "flag")
                    .font(.system(size: 17)).foregroundStyle(Palette.secondary)
            }
            switch settings.titleButton {
            case .sleepTimer:
                Button { showSleep = true } label: {
                    Image(systemName: player.sleepTimer.isOn ? "moon.fill" : "moon")
                        .foregroundStyle(player.sleepTimer.isOn ? accent.color : .white)
                }
            case .like:
                Button {
                    let t = libraryTrack ?? sync.upsertTrack(item.remote)
                    Task { await sync.setLiked(t, t.likedAt == nil) }
                } label: {
                    Image(systemName: libraryTrack?.likedAt != nil ? "heart.fill" : "heart")
                        .foregroundStyle(libraryTrack?.likedAt != nil ? accent.color : .white)
                }
            case .addToPlaylist, .none:
                EmptyView()
            }
            if settings.titleButton != .none {
                Button { router.addToPlaylist = [libraryTrack ?? sync.upsertTrack(item.remote)] } label: { Image(systemName: "plus.circle") }
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func qualityLine(_ item: QueueItem) -> some View {
        if let failed = player.failedItem, failed.key == item.key {
            HStack(spacing: 8) {
                Text(player.errorMessage ?? "Couldn't play this song.").font(.caption2).foregroundStyle(.orange).lineLimit(2)
                Button { fixing = item } label: {
                    Text("Fix match").font(.caption.weight(.semibold)).foregroundStyle(.black)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(accent.color, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        } else if let src = player.source {
            HStack(spacing: 5) {
                Image(systemName: src.origin == .local ? "arrow.down.circle.fill" : "antenna.radiowaves.left.and.right")
                    .foregroundStyle(accent.color)
                Text(src.origin == .local ? (item.localQuality ?? src.qualityLine) : src.qualityLine)
                if src.origin != .local { Text("· \(src.originLabel)") }
            }
            .font(.caption2).foregroundStyle(Palette.secondary)
        } else if let e = player.errorMessage {
            Text(e).font(.caption2).foregroundStyle(.orange).lineLimit(1)
        } else {
            Text("Finding the best copy…").font(.caption2).foregroundStyle(Palette.tertiary)
        }
    }

    private func lyricsHeader(_ item: QueueItem) -> some View {
        HStack(spacing: 12) {
            Artwork(url: item.artURL, size: 48, corner: 6)
                .onTapGesture { withAnimation { showLyrics = false } }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.headline).lineLimit(1)
                Text(item.artist).font(.caption).foregroundStyle(Palette.secondary).lineLimit(1)
            }
            Spacer()
            Button { showSleep = true } label: { Image(systemName: player.sleepTimer.isOn ? "moon.fill" : "moon") }
            Button { router.addToPlaylist = [libraryTrack ?? sync.upsertTrack(item.remote)] } label: { Image(systemName: "plus.circle") }
            Button { showEQ = true } label: { Image(systemName: "slider.vertical.3") }
        }
        .font(.system(size: 18))
        .buttonStyle(.plain)
    }

    private var progress: some View { ScrubBar() }

    private var controls: some View {
        HStack {
            // Off → Shuffle → Heavy Rotation (your most-played come up more) → off.
            Button {
                if !player.shuffle { player.shuffle = true }
                else if !player.heavyRotation {
                    player.heavyRotation = true
                    UIRouter.shared.showToast("Heavy Rotation: your most-played songs come up more")
                } else { player.shuffle = false }
            } label: {
                Image(systemName: "shuffle")
                    .foregroundStyle(player.heavyRotation ? Color.orange : player.shuffle ? accent.color : Palette.secondary)
                    .overlay(alignment: .topTrailing) {
                        if player.heavyRotation {
                            Image(systemName: "flame.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(.orange).offset(x: 7, y: -6)
                        }
                    }
            }
            .accessibilityLabel(player.heavyRotation ? "Heavy Rotation" : player.shuffle ? "Shuffle on" : "Shuffle off")
            Spacer()
            Button { player.previous() } label: { Image(systemName: "backward.end.fill").font(.title2) }
            Spacer()
            Button { player.togglePlay() } label: {
                ZStack {
                    Circle().fill(accent.color).frame(width: 66, height: 66)
                        .shadow(color: Water.on ? Water.cyan.opacity(0.55) : .clear, radius: 16)
                    if player.isBuffering && !player.isPlaying {
                        ProgressView().tint(.black)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.title2).foregroundStyle(.black)
                    }
                }
            }
            Spacer()
            Button { player.next() } label: { Image(systemName: "forward.end.fill").font(.title2) }
            Spacer()
            Button { player.cycleRepeat() } label: {
                Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                    .foregroundStyle(player.repeatMode == .off ? Palette.secondary : accent.color)
            }
        }
        .foregroundStyle(.white)
        .buttonStyle(.plain)
        .padding(.vertical, 4)
    }

    private func goToAlbum(_ item: QueueItem) {
        Task {
            if let hit = await UIRouter.findAlbum(title: item.title, artist: item.artist, album: item.album) {
                albumTarget = hit
            } else {
                router.showToast("Couldn't find this album")
            }
        }
    }

    private func goToArtist(_ item: QueueItem) {
        Task {
            if let hit = await UIRouter.findArtist(item.artist) {
                artistTarget = hit
            } else {
                router.showToast("Couldn't find this artist")
            }
        }
    }

    /// Translation and romanization, when either is switched on and the song has lyrics.
    @MainActor private func loadTranslation() async {
        guard settings.lyricsTranslate || settings.lyricsRomanize, let lyrics else { translation = nil; return }
        let lines = lyrics.synced.isEmpty ? (lyrics.plain ?? "").components(separatedBy: "\n") : lyrics.synced.map(\.text)
        guard lines.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { return }
        let target = settings.translateTo.isEmpty ? LyricsTranslator.defaultTarget : settings.translateTo
        translating = true
        translateError = nil
        let current = player.current
        do {
            translation = try await LyricsTranslator.shared.translateLyrics(
                lines, to: target, artist: current?.artist ?? "", title: current?.title ?? "", useGenius: settings.geniusTranslations)
        }
        catch { if !Task.isCancelled { translateError = "Couldn't translate right now" } }
        translating = false
    }

    @MainActor private func loadLyrics(_ item: QueueItem) async {
        translation = nil
        lyrics = nil
        guard settings.showLyrics else { return }
        lyricsLoading = true
        lyrics = await LyricsService.shared.lyrics(for: item, syncedOnly: settings.syncedLyricsOnly)
        lyricsLoading = false
    }
}

/// Android's live lyrics bar: the line being sung in the accent colour (live), a quiet
/// "View lyrics ♪" (plain lyrics, or live off), or nothing when there are no lyrics.
private struct LiveLyricsBar: View {
    @ObservedObject private var clock = PlaybackClock.shared
    let lyrics: Lyrics?
    let live: Bool
    var onTap: () -> Void
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var accent: AccentStore

    var body: some View {
        if let lyrics, !lyrics.isEmpty, !lyrics.instrumental {
            Button(action: onTap) {
                Group {
                    if live, !lyrics.synced.isEmpty {
                        let index = lyrics.activeIndex(at: clock.position + 0.2)
                        let line = index.map { lyrics.synced[$0].text } ?? ""
                        Text(line.isEmpty ? "♪  ♪  ♪" : line)
                            .font(.headline)
                            .foregroundStyle(accent.color)
                            .shadow(color: accent.color.opacity(0.5), radius: 9)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .id(index ?? -1)
                            .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity),
                                                    removal: .move(edge: .top).combined(with: .opacity)))
                            .animation(.easeInOut(duration: 0.25), value: index)
                    } else {
                        Text("View lyrics ♪").font(.subheadline.weight(.medium)).foregroundStyle(Palette.secondary)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .clipped()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open lyrics")
            .transition(.opacity)
        }
    }
}

/// Behind the player: the cover's colour, drifting softly ("Soft glow") or still ("Classic").
private struct AmbientBackground: View {
    let artURL: String?
    let dimmed: Bool
    @EnvironmentObject private var accent: AccentStore
    @EnvironmentObject private var settings: AppSettings
    @State private var drift = false

    private func glow(opacity: Double, size: CGFloat) -> some View {
        Circle()
            .fill(RadialGradient(colors: [accent.color.opacity(opacity), accent.color.opacity(opacity * 0.45), .clear],
                                 center: .center, startRadius: 0, endRadius: size / 2))
            .frame(width: size, height: size)
    }

    var body: some View {
        switch settings.look {
        case .deepWater: WaterBackdrop(strong: !dimmed).ignoresSafeArea()
        case .lineup: LineupBackdrop(strong: !dimmed).ignoresSafeArea()
        case .mixtape: MixtapeBackdrop(strong: true).ignoresSafeArea()
        case .liveWire: LiveWireBackdrop(strong: true).ignoresSafeArea()
        case .classic: classic
        }
    }

    private var classic: some View {
        // The glows sit in an overlay so their size never widens the screen's layout.
        Color.black.overlay {
            if settings.ambientStyle == .softGlow {
                // Soft-edged gradients instead of a live blur: the drift is then just a move,
                // not a 90-point blur redrawn every frame.
                ZStack {
                    glow(opacity: dimmed ? 0.18 : 0.38, size: 560)
                        .offset(x: drift ? -90 : 80, y: drift ? 260 : 360)
                    glow(opacity: dimmed ? 0.10 : 0.22, size: 460)
                        .offset(x: drift ? 120 : -60, y: drift ? 120 : 40)
                }
                .onAppear {
                    guard settings.motionOn else { return }
                    withAnimation(.easeInOut(duration: 14).repeatForever(autoreverses: true)) { drift = true }
                }
                .onChange(of: settings.motionOn) { _, on in
                    withAnimation(on ? .easeInOut(duration: 14).repeatForever(autoreverses: true) : .default) { drift = on }
                }
            } else {
                LinearGradient(colors: [accent.color.opacity(dimmed ? 0.12 : 0.35), .black], startPoint: .bottom, endPoint: .center)
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }
}

/// Full-bleed cover: zoomed, drifting (pan) and blended into the controls below.
private struct FullArt: View {
    let url: String?
    var onTap: () -> Void
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var accent: AccentStore
    @State private var panned = false

    var body: some View {
        let zoom = max(1, settings.fullArtZoom)
        // Every image sits in an overlay of a screen-sized shape, so a cover that's wider
        // than the screen (aspect fill) can never widen the layout and push things off the edges.
        ZStack(alignment: .top) {
            if settings.fullArtBlend == .blurred {
                Color.clear
                    .overlay { ArtworkFill(url: url) }
                    .blur(radius: 50).opacity(0.55)
                    .clipped()
            }
            Color.clear
                .frame(height: 600)
                .overlay {
                    ArtworkFill(url: url)
                        .scaleEffect(zoom * (settings.fullArtPan == .off ? 1 : 1.08))
                        .offset(x: settings.fullArtPan == .off ? 0 : (panned ? -14 : 14))
                }
                .clipped()
                // Melt into whatever is underneath (the glow, or the blurred cover) instead of
                // stopping at a hard edge.
                .mask(LinearGradient(stops: [.init(color: .black, location: 0),
                                             .init(color: .black, location: 0.5),
                                             .init(color: .black.opacity(0.6), location: 0.72),
                                             .init(color: .clear, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
                .contentShape(Rectangle())
                .onTapGesture(perform: onTap)
                .onAppear {
                    guard let period = settings.fullArtPan.period, settings.motionOn else { return }
                    withAnimation(.easeInOut(duration: period).repeatForever(autoreverses: true)) { panned = true }
                }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea(edges: .top)
    }
}

/// Lyrics: the sung line bright, the ones ahead dimmed and blurred, ♪ ♪ ♪ in the gaps.
private struct LyricsPane: View {
    @ObservedObject private var clock = PlaybackClock.shared
    let lyrics: Lyrics?
    let loading: Bool
    var translation: LyricsTranslation? = nil
    var size: CGFloat = 28
    var onFind: (() -> Void)? = nil
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var settings: AppSettings

    /// The romanization and translation under line `i`, when they're on and add something.
    @ViewBuilder
    private func extras(_ i: Int, _ text: String) -> some View {
        if settings.lyricsRomanize, let r = translation?.romanized[safe: i], !r.isEmpty, r.lowercased() != text.lowercased() {
            Text(r).font(.system(size: size * 0.6, weight: .semibold))
        }
        if settings.lyricsTranslate, let t = translation?.translated[safe: i], !t.isEmpty, t != text {
            Text(t).font(.system(size: size * 0.55, weight: .medium)).italic().opacity(0.8)
        }
    }

    var body: some View {
        if loading {
            ProgressView().frame(maxHeight: .infinity)
        } else if let lyrics, !lyrics.synced.isEmpty {
            let active = lyrics.activeIndex(at: clock.position + 0.2)
            let inIntro = active == nil
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        if inIntro { GapNotes().id(-1) }
                        ForEach(Array(lyrics.synced.enumerated()), id: \.offset) { i, line in
                            let distance = i - (active ?? -1)
                            Group {
                                if line.text.isEmpty {
                                    if i == active { GapNotes() } else { Text("♪").font(.title2.bold()) }
                                } else {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(line.text).font(.system(size: size, weight: .bold))
                                        extras(i, line.text)
                                    }
                                }
                            }
                            .foregroundStyle(i == active ? (settings.look.fillsCurrentRow ? (settings.look.accent ?? .white) : Color.white) : Color.white.opacity(distance < 0 ? 0.35 : 0.22))
                            .shadow(color: i == active && Water.on ? Water.cyan.opacity(0.8) : .clear, radius: 10)
                            .blur(radius: distance > 0 ? min(CGFloat(distance) * 0.8, 3) : 0)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(i)
                            .onTapGesture { player.seek(to: line.time) }
                        }
                    }
                    .padding(.vertical, 140)
                }
                .onChange(of: active) { _, idx in
                    withAnimation(.easeInOut(duration: 0.4)) { proxy.scrollTo(idx ?? -1, anchor: UnitPoint(x: 0, y: 0.35)) }
                }
            }
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.12),
                                         .init(color: .black, location: 0.85), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
        } else if let plain = lyrics?.plain, !plain.isEmpty {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(plain.components(separatedBy: "\n").enumerated()), id: \.offset) { i, line in
                        if line.trimmingCharacters(in: .whitespaces).isEmpty {
                            Color.clear.frame(height: 6)
                        } else {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(line).font(.system(size: size * 0.7, weight: .semibold))
                                extras(i, line)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else if lyrics?.instrumental == true {
            EmptyState(icon: "pianokeys", title: "Instrumental", message: "").frame(maxHeight: .infinity)
        } else {
            VStack(spacing: 14) {
                EmptyState(icon: lyrics?.hidden == true ? "eye.slash" : "quote.bubble", title: "No lyrics",
                           message: lyrics?.hidden == true ? "You turned lyrics off for this song." : "None of the lyrics sources have this song yet.")
                if let onFind {
                    Button(action: onFind) {
                        Text("Find lyrics").font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 18).padding(.vertical, 9)
                            .background(.white.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxHeight: .infinity)
        }
    }
}

/// Translate / Romanize / full screen, above the lyrics.
private struct LyricsTools: View {
    let translating: Bool
    let translation: LyricsTranslation?
    let error: String?
    var big = false
    var picked = false
    var onWrong: (() -> Void)? = nil
    var onFullScreen: (() -> Void)?
    @EnvironmentObject private var settings: AppSettings

    private var note: String {
        if translating { return "Translating…" }
        if let error { return error }
        if let t = translation {
            if settings.lyricsTranslate, t.alreadyInLanguage { return "Already in your language" }
            if settings.lyricsTranslate, t.translationFailed { return "Couldn't translate right now" }
            let by = [settings.lyricsTranslate ? t.translatedBy : "", settings.lyricsRomanize ? t.romanizedBy : ""]
                .filter { !$0.isEmpty }
            let credit = Array(NSOrderedSet(array: by)).compactMap { $0 as? String }.joined(separator: " + ")
            if !credit.isEmpty { return credit }
            if !t.source.isEmpty { return "From " + (Locale.current.localizedString(forLanguageCode: t.source) ?? t.source) }
        }
        return ""
    }

    var body: some View {
        HStack(spacing: 8) {
            chip("Translate", on: $settings.lyricsTranslate)
            chip("Romanize", on: $settings.lyricsRomanize)
            Text(note).font(.caption).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
            Spacer(minLength: 0)
            if let onWrong {
                // Wrong lyrics? Filled when the lyrics are ones you picked.
                Button(action: onWrong) {
                    Image(systemName: picked ? "flag.fill" : "flag").font(.system(size: 13, weight: .semibold))
                        .frame(width: 32, height: 32).background(.white.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Wrong lyrics")
            }
            if let onFullScreen {
                Button(action: onFullScreen) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 14, weight: .semibold))
                        .frame(width: 32, height: 32).background(.white.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .foregroundStyle(.white)
    }

    private func chip(_ title: String, on: Binding<Bool>) -> some View {
        Button { on.wrappedValue.toggle() } label: {
            Text(title).font(.system(size: big ? 15 : 13, weight: .semibold))
                .padding(.horizontal, big ? 16 : 12).padding(.vertical, big ? 8 : 6)
                .foregroundStyle(on.wrappedValue ? Color.black : Color.white)
                .background(on.wrappedValue ? Color.white : Color.white.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Lyrics on their own, big, over the cover: for singing along. The screen stays on.
private struct FullScreenLyrics: View {
    let item: QueueItem
    let lyrics: Lyrics?
    let loading: Bool
    let translation: LyricsTranslation?
    let translating: Bool
    let error: String?
    var onPicked: () -> Void = {}
    @State private var fixLyrics = false
    @EnvironmentObject private var player: PlayerEngine
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            Color.clear.ignoresSafeArea()
                .overlay { Artwork(url: item.artURL, size: 600, corner: 0).blur(radius: 60).opacity(0.55).scaleEffect(1.6) }
                .clipped()
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Artwork(url: item.artURL, size: 44, corner: 6)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(player.current?.title ?? item.title).font(.headline).lineLimit(1)
                        Text(player.current?.artist ?? item.artist).font(.caption).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                    }
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 16, weight: .bold))
                            .frame(width: 38, height: 38).background(.white.opacity(0.14), in: Circle())
                    }
                    .buttonStyle(.plain)
                }
                LyricsTools(translating: translating, translation: translation, error: error, big: true,
                            picked: lyrics?.picked == true, onWrong: loading ? nil : { fixLyrics = true })
                LyricsPane(lyrics: lyrics, loading: loading, translation: translation, size: 34) { fixLyrics = true }
                    .frame(maxHeight: .infinity)
                HStack(spacing: 36) {
                    Spacer()
                    Button { player.previous() } label: { Image(systemName: "backward.fill") }
                    Button { player.togglePlay() } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").foregroundStyle(.black)
                            .frame(width: 60, height: 60).background(.white, in: Circle())
                    }
                    Button { player.next() } label: { Image(systemName: "forward.fill") }
                    Spacer()
                }
                .font(.system(size: 24))
                .buttonStyle(.plain)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 22)
            .padding(.vertical, 10)
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $fixLyrics) {
            LyricsFixSheet(item: player.current ?? item, picked: lyrics?.picked == true, onDone: onPicked)
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

private struct GapNotes: View {
    @State private var phase = 0
    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<3) { i in
                Text("♪").font(.title2.bold()).opacity(phase == i ? 1 : 0.35)
            }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 450_000_000)
                phase = (phase + 1) % 3
            }
        }
    }
}

struct QueueSheet: View {
    @EnvironmentObject private var player: PlayerEngine
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let c = player.current {
                    Section("Now playing") {
                        HStack(spacing: 12) {
                            Artwork(url: c.artURL, size: 44)
                            VStack(alignment: .leading) {
                                Text(c.title).lineLimit(1)
                                Text(c.artist).font(.caption).foregroundStyle(Palette.secondary)
                            }
                        }
                    }
                }
                Section(player.radioName.map { "Up next · \($0)" } ?? "Up next") {
                    ForEach(Array(player.upNext.enumerated()), id: \.element.id) { i, item in
                        HStack(spacing: 12) {
                            Artwork(url: item.artURL, size: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title).lineLimit(1)
                                HStack(spacing: 4) {
                                    if item.isNew { NewTag() }
                                    Text(item.artist).font(.caption).foregroundStyle(Palette.secondary).lineLimit(1)
                                }
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { player.jump(toUpNext: i) }
                    }
                    .onDelete { offsets in offsets.sorted(by: >).forEach { player.removeFromUpNext(at: $0) } }
                    .onMove { player.moveUpNext(from: $0, to: $1) }
                }
            }
            .navigationTitle("Queue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .topBarLeading) { EditButton() }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct SleepTimerSheet: View {
    @EnvironmentObject private var player: PlayerEngine
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if player.sleepTimer.isOn {
                    Section { Button("Turn off (\(player.sleepTimer.label))", role: .destructive) { player.setSleepTimer(.off); dismiss() } }
                }
                Section("Stop playing after") {
                    ForEach([5, 15, 30, 45, 60, 90], id: \.self) { m in
                        Button("\(m) minutes") {
                            player.setSleepTimer(.minutes(m, ends: Date().addingTimeInterval(Double(m) * 60)))
                            dismiss()
                        }
                    }
                    Button("End of this song") { player.setSleepTimer(.endOfSong); dismiss() }
                }
            }
            .navigationTitle("Sleep timer")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium])
    }
}

/// Slider and times: the only part of Now Playing that redraws as the song plays.
private struct ScrubBar: View {
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var accent: AccentStore
    @ObservedObject private var clock = PlaybackClock.shared
    @State private var scrubbing: Double?

    var body: some View {
        VStack(spacing: 4) {
            Slider(value: Binding(get: { scrubbing ?? clock.position }, set: { scrubbing = $0 }),
                   in: 0...max(player.duration, 1),
                   onEditingChanged: { editing in
                       if !editing, let s = scrubbing { player.seek(to: s); scrubbing = nil }
                   })
                .tint(accent.color)
                // Deep Water: the played part glows.
                .shadow(color: Water.on ? Water.cyan.opacity(0.55) : .clear, radius: 6)
            HStack {
                Text((scrubbing ?? clock.position).clock)
                Spacer()
                Text("-" + max(0, player.duration - (scrubbing ?? clock.position)).clock)
            }
            .font(.caption.monospacedDigit()).foregroundStyle(Palette.secondary)
        }
    }
}

/// Top-bar icons: a full 40-point square you can hit, not just the glyph's thin lines.
private struct TopBarButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: 40, height: 40)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.5 : 1)
    }
}
