import SwiftUI

/// Shared look for the iPhone and Mac apps, in Apple's Liquid Glass language:
/// a deep, softly lit backdrop with glass surfaces floating over it.
/// On systems before iOS 26 / macOS 26 the glass falls back to the system materials.
enum Theme {
    static let ink = Color(red: 0.03, green: 0.035, blue: 0.07)
    static let accent = Color.blue
    static let secondary = Color.indigo
    static let laser = Color.red
    static let green = Color.green
    static let amber = Color.orange
}

/// Dark backdrop with slowly drifting color, so the glass above it has something to refract.
struct AuroraBackground: View {
    var first: Color = .indigo
    var second: Color = .blue
    @State private var drift = false

    var body: some View {
        GeometryReader { geo in
            let size = max(geo.size.width, geo.size.height)
            ZStack {
                Theme.ink
                RadialGradient(colors: [first.opacity(0.55), first.opacity(0.16), .clear],
                               center: .center, startRadius: 0, endRadius: size * 0.55)
                    .frame(width: size * 1.1, height: size * 1.1)
                    .offset(x: geo.size.width * (drift ? 0.3 : -0.28), y: -geo.size.height * (drift ? 0.4 : 0.28))
                RadialGradient(colors: [second.opacity(0.4), second.opacity(0.1), .clear],
                               center: .center, startRadius: 0, endRadius: size * 0.5)
                    .frame(width: size, height: size)
                    .offset(x: geo.size.width * (drift ? -0.32 : 0.3), y: geo.size.height * (drift ? 0.32 : 0.46))
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeInOut(duration: 12).repeatForever(autoreverses: true)) { drift = true }
        }
    }
}

/// A Liquid Glass surface (or a material fallback on older systems).
struct GlassSurface<S: Shape>: ViewModifier {
    let shape: S
    var tint: Color?
    var tintStrength: Double = 0.35
    var interactive = false

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            content.glassEffect(glass, in: shape)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .background(shape.fill((tint ?? .clear).opacity(tintStrength)))
                .overlay(shape.stroke(.white.opacity(0.18), lineWidth: 1))
        }
    }

    @available(iOS 26.0, macOS 26.0, *)
    private var glass: Glass {
        var g = Glass.regular
        if let tint { g = g.tint(tint.opacity(tintStrength)) }
        return interactive ? g.interactive() : g
    }
}

extension View {
    func glass(radius: CGFloat = 20, tint: Color? = nil, strength: Double = 0.35, interactive: Bool = false) -> some View {
        modifier(GlassSurface(shape: RoundedRectangle(cornerRadius: radius, style: .continuous),
                              tint: tint, tintStrength: strength, interactive: interactive))
    }

    func glassCapsule(tint: Color? = nil, strength: Double = 0.35, interactive: Bool = false) -> some View {
        modifier(GlassSurface(shape: Capsule(), tint: tint, tintStrength: strength, interactive: interactive))
    }

    func glassCircle(tint: Color? = nil, strength: Double = 0.35, interactive: Bool = false) -> some View {
        modifier(GlassSurface(shape: Circle(), tint: tint, tintStrength: strength, interactive: interactive))
    }
}

/// Big tinted glass button that presses in.
struct GlassPadStyle: ButtonStyle {
    var tint: Color?
    var strength: Double = 0.45
    var radius: CGFloat = 30
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .glass(radius: radius, tint: tint, strength: configuration.isPressed ? min(strength + 0.25, 0.9) : strength,
                   interactive: true)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(isEnabled ? 1 : 0.4)
            .animation(.spring(duration: 0.25, bounce: 0.35), value: configuration.isPressed)
    }
}

/// A status light with a soft ring that keeps pulsing outwards.
struct PulseDot: View {
    var color: Color
    var size: CGFloat = 8
    var pulsing = true
    @State private var animate = false

    var body: some View {
        ZStack {
            if pulsing {
                Circle()
                    .fill(color.opacity(animate ? 0 : 0.45))
                    .frame(width: size, height: size)
                    .scaleEffect(animate ? 2.6 : 1)
            }
            Circle()
                .fill(color)
                .frame(width: size, height: size)
        }
        .frame(width: size * 2.6, height: size * 2.6)
        .onAppear {
            withAnimation(.easeOut(duration: 1.8).repeatForever(autoreverses: false)) { animate = true }
        }
    }
}

/// The Clicker mark: a "C" ring opening forward, with a laser dot inside.
struct BrandMark: View {
    var size: CGFloat = 40
    var background = true

    var body: some View {
        ZStack {
            if background {
                RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
                    .fill(LinearGradient(colors: [Color(white: 0.16), Color(white: 0.03)], startPoint: .top, endPoint: .bottom))
                    .overlay(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous).stroke(.white.opacity(0.14), lineWidth: 0.5))
            }
            Circle()
                .trim(from: 0.1, to: 0.9)
                .stroke(AngularGradient(colors: [Color(red: 0.2, green: 0.9, blue: 1), Color(red: 0.25, green: 0.4, blue: 1),
                                                 Color(red: 0.7, green: 0.35, blue: 1), Color(red: 0.2, green: 0.9, blue: 1)],
                                        center: .center),
                        style: StrokeStyle(lineWidth: size * 0.127, lineCap: .round))
                .frame(width: size * 0.547, height: size * 0.547)
            Circle()
                .fill(RadialGradient(colors: [Color(red: 1, green: 0.25, blue: 0.3).opacity(0.9), .clear],
                                     center: .center, startRadius: 0, endRadius: size * 0.127))
                .frame(width: size * 0.254, height: size * 0.254)
            Circle().fill(.white).frame(width: size * 0.072, height: size * 0.072)
        }
        .frame(width: size, height: size)
        .environment(\.layoutDirection, .leftToRight)
    }
}
