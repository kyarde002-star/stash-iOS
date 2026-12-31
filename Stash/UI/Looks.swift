import SwiftUI

/// Settings › Appearance › Look. Classic is the default; the others are always dark and keep one
/// fixed colour for buttons and highlights (album covers show as they are).
enum AppLook: String, CaseIterable, Identifiable {
    case classic, deepWater, lineup, mixtape, liveWire
    var id: String { rawValue }

    var label: String {
        switch self {
        case .classic: return "Classic"
        case .deepWater: return "Deep Water"
        case .lineup: return "Lineup"
        case .mixtape: return "Mixtape"
        case .liveWire: return "Live Wire"
        }
    }
    var about: String {
        switch self {
        case .classic: return "The original look: dark or light, with colours that can follow the song."
        case .deepWater: return "Deep blue with light from above. One blue glow for buttons and highlights."
        case .lineup: return "Black and hot pink, with a lineup height chart behind everything and tall capitals."
        case .mixtape: return "A city at night: glowing yellow lamps, a heart-rate line, mustard highlights."
        case .liveWire: return "Black, with barbed wire glowing molten orange underneath, embers, and molten highlights."
        }
    }

    /// The look in use, read without an AppSettings (for Palette and AccentStore).
    static var current: AppLook {
        if let raw = UserDefaults.standard.string(forKey: "look"), let look = AppLook(rawValue: raw) { return look }
        return initial
    }
    /// 0.9.1's first build kept Deep Water as an on/off switch; that still counts.
    static var initial: AppLook {
        (UserDefaults.standard.object(forKey: "deepWater") as? Bool) == true ? .deepWater : .classic
    }

    /// The one colour buttons and highlights use (nil: Classic, which can follow the song).
    var accent: Color? {
        switch self {
        case .classic: return nil
        case .deepWater: return Water.cyan
        case .lineup: return Lineup.pink
        case .mixtape: return Mixtape.gold
        case .liveWire: return LiveWire.molten
        }
    }
    /// Text on that colour.
    var ink: Color {
        switch self {
        case .lineup: return Color(red: 0.086, green: 0.031, blue: 0.067)
        case .mixtape: return Color(red: 0.078, green: 0.071, blue: 0.02)
        case .liveWire: return Color(red: 0.102, green: 0.027, blue: 0)
        default: return .black
        }
    }
    /// The song that's on is a solid bar in the look's colour (Lineup and Mixtape).
    var fillsCurrentRow: Bool { self == .lineup || self == .mixtape || self == .liveWire }
    /// Titles and small labels in the tall font.
    var tallType: Bool { self == .lineup }
    var tallLabels: Bool { self == .lineup || self == .mixtape || self == .liveWire }
}

enum Lineup {
    static let pink = Color(red: 1.0, green: 0.478, blue: 0.784)           // #ff7ac8
    static let ground = Color(red: 0.043, green: 0.043, blue: 0.047)       // #0b0b0c
    static let card = Color(red: 0.08, green: 0.08, blue: 0.086).opacity(0.9)
    static let cardRaised = Color(red: 0.12, green: 0.12, blue: 0.13)
    static let secondary = Color(red: 0.663, green: 0.663, blue: 0.69)
    static let sheet = Color(red: 0.09, green: 0.09, blue: 0.1)
}

enum Mixtape {
    static let gold = Color(red: 0.961, green: 0.773, blue: 0.094)         // #f5c518
    static let ground = Color(red: 0.047, green: 0.047, blue: 0.043)       // #0c0c0b
    static let card = Color(red: 0.07, green: 0.07, blue: 0.06).opacity(0.88)
    static let cardRaised = Color(red: 0.12, green: 0.12, blue: 0.1)
    static let secondary = Color(red: 0.69, green: 0.67, blue: 0.573)
    static let sheet = Color(red: 0.08, green: 0.08, blue: 0.065)
    static let olive = Color(red: 0.36, green: 0.353, blue: 0.133)         // #5c5a22
}

enum LiveWire {
    static let molten = Color(red: 1.0, green: 0.478, blue: 0.102)        // #ff7a1a
    static let glow = Color(red: 1.0, green: 0.353, blue: 0.078)          // #ff5a14
    static let ground = Color(red: 0.027, green: 0.024, blue: 0.02)       // #070605
    static let card = Color(red: 0.067, green: 0.051, blue: 0.047).opacity(0.88)
    static let cardRaised = Color(red: 0.125, green: 0.098, blue: 0.09)
    static let secondary = Color(red: 0.702, green: 0.647, blue: 0.608)   // #b3a59b
    static let sheet = Color(red: 0.09, green: 0.071, blue: 0.067)
}

