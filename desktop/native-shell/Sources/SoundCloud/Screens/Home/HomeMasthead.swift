import SwiftUI

// `river/RiverMasthead.tsx` + `library/SoundprintBars.tsx` +
// `soundwave/vibe-portal.tsx`.

struct HomeRiverMasthead: View {
    let user: UserLite
    let sound: HomeSoundprint
    @Binding var selected: String?

    private var greetingKey: String {
        let h = Calendar.current.component(.hour, from: Date())
        if h < 5 { return "library.greetNight" }
        if h < 12 { return "library.greetMorning" }
        if h < 18 { return "library.greetDay" }
        return "library.greetEvening"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 10) {
                        HStack(spacing: 6) {
                            HomePulseDot(size: 6)
                            Text(L("soundwave.river.live"))
                                .font(.ui(9.5, .bold))
                                .tracking(0.16 * 9.5)
                                .foregroundStyle(Theme.white(0.7))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Theme.white(0.03)))
                        .overlay(Capsule().strokeBorder(Theme.white(0.12), lineWidth: 1))

                        Text(L("soundwave.river.personal").uppercased())
                            .font(.ui(10.5, .semibold))
                            .tracking(0.22 * 10.5)
                            .foregroundStyle(Theme.white(0.3))
                            .lineLimit(1)
                    }
                    .padding(.bottom, 10)

                    let (s, e) = homeCSSGradientPoints(110, aspect: 6)
                    Text(L(greetingKey, ["name": user.username]))
                        .font(.ui(32, .black))
                        .tracking(-0.025 * 32)
                        .foregroundStyle(LinearGradient(stops: sound.aura.nameStops, startPoint: s, endPoint: e))
                        .fixedSize(horizontal: false, vertical: true)

                    Text(L("soundwave.tagline"))
                        .font(.ui(13.5))
                        .foregroundStyle(Theme.white(0.5))
                        .padding(.top, 8)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                ArtworkImage(url: user.avatarUrl, size: "t300x300") {
                    ZStack {
                        Theme.white(0.05)
                        Icon("User", size: 22).foregroundStyle(Theme.white(0.25))
                    }
                }
                .frame(width: 64, height: 64)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(sound.aura.rgba(0.4), lineWidth: 0.5))
                .shadow(color: sound.accentGlow, radius: 15, y: 10)
            }

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom, spacing: 16) {
                    if sound.hasData { soundprintCard.frame(minWidth: 320) }
                    HomeVibePortal().frame(width: 360)
                }
                VStack(spacing: 16) {
                    if sound.hasData { soundprintCard }
                    HomeVibePortal()
                }
            }
        }
        .padding(.top, 8)
    }

    private var soundprintCard: some View {
        HomeSoundprintBars(spectrum: sound.spectrum, selected: $selected)
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.white(0.025)))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.white(0.07), lineWidth: 1))
    }
}

// MARK: SoundprintBars

struct HomeSoundprintBars: View {
    let spectrum: [HomeGenres.Share]
    @Binding var selected: String?

    var body: some View {
        if let first = spectrum.first {
            let maxShare = first.share > 0 ? first.share : 1
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Icon("AudioLines", size: 13).foregroundStyle(first.color.color())
                    Text(L("library.soundprint").uppercased())
                        .font(.ui(10, .bold))
                        .tracking(0.24 * 10)
                        .foregroundStyle(Theme.white(0.45))
                }
                HStack(alignment: .bottom, spacing: 8) {
                    ForEach(Array(spectrum.enumerated()), id: \.element.genre) { i, g in
                        HomeSoundprintColumn(
                            share: g, index: i,
                            heightPct: (32 + (g.share / maxShare) * 68) / 100,
                            isSel: selected == g.genre, hasSel: selected != nil
                        ) {
                            withAnimation(.easeOut(duration: 0.3)) { selected = selected == g.genre ? nil : g.genre }
                        }
                    }
                }
                .frame(height: 88)
            }
        }
    }
}

private struct HomeSoundprintColumn: View {
    let share: HomeGenres.Share
    let index: Int
    let heightPct: Double
    let isSel: Bool
    let hasSel: Bool
    let action: () -> Void
    @State private var hover = false
    @State private var risen = false

