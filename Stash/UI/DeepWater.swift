import SwiftUI

/// Deep Water: a theme option (Settings › Appearance › Look). Near-black navy, light falling from the top like
/// sun through water, a few bubble rings, and one fixed cyan for buttons and highlights (album
/// covers show as they are; the colour doesn't follow them). Classic is the default.
/// Nothing here moves, so it costs no battery.
enum Water {
    static var on: Bool { AppLook.current == .deepWater }

    static let ground = Color(red: 0.008, green: 0.039, blue: 0.086)      // #020a16
    static let deep = Color(red: 0.024, green: 0.141, blue: 0.251)        // #062440
    static let surface = Color(red: 0.059, green: 0.302, blue: 0.478)     // #0f4d7a
    static let cyan = Color(red: 0.435, green: 0.827, blue: 1.0)          // #6fd3ff
    static let foam = Color(red: 0.659, green: 0.925, blue: 1.0)          // #a8ecff
    static let card = Color(red: 0.024, green: 0.118, blue: 0.22).opacity(0.72)
    static let cardRaised = Color(red: 0.039, green: 0.157, blue: 0.282).opacity(0.85)
    static let stroke = Color(red: 0.435, green: 0.827, blue: 1.0).opacity(0.14)
    static let sheet = Color(red: 0.027, green: 0.098, blue: 0.18)
    static let secondary = Color(red: 0.56, green: 0.72, blue: 0.82)
}

/// The water behind every screen. `strong` (Now Playing) lets more light in.
struct WaterBackdrop: View {
    var strong = false

    var body: some View {
        Water.ground
            .overlay(alignment: .top) {
                // Light from the surface.
                RadialGradient(colors: [Water.surface.opacity(strong ? 1 : 0.85), Water.deep.opacity(0.9), .clear],
                               center: .top, startRadius: 0, endRadius: strong ? 620 : 480)
                    .scaleEffect(x: 1.5, y: 1, anchor: .top)
            }
            .overlay(alignment: .top) { rays }
            .overlay { bubbles }
            .clipped()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// Still beams of light, angled from the top.
    private var rays: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let list: [(CGFloat, CGFloat, Double)] = [(0.20, 70, 12), (0.42, 110, -2), (0.64, 60, -14)]
            let height: CGFloat = strong ? 520 : 420
            ForEach(Array(list.enumerated()), id: \.offset) { _, r in
                LinearGradient(colors: [Color(red: 0.47, green: 0.82, blue: 1).opacity(strong ? 0.22 : 0.15), .clear],
                               startPoint: .top, endPoint: .bottom)
                    .frame(width: r.1, height: height)
                    .blur(radius: 9)
                    .rotationEffect(.degrees(r.2), anchor: .top)
                    .position(x: w * r.0 + r.1 / 2, y: height / 2 - 30)
            }
        }
    }

    /// A few rings, kept to the edges.
    private var bubbles: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let list: [(CGFloat, CGFloat, CGFloat)] = [(0.93, 0.15, 16), (0.89, 0.12, 8), (0.07, 0.55, 22), (0.12, 0.52, 10), (0.94, 0.80, 14)]
            ForEach(Array(list.enumerated()), id: \.offset) { _, b in
                Circle()
                    .strokeBorder(Water.foam.opacity(0.32), lineWidth: 1.5)
                    .frame(width: b.2, height: b.2)
                    .position(x: w * b.0, y: h * b.1)
            }
        }
    }
}

/// The screen background for the chosen look.
struct AppBackdrop: View {
    @EnvironmentObject private var settings: AppSettings
    var body: some View {
        switch settings.look {
        case .deepWater: WaterBackdrop()
        case .lineup: LineupBackdrop()
        case .mixtape: MixtapeBackdrop()
        case .liveWire: LiveWireBackdrop()
        case .classic: Palette.background(settings)
        }
    }
}