/// Black with a molten glow rising from the bottom, and barbed wire with embers (a picture made
/// from the wire drawn on the design canvas, so it looks the same as Windows).
struct LiveWireBackdrop: View {
    var strong = false
    private static let wire: UIImage? = Bundle.main.path(forResource: "LiveWire", ofType: "png").flatMap(UIImage.init(contentsOfFile:))

    var body: some View {
        LiveWire.ground
            .overlay(alignment: .bottom) {
                RadialGradient(colors: [Color(red: 0.227, green: 0.071, blue: 0.024), Color(red: 0.11, green: 0.04, blue: 0.02), .clear],
                               center: .bottom, startRadius: 0, endRadius: strong ? 620 : 520)
                    .scaleEffect(x: 1.5, y: 1, anchor: .bottom)
            }
            .overlay {
                if let wire = Self.wire {
                    GeometryReader { g in
                        Image(uiImage: wire).resizable().scaledToFill()
                            .frame(width: g.size.width, height: g.size.height)
                            .opacity(strong ? 1 : 0.85)
                    }
                }
            }
            .clipped()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Tall font, bundled (Big Shoulders Display, SIL Open Font License).
enum TallFont {
    static func black(_ size: CGFloat) -> Font { .custom("BigShouldersDisplay-Black", size: size) }
    static func bold(_ size: CGFloat) -> Font { .custom("BigShouldersDisplay-Bold", size: size) }
}

extension View {
    /// A screen or song title in the look's style. `font` is the Classic one.
    func lookTitle(_ font: Font, size: CGFloat) -> some View { modifier(LookTitle(font: font, size: size)) }
    /// A small label (tab bar): capitals in the tall font for Lineup and Mixtape.
    func lookLabel(_ font: Font, size: CGFloat) -> some View { modifier(LookLabel(font: font, size: size)) }
}

private struct LookTitle: ViewModifier {
    let font: Font
    let size: CGFloat
    @EnvironmentObject private var settings: AppSettings

    @ViewBuilder
    func body(content: Content) -> some View {
        switch settings.look {
        case .lineup:
            // Raised white letters, like the ones on a lineup wall.
            content
                .font(TallFont.black(size * 1.3))
                .textCase(.uppercase)
                .foregroundStyle(Color(white: 0.97))
                .shadow(color: Color(white: 0.72), radius: 0, x: 1, y: 1)
                .shadow(color: Color(white: 0.6), radius: 0, x: 2, y: 2)
                .shadow(color: Color(white: 0.48), radius: 0, x: 3, y: 3)
                .shadow(color: .black.opacity(0.5), radius: 10, x: 4, y: 7)
        case .mixtape:
            content.font(font).foregroundStyle(Mixtape.gold).shadow(color: Mixtape.gold.opacity(0.4), radius: 12)
        case .liveWire:
            content.font(font).foregroundStyle(LiveWire.molten).shadow(color: LiveWire.glow.opacity(0.35), radius: 12)
        default:
            content.font(font)
        }
    }
}

private struct LookLabel: ViewModifier {
    let font: Font
    let size: CGFloat
    @EnvironmentObject private var settings: AppSettings

    @ViewBuilder
    func body(content: Content) -> some View {
        if settings.look.tallLabels {
            content.font(TallFont.bold(size + 1)).textCase(.uppercase).tracking(1)
        } else {
            content.font(font)
        }
    }
}

// MARK: Lineup backdrop

/// Black, a light from above, and a lineup height chart: a line every 3 inches, a heavier one every
/// 6 with its height at both edges. The lines stop at the last mark (0'6").
struct LineupBackdrop: View {
    var strong = false

    var body: some View {
        Lineup.ground
            .overlay(alignment: .top) {
                RadialGradient(colors: [Color(white: 0.18), Color(white: 0.09), .clear], center: .top, startRadius: 0, endRadius: strong ? 560 : 440)
                    .scaleEffect(x: 1.4, y: 1, anchor: .top)
                    .offset(y: strong ? 120 : 0)
            }
            .overlay {
                Canvas { ctx, size in
                    for i in 0...28 {
                        let y = 40 + CGFloat(i) * 24
                        if y > size.height { break }
                        let major = i % 2 == 0
                        ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: major ? 2 : 1)),
                                 with: .color(.white.opacity(major ? 0.07 : 0.032)))
                        if major {
                            let inches = 90 - (i / 2) * 6
                            let label = Text("\(inches / 12)'\(inches % 12)\"").font(TallFont.bold(11)).foregroundColor(.white.opacity(0.3))
                            ctx.draw(label, at: CGPoint(x: 6, y: y - 9), anchor: .leading)
                            ctx.draw(label, at: CGPoint(x: size.width - 6, y: y - 9), anchor: .trailing)
                        }
                    }
                }
            }
            .clipped()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

// MARK: Mixtape backdrop

/// A city at night: warm black with grain, an olive glow from below, a few street lamps at the
/// edges, and a heart-rate line along the bottom (just above the tab bar, or at the very bottom
/// of Now Playing).
struct MixtapeBackdrop: View {
    var strong = false