    var body: some View {
        let rgb = share.color
        Button(action: action) {
            VStack(spacing: 0) {
                GeometryReader { g in
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        bar(rgb: rgb)
                            .frame(height: g.size.height * heightPct)
                    }
                }
                Text(share.genre.capitalized)
                    .font(.ui(10.5))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(isSel ? .white : Theme.white(hover ? 0.95 : 0.55))
                    .padding(.top, 10)
                Text("\(Int((share.share * 100).rounded()))%")
                    .font(.ui(9)).monospacedDigit()
                    .foregroundStyle(Theme.white(0.3))
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(share.genre)
        .opacity(hasSel && !isSel ? 0.45 : 1)
        .animation(.easeOut(duration: 0.3), value: hasSel)
        // sp-rise 620ms cubic-bezier(.2,.8,.2,1), staggered 70ms
        .opacity(risen ? 1 : 0)
        .offset(y: risen ? 0 : 16)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .onAppear {
            withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.62).delay(Double(index) * 0.07)) { risen = true }
        }
    }

    @ViewBuilder
    private func bar(rgb: HomeRGB) -> some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 7, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 7, style: .continuous)
        let breathe = HomePerf.idleAnim && index > 0
        let period = 5.5 + Double(index) * 0.6
        let delay = 0.3 + Double(index) * 0.18
        HomeTicker(active: breathe, fps: 20) { t in
            shape
                .fill(LinearGradient(colors: [rgb.color(), rgb.color(0.12)], startPoint: .top, endPoint: .bottom))
                .overlay(alignment: .top) {
                    // inset 0 1px 0 rgba(rgb, .85)
                    Rectangle().fill(rgb.color(0.85)).frame(height: 1).padding(.horizontal, 3)
                }
                .clipShape(shape)
                .shadow(color: isSel ? rgb.color(0.6) : HomePerf.glow ? rgb.color(0.33) : .clear, radius: isSel ? 13 : 9)
                .saturation(isSel ? 1.2 : 1)
                .brightness(isSel ? 0.04 : 0)
                .scaleEffect(x: 1, y: breathe ? 0.93 + 0.07 * homePingPong(t, period: period, delay: delay) : 1, anchor: .bottom)
        }
    }
}

// MARK: VibePortal

struct HomeVibePortal: View {
    @State private var hover = false
    @State private var pressed = false
    @State private var mouse = CGPoint(x: 0.5, y: 0)
    @State private var gleam = false