    var body: some View {
        Mixtape.ground
            .overlay(alignment: .bottom) {
                RadialGradient(colors: [Mixtape.olive, Color(red: 0.18, green: 0.18, blue: 0.09), .clear],
                               center: .bottom, startRadius: 0, endRadius: strong ? 640 : 520)
                    .scaleEffect(x: 1.5, y: 1, anchor: .bottom)
            }
            .overlay { grain }
            .overlay { lamps }
            .overlay(alignment: .bottom) {
                Heartbeat()
                    .frame(height: strong ? 34 : 30)
                    .padding(.bottom, strong ? 6 : 92)
                    .opacity(strong ? 0.8 : 0.6)
            }
            .clipped()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// Film grain, drawn once (fixed seed), not animated.
    private var grain: some View {
        Canvas { ctx, size in
            var r: UInt64 = 12345
            func rnd() -> CGFloat { r = r &* 6364136223846793005 &+ 1442695040888963407; return CGFloat((r >> 33) % 10_000) / 10_000 }
            for _ in 0..<1800 {
                let p = CGRect(x: rnd() * size.width, y: rnd() * size.height, width: 1.2, height: 1.2)
                ctx.fill(Path(p), with: .color(Color(red: 1, green: 1, blue: 0.85).opacity(0.05 + rnd() * 0.05)))
            }
        }
        .drawingGroup()
    }

    private var lamps: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let list: [(CGFloat, CGFloat, CGFloat)] = strong
                ? [(0.04, 0.35, 34), (0.93, 0.48, 22), (0.93, 0.19, 18), (0.93, 0.75, 14)]
                : [(0.93, 0.25, 20), (0.05, 0.45, 14), (0.95, 0.62, 12)]
            ForEach(Array(list.enumerated()), id: \.offset) { _, l in
                Circle()
                    .fill(RadialGradient(colors: [Color(red: 1, green: 0.886, blue: 0.478).opacity(0.95), Mixtape.gold.opacity(0.45), .clear],
                                         center: .center, startRadius: 0, endRadius: l.2 / 2))
                    .frame(width: l.2, height: l.2)
                    .position(x: w * l.0, y: h * l.1)
            }
        }
    }
}

/// A monitor trace: a flat line with beats of different heights at uneven gaps, and the odd double
/// beat. Same shape every time (fixed seed).
struct Heartbeat: View {
    var body: some View {
        GeometryReader { geo in
            let path = Self.trace(in: geo.size)
            ZStack {
                path.stroke(Mixtape.gold.opacity(0.28), style: StrokeStyle(lineWidth: 5, lineJoin: .round)).blur(radius: 4)
                path.stroke(Color(red: 1, green: 0.847, blue: 0.302).opacity(0.6), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            }
        }
    }

    static func trace(in size: CGSize) -> Path {
        var r: Int = 5
        func rnd() -> CGFloat { r = (r * 9301 + 49297) % 233280; return CGFloat(r) / 233280 }
        let h = size.height, mid = h * 0.62
        var x: CGFloat = 0
        var path = Path()
        path.move(to: CGPoint(x: 0, y: mid))
        while x < size.width {
            let b = 140 * (0.7 + rnd() * 0.7)
            let amp = 0.25 + pow(rnd(), 1.4) * 0.5, dip = 0.08 + rnd() * 0.18, t = 0.05 + rnd() * 0.12
            var steps: [(CGFloat, CGFloat)] = [(b * 0.30, 0), (b * 0.04, -h * 0.05 * (0.5 + rnd())), (b * 0.04, 0), (b * 0.05, 0), (b * 0.02, h * 0.07),
                                               (b * 0.025, -h * amp), (b * 0.03, h * dip), (b * 0.025, 0), (b * 0.08, 0), (b * 0.06, -h * t), (b * 0.06, 0)]
            if rnd() < 0.18 {
                steps += [(b * 0.05, 0), (b * 0.02, h * 0.05), (b * 0.02, -h * amp * 0.6), (b * 0.025, h * dip * 0.7), (b * 0.02, 0)]
            }
            steps.append((b * 0.21, 0))
            for (dx, dy) in steps {
                x += dx
                path.addLine(to: CGPoint(x: min(x, size.width), y: mid + dy))
            }
        }
        return path
    }
}