    var body: some View {
        let accent = HomeAccent.current
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        Button {
            Router.shared.go(.search)
            NotificationCenter.default.post(name: .focusSearch, object: nil)
        } label: {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    // Floor aurora — blooms up from the sill (sw-aurora 9s drift).
                    HomeTicker(active: HomePerf.idleAnim, fps: 20) { t in
                        let p = homePingPong(t, period: 9)
                        EllipticalGradient(colors: [accent.glow, .clear], center: .bottom, startRadiusFraction: 0, endRadiusFraction: 0.72)
                            .frame(width: g.size.width + 64, height: 112)
                            .blur(radius: HomePerf.blur(26) / 2)
                            .offset(x: -32 + (g.size.width + 64) * 0.03 * p, y: g.size.height + 48 - 112 - 112 * 0.015 * p)
                    }
                    // Decorative overflow must not resize the ZStack (it would
                    // re-centre and push the content off the left edge).
                    .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
                    .allowsHitTesting(false)

                    // Cursor-tracked specular lens.
                    EllipticalGradient(colors: [Theme.white(0.16), .clear], center: .center, startRadiusFraction: 0, endRadiusFraction: 0.6)
                        .frame(width: 280, height: 180)
                        .position(x: mouse.x * g.size.width, y: mouse.y * g.size.height)
                        .frame(width: g.size.width, height: g.size.height)
                        .opacity(hover ? 1 : 0)
                        .allowsHitTesting(false)

                    // Top specular sheen, parallax-shifted.
                    LinearGradient(colors: [.clear, Theme.white(0.45), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: max(0, g.size.width - 40), height: 1)
                        .offset(x: 20 + (hover ? (0.5 - mouse.x) * 12 : 0))
                        .frame(maxHeight: .infinity, alignment: .top)

                    // One-shot gleam sweep on hover.
                    LinearGradient(colors: [.clear, Theme.white(0.2), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: g.size.width / 3, height: g.size.height + 16)
                        .transformEffect(CGAffineTransform(a: 1, b: 0, c: tan(-18 * .pi / 180), d: 1, tx: 0, ty: 0))
                        .offset(x: -g.size.width / 3 + (gleam ? g.size.width / 3 * 5.6 : 0))
                        .frame(width: g.size.width, height: g.size.height, alignment: .leading)
                        .opacity(hover ? 1 : 0)
                        .allowsHitTesting(false)

                    HStack(spacing: 14) {
                        sigil(accent)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 8) {
                                Text(L("soundwave.vibeCta.title"))
                                    .font(.ui(15, .semibold))
                                    .foregroundStyle(Theme.white(0.95))
                                HStack(spacing: 4) {
                                    Icon("Sparkles", size: 9)
                                    Text(L("soundwave.vibeCta.badge").uppercased())
                                        .font(.ui(9, .bold))
                                        .tracking(0.14 * 9)
                                }
                                .foregroundStyle(accent.contrast)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(accent.color))
                                .overlay(alignment: .top) { Capsule().fill(Theme.white(0.25)).frame(height: 1).padding(.horizontal, 4) }
                            }
                            Text(L("soundwave.vibeCta.subtitle"))
                                .font(.ui(12))
                                .foregroundStyle(Theme.white(0.5))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        chevrons(accent)
                    }
                    .padding(.horizontal, 16)
                }
                .frame(width: g.size.width, height: g.size.height)
                .clipShape(shape)
            }
            .frame(height: 76)
            .background(shape.fill(LinearGradient(stops: [
                .init(color: Theme.white(0.075), location: 0),
                .init(color: Theme.white(0.022), location: 0.58),
                .init(color: Theme.white(0.05), location: 1),
            ], startPoint: UnitPoint(x: 0.37, y: 0), endPoint: UnitPoint(x: 0.63, y: 1))))
            .overlay(shape.strokeBorder(Theme.white(0.14), lineWidth: 0.5))
            .overlay(alignment: .top) { Rectangle().fill(Theme.white(0.09)).frame(height: 1).padding(.horizontal, 10) }
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [.clear, accent.glow], startPoint: .top, endPoint: .bottom)
                    .frame(height: 14).clipShape(shape).allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(0.34), radius: 13, y: 8)
            .contentShape(shape)
        }
        .buttonStyle(HomePortalPress())
        .onContinuousHover { phase in
            switch phase {
            case .active(let p):
                if !hover {
                    withAnimation(Theme.ease(0.4)) { hover = true }
                    gleam = false
                    withAnimation(Theme.ease(1.05)) { gleam = true }
                }
                // Convert to unit space against the 76pt-high button; width resolved lazily.
                mouse = CGPoint(x: min(1, max(0, p.x / max(1, portalWidth))), y: min(1, max(0, p.y / 76)))
            case .ended:
                withAnimation(Theme.ease(0.4)) {
                    hover = false
                    mouse = CGPoint(x: 0.5, y: 0)
                }
                gleam = false
            }
        }
        .background(GeometryReader { g in Color.clear.onAppear { portalWidth = g.size.width }.onChange(of: g.size.width) { _, w in portalWidth = w } })
        .help("\(L("soundwave.vibeCta.title")) — \(L("soundwave.vibeCta.subtitle"))")
    }

    @State private var portalWidth: CGFloat = 360

    private func sigil(_ accent: HomeAccent) -> some View {
        let r = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return ZStack {
            r.fill(RadialGradient(stops: [
                .init(color: accent.hover, location: 0),
                .init(color: accent.color, location: 0.7),
            ], center: UnitPoint(x: 0.32, y: 0.28), startRadius: 0, endRadius: 44 * 0.9))
            r.strokeBorder(Theme.white(0.28), lineWidth: 0.5)
            Icon("AudioLines", size: 18, strokeWidth: 2.2).foregroundStyle(accent.contrast)
            r.strokeBorder(accent.color, lineWidth: 1)
                .scaleEffect(hover ? 1.22 : 1)
                .opacity(hover ? 0.5 : 0)
                .animation(Theme.ease(0.55), value: hover)
        }
        .frame(width: 44, height: 44)
        .shadow(color: accent.glow, radius: 9, y: 6)
        .scaleEffect(hover ? 1.06 : 1)
        .animation(Theme.ease(0.45), value: hover)
    }

    private func chevrons(_ accent: HomeAccent) -> some View {
        HomeTicker(active: HomePerf.idleAnim) { t in
            HStack(spacing: -10) {
                ForEach(0..<3, id: \.self) { i in
                    let period = hover ? 0.85 : 1.9
                    Icon("ChevronRight", size: 20, strokeWidth: 2.6)
                        .foregroundStyle(accent.color)
                        .opacity(0.28 + Double(i) * 0.26)
                        .offset(x: HomePerf.idleAnim ? 3 * homePingPong(t, period: period, delay: Double(i) * 0.16) : 0)
                }
            }
            .padding(.trailing, 2)
        }
        .frame(width: 44)
    }
}

private struct HomePortalPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.992 : 1)
            .animation(Theme.ease(0.4), value: configuration.isPressed)
    }
}
