import AppKit
import SwiftUI

// `pages/ArtistPage.tsx` + `components/artist/**` (ArtistHero, socials,
// ArtistTracksTab, ArtistCoversTab, ArtistAlbumsTab, ArtistRelatedTab,
// ArtistAboutTab, wave/ArtistSoundWave) + `user/TabDock.tsx`,
// `user/AvatarArtifact.tsx`, `user/StatOrb.tsx`, `ui/GlassHeroPanel.tsx`.

struct ArtistSocial: Decodable, Hashable {
    var kind: String
    var url: String
    var source: String
    var verified: Bool
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        kind = c.str("kind") ?? ""
        url = c.str("url") ?? ""
        source = c.str("source") ?? ""
        verified = c.bool("verified") ?? false
    }
}

struct ArtistScAccount: Decodable, Hashable {
    var scUserId: String
    var role: String
    var verified: Bool
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        scUserId = c.str("sc_user_id") ?? ""
        role = c.str("role") ?? ""
        verified = c.bool("verified") ?? false
    }
}

struct RelatedArtist: Decodable, Hashable, Identifiable {
    var id: String
    var name: String
    var country: String?
    var avatarUrl: String?
    var weight: Double
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        id = c.str("id") ?? UUID().uuidString
        name = c.str("name") ?? ""
        country = c.str("country")
        avatarUrl = c.str("avatar_url")
        weight = (try? c.decodeIfPresent(Double.self, forKey: AnyCodingKey("weight"))) ?? Double(c.int("weight") ?? 0)
    }
}

struct ArtistDetail: Decodable {
    var id: String
    var name: String
    var country: String?
    var bio: String?
    var avatarUrl: String?
    var confidence: Double
    var socials: [ArtistSocial]
    var scAccounts: [ArtistScAccount]
    var trackCountPrimary: Int
    var trackCountFeatured: Int
    var albumCount: Int
    var related: [RelatedArtist]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        id = c.str("id") ?? ""
        name = c.str("name") ?? ""
        country = c.str("country").flatMap { $0.isEmpty ? nil : $0 }
        bio = c.str("bio").flatMap { $0.isEmpty ? nil : $0 }
        avatarUrl = c.str("avatar_url")
        confidence = (try? c.decodeIfPresent(Double.self, forKey: AnyCodingKey("confidence"))) ?? 0
        socials = (try? c.decodeIfPresent([Lenient<ArtistSocial>].self, forKey: AnyCodingKey("socials")))?.compactMap(\.value) ?? []
        scAccounts = (try? c.decodeIfPresent([Lenient<ArtistScAccount>].self, forKey: AnyCodingKey("sc_accounts")))?.compactMap(\.value) ?? []
        trackCountPrimary = c.int("track_count_primary") ?? 0
        trackCountFeatured = c.int("track_count_featured") ?? 0
        albumCount = c.int("album_count") ?? 0
        related = (try? c.decodeIfPresent([Lenient<RelatedArtist>].self, forKey: AnyCodingKey("related_artists")))?.compactMap(\.value) ?? []
    }
}

struct ArtistAlbum: Decodable, Identifiable {
    var id: String
    var title: String
    var type: String
    var releaseYear: Int?
    var coverUrl: String?
    var role: String
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        id = c.str("id") ?? UUID().uuidString
        title = c.str("title") ?? ""
        type = c.str("type") ?? "album"
        releaseYear = c.int("release_year")
        coverUrl = c.str("cover_url")
        role = c.str("role") ?? ""
    }
}

/// Raw per-track enrichment bits the artist tabs sort / group by.
private struct ArtistTrackMeta: Decodable {
    var urn: String?
    var availability: String?
    var releaseYear: Int?
    var releaseDate: String?
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        urn = c.str("urn")
        if let en = try? c.nestedContainer(keyedBy: AnyCodingKey.self, forKey: AnyCodingKey("enrichment")) {
            availability = en.str("availability")
            releaseYear = en.int("release_year")
            releaseDate = en.str("release_date")
        }
    }
}

enum ArtistTab: String { case tracks, appears, covers, albums, related, about }
enum ArtistSort: String { case popular, recent }
enum ArtistView { case list, years }

// MARK: Page

struct ArtistScreen: View {
    let id: String
    @State private var artist: ArtistDetail?
    @State private var failed = false
    @State private var starAura: Color?
    @State private var coversCount = 0
    @State private var tab: ArtistTab = .tracks
    @State private var primarySort: ArtistSort = .popular
    @State private var featuredSort: ArtistSort = .popular
    @State private var primaryView: ArtistView = .list
    @State private var featuredView: ArtistView = .list
    @State private var width: CGFloat = 1000
    @State private var settings = SettingsStore.shared
    @Environment(\.accent) private var accent

    var body: some View {
        Group {
            if let a = artist {
                let aura = starAura ?? accent
                VStack(alignment: .leading, spacing: 0) {
                    ArtistHeroView(artist: a, hasStar: starAura != nil, aura: aura)
                    ArtistSoundWaveView(artistId: a.id, artistName: a.name, aura: aura)
                        .padding(.top, 32)
                    TabDockView(tabs: tabs(a), active: $tab)
                        .padding(.top, 40).padding(.bottom, 32)
                    tabContent(a, aura)
                        .padding(width >= 768 ? 20 : 12)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .background(ArtistGlassPanelBackground(radius: Theme.radius))
                }
                .frame(maxWidth: 1480, alignment: .leading)
                .padding(.horizontal, width >= 768 ? 32 : 16)
                .padding(.top, width >= 768 ? 64 : 40)
                .padding(.bottom, 128)
                .frame(maxWidth: .infinity)
            } else if failed {
                Text(L("common.error")).font(.ui(14)).foregroundStyle(Theme.white(0.4))
                    .frame(maxWidth: .infinity, minHeight: 600)
            } else {
                TrackSpinner(size: 28, opacity: 0.3).frame(maxWidth: .infinity, minHeight: 600)
            }
        }
        .background(GeometryReader { g in
            Color.clear.onAppear { width = g.size.width }.onChange(of: g.size.width) { _, w in width = w }
        })
        .debugScroll()
        .task(id: id) {
            artist = nil; failed = false; starAura = nil; coversCount = 0; tab = .tracks
            do {
                artist = try await API.shared.get("/artists/\(API.enc(id))")
            } catch {
                failed = true
                return
            }
            async let s: AlbumAura.Star? = try? API.shared.get("/artists/\(API.enc(id))/star")
            async let cv: Data? = try? API.shared.data("GET", "/artists/\(API.enc(id))/covers?limit=80")
            let (star, covers) = await (s, cv)
            starAura = AlbumAura.resolve(star)
            if let covers { coversCount = (try? JSONDecoder().decode(Page<Track>.self, from: covers))?.collection.count ?? 0 }
        }
    }

    private func tabs(_ a: ArtistDetail) -> [TabDockItem<ArtistTab>] {
        var out: [TabDockItem<ArtistTab>] = [.init(id: .tracks, label: L("artist.tracks"), count: a.trackCountPrimary)]
        if a.trackCountFeatured > 0 { out.append(.init(id: .appears, label: L("artist.appearsOn"), count: a.trackCountFeatured)) }
        if coversCount > 0 { out.append(.init(id: .covers, label: L("artist.covers"), count: coversCount)) }
        out.append(.init(id: .albums, label: L("artist.albums"), count: a.albumCount))
        out.append(.init(id: .related, label: L("artist.related"), count: a.related.count))
        out.append(.init(id: .about, label: L("artist.about"), count: nil))
        return out
    }

    @ViewBuilder
    private func tabContent(_ a: ArtistDetail, _ aura: Color) -> some View {
        switch tab {
        case .tracks:
            ArtistTracksTab(artistId: a.id, role: "primary", aura: aura, sort: $primarySort, view: $primaryView)
        case .appears:
            ArtistTracksTab(artistId: a.id, role: "featured", aura: aura, sort: $featuredSort, view: $featuredView)
        case .covers:
            ArtistCoversTab(artistId: a.id)
        case .albums:
            ArtistAlbumsTab(artistId: a.id, aura: aura)
        case .related:
            ArtistRelatedTab(related: a.related, aura: aura)
        case .about:
            ArtistAboutTab(artist: a, aura: aura)
        }
    }
}

/// Artist content panel — glass gradient + inset hairlines.
private struct ArtistGlassPanelBackground: View {
    let radius: CGFloat
    @State private var settings = SettingsStore.shared
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let blur = settings.perfMode != "light"
        ZStack {
            if blur {
                VisualEffect().clipShape(shape)
                shape.fill(LinearGradient(colors: [Theme.white(0.035), Theme.white(0.015)], startPoint: .top, endPoint: .bottom))
            } else {
                shape.fill(Color.rgb(18, 18, 22, 0.85))
            }
            shape.strokeBorder(Theme.white(0.06), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.3), radius: 40, y: 30)
    }
}

// MARK: Hero

private struct ArtistHeroView: View {
    let artist: ArtistDetail
    let hasStar: Bool
    let aura: Color
    @State private var bioExpanded = false

    var body: some View {
        let lg = scViewportWidth() >= 1024
        let md = scViewportWidth() >= 768
        let shape = RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
        VStack(spacing: 0) {
            let layout = lg ? AnyLayout(HStackLayout(alignment: .top, spacing: 40)) : AnyLayout(VStackLayout(alignment: .center, spacing: 32))
            layout {
                ArtistAvatarArtifact(url: artist.avatarUrl, hasStar: hasStar, aura: aura, side: md ? 180 : 148)
                info(lg: lg, md: md)
                if lg {
                    VStack(spacing: 12) {
                        ArtistStatOrb(value: artist.trackCountPrimary, label: L("artist.statsTracks"), accent: aura.opacity(0.18))
                        ArtistStatOrb(value: artist.trackCountFeatured, label: L("artist.statsFeatured"), accent: aura.opacity(0.18))
                        ArtistStatOrb(value: artist.albumCount, label: L("artist.statsAlbums"), accent: aura.opacity(0.18))
                        ArtistStatOrb(value: artist.related.count, label: L("artist.statsRelated"), accent: aura.opacity(0.18))
                    }
                    .frame(minWidth: 180)
                }
            }
            .padding(md ? 40 : 24)
            if !lg {
                TrackFlowLayout(spacing: 8, lineSpacing: 8, centered: true) {
                    ArtistCompactStat(icon: "Music", value: artist.trackCountPrimary, label: L("artist.statsTracks"))
                    ArtistCompactStat(icon: "MicVocal", value: artist.trackCountFeatured, label: L("artist.statsFeatured"))
                    ArtistCompactStat(icon: "ListMusic", value: artist.albumCount, label: L("artist.statsAlbums"))
                    ArtistCompactStat(icon: "Users", value: artist.related.count, label: L("artist.statsRelated"))
                }
                .padding(.horizontal, md ? 40 : 24).padding(.bottom, md ? 32 : 24)
            }
        }
        .background {
            ZStack {
                if SettingsStore.shared.perfMode != "light" {
                    VisualEffect().clipShape(shape)
                    shape.fill(LinearGradient(stops: [
                        .init(color: Theme.white(0.065), location: 0), .init(color: Theme.white(0.02), location: 0.48),
                        .init(color: Theme.white(0.035), location: 1),
                    ], startPoint: .top, endPoint: .bottom))
                    shape.fill(Color.rgb(12, 12, 15, 0.68))
                } else {
                    shape.fill(Color.rgb(14, 14, 18, 0.92))
                }
            }
        }
        .overlay(shape.strokeBorder(hasStar ? aura.opacity(0.25) : Theme.white(0.09), lineWidth: 1))
        .overlay(alignment: .top) {
            LinearGradient(colors: [.clear, Theme.white(0.35), .clear], startPoint: .leading, endPoint: .trailing).frame(height: 1)
        }
        .shadow(color: .black.opacity(0.72), radius: 32, y: 24)
    }

    private func info(lg: Bool, md: Bool) -> some View {
        VStack(alignment: lg ? .leading : .center, spacing: 20) {
            TrackFlowLayout(spacing: 8, lineSpacing: 8, centered: !lg) {
                if artist.confidence >= 0.7 { UserVerifiedBadge() }
                if let c = artist.country { ArtistInfoChip(icon: "Globe", text: c) }
                ArtistInfoChip(icon: "MicVocal", text: L("artist.title"))
            }
            Text(artist.name)
                .font(.system(size: md ? 72 : 48, weight: .black))
                .tracking(-0.05 * (md ? 72 : 48))
                .lineSpacing(-(md ? 72 : 48) * 0.15)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.5), radius: 12, y: 8)
                .multilineTextAlignment(lg ? .leading : .center)
                .fixedSize(horizontal: false, vertical: true)
            if let bio = artist.bio {
                Button { withAnimation(.easeInOut(duration: 0.7)) { bioExpanded.toggle() } } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(bio)
                            .font(.ui(md ? 15 : 14)).foregroundStyle(Theme.white(0.65))
                            .lineSpacing(4)
                            .lineLimit(bioExpanded ? nil : 2)
                            .frame(maxWidth: 672, alignment: .leading)
                            .multilineTextAlignment(.leading)
                        HStack(spacing: 4) {
                            Icon("ChevronDown", size: 12).rotationEffect(.degrees(bioExpanded ? 180 : 0))
                            Text((bioExpanded ? L("common.collapse") : L("common.expand")).uppercased())
                                .font(.ui(11, .semibold)).tracking(2)
                        }
                        .foregroundStyle(Theme.white(0.3))
                    }
                }
                .buttonStyle(.plain)
            }
            if !artist.socials.isEmpty || !artist.scAccounts.isEmpty {
                if lg { Spacer(minLength: 0) }
                TrackFlowLayout(spacing: 6, lineSpacing: 6, centered: !lg) {
                    ForEach(artist.scAccounts, id: \.scUserId) { ArtistScAccountChip(account: $0) }
                    ForEach(artist.socials, id: \.url) { ArtistSocialChip(social: $0) }
                }
                .padding(.top, lg ? 8 : 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: lg ? .leading : .center)
    }
}

/// `AvatarArtifact` — rounded avatar, conic ring when star.
private struct ArtistAvatarArtifact: View {
    let url: String?
    let hasStar: Bool
    let aura: Color
    let side: CGFloat
    @State private var hover = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
        ZStack {
            Theme.white(0.03)
            if url != nil {
                ArtworkImage(url: url, size: "t500x500") { Theme.white(0.03) }
                    .scaleEffect(hover ? 1.06 : 1)
            } else {
                Icon("Users", size: 56).foregroundStyle(Theme.white(0.15))
            }
        }
        .frame(width: side, height: side)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.white(0.1), lineWidth: 0.5))
        .shadow(color: hasStar ? aura.opacity(0.25) : .black.opacity(0.4), radius: hasStar ? 30 : 20, y: hasStar ? 30 : 20)
        .background {
            if hasStar {
                RoundedRectangle(cornerRadius: Theme.radius + 5, style: .continuous)
                    .strokeBorder(AngularGradient(colors: [aura, aura.opacity(0.5), aura], center: .center), lineWidth: 3)
                    .padding(-5)
            }
        }
        .onHover { h in withAnimation(.easeOut(duration: 1)) { hover = h } }
    }
}

private struct ArtistStatOrb: View {
    let value: Int?
    let label: String
    let accent: Color
    @State private var hover = false
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(value.map { fc($0) } ?? "—").font(.ui(20, .black)).tracking(-0.5).monospacedDigit().foregroundStyle(.white)
            Text(label.uppercased()).font(.ui(10, .bold)).tracking(2.2).foregroundStyle(Theme.white(0.4))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(shape.fill(Theme.white(0.04)))
        .overlay(shape.strokeBorder(Theme.white(0.08), lineWidth: 0.5))
        .shadow(color: accent, radius: 12, y: 8)
        .scaleEffect(hover ? 1.04 : 1)
        .onHover { h in withAnimation(.easeOut(duration: 0.5)) { hover = h } }
    }
}

private struct ArtistCompactStat: View {
    let icon: String
    let value: Int
    let label: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Icon(icon, size: 12).foregroundStyle(Theme.white(0.4))
            Text("\(value)").font(.ui(15, .black)).monospacedDigit().foregroundStyle(.white)
            Text(label.uppercased()).font(.ui(10, .bold)).tracking(1.8).foregroundStyle(Theme.white(0.35))
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.white(0.04)))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.white(0.08), lineWidth: 0.5))
    }
}

/// `InfoChip` — uppercase pill with icon.
private struct ArtistInfoChip: View {
    let icon: String
    let text: String
    var body: some View {
        HStack(spacing: 6) {
            Icon(icon, size: 11).foregroundStyle(Theme.white(0.45))
            Text(text.uppercased()).font(.ui(10, .semibold)).tracking(1.6)
        }
        .foregroundStyle(Theme.white(0.55))
        .padding(.horizontal, 10).padding(.vertical, 4)
        .background(Capsule().fill(Theme.white(0.04)))
        .overlay(Capsule().strokeBorder(Theme.white(0.07), lineWidth: 0.5))
    }
}

/// `socials.tsx` — brand glyph (Lucide fallback) + label.
enum ArtistSocials {
    static func label(_ kind: String) -> String {
        let k = kind.lowercased()
        switch k {
        case "apple_music": return "Apple Music"
        case "lastfm": return "Last.fm"
        case "twitter", "x": return "Twitter"
        case "musicbrainz": return "MusicBrainz"
        case "": return "Link"
        default: return k.prefix(1).uppercased() + k.dropFirst()
        }
    }

    static func icon(_ kind: String) -> String {
        switch kind.lowercased() {
        case "instagram": return "Instagram"
        case "twitter", "x": return "Twitter"
        case "youtube": return "Youtube"
        case "soundcloud": return "Cloud"
        case "personal": return "Globe"
        default: return "LinkIcon"
        }
    }
}

private struct ArtistSocialChip: View {
    let social: ArtistSocial
    @State private var hover = false
    var body: some View {
        Button { if let u = URL(string: social.url) { NSWorkspace.shared.open(u) } } label: {
            HStack(spacing: 8) {
                UserIcon(name: ArtistSocials.icon(social.kind), size: 13).foregroundStyle(hover ? .white : Theme.white(0.45))
                Text(ArtistSocials.label(social.kind)).font(.ui(11, .semibold)).lineLimit(1).frame(maxWidth: 140).fixedSize()
            }
            .foregroundStyle(hover ? .white : Theme.white(0.55))
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Capsule().fill(Theme.white(0.04)))
            .overlay(Capsule().strokeBorder(Theme.white(0.08), lineWidth: 0.5))
            .scaleEffect(hover ? 1.05 : 1)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.3)) { hover = h } }
    }
}

private struct ArtistScAccountChip: View {
    let account: ArtistScAccount
    @State private var hover = false
    var body: some View {
        let label = account.role == "main" ? L("artist.mainAccount") : account.role == "demo" ? L("artist.demoAccount") : account.role
        Button { Router.shared.go(.user("soundcloud:users:\(account.scUserId)")) } label: {
            HStack(spacing: 8) {
                UserIcon(name: "Cloud", size: 13)
                Text(label).font(.ui(11, .semibold)).lineLimit(1).frame(maxWidth: 120).fixedSize()
                if account.verified { Icon("Check", size: 11, strokeWidth: 3).foregroundStyle(Color(hex: "#34d399")!) }
            }
            .foregroundStyle(Color(hex: hover ? "#ffedd5" : "#fed7aa")!.opacity(hover ? 1 : 0.85))
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Capsule().fill(LinearGradient(colors: [Color.rgb(255, 85, 0, 0.16), Color.rgb(255, 0, 128, 0.06)], startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(Capsule().strokeBorder(Color.rgb(255, 85, 0, 0.25), lineWidth: 0.5))
            .scaleEffect(hover ? 1.05 : 1)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.3)) { hover = h } }
        .help(account.role)
    }
}

// MARK: TabDock

struct TabDockItem<T: Hashable>: Identifiable {
    var id: T
    var label: String
    var count: Int?
}

/// `TabDock` — centered floating glass pill with a sliding highlight.
struct TabDockView<T: Hashable>: View {
    let tabs: [TabDockItem<T>]
    @Binding var active: T
    @Namespace private var ns

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(tabs) { tab in
                    TabDockButton(tab: tab, isActive: tab.id == active, ns: ns) {
                        withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.4)) { active = tab.id }
                    }
                }
            }
            .padding(6)
            .background {
                ZStack {
                    if SettingsStore.shared.perfMode != "light" {
                        VisualEffect().clipShape(Capsule())
                        Capsule().fill(Color.rgb(18, 18, 22, 0.68))
                        Capsule().fill(LinearGradient(colors: [Theme.white(0.12), Theme.white(0.04)], startPoint: .top, endPoint: .bottom))
                    } else {
                        Capsule().fill(Color.rgb(18, 18, 22, 0.92))
                    }
                    Capsule().strokeBorder(Theme.white(0.12), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.65), radius: 25, y: 20)
            }
            .padding(.vertical, 30) // room for the shadow inside the scroller
        }
        .scrollClipDisabled()
        .padding(.vertical, -30)
        .frame(maxWidth: .infinity)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 16)
    }
}

private struct TabDockButton<T: Hashable>: View {
    let tab: TabDockItem<T>
    let isActive: Bool
    let ns: Namespace.ID
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(tab.label).font(.ui(12.5, .semibold)).lineLimit(1)
                if let c = tab.count {
                    Text(fc(c)).font(.ui(10, .bold)).monospacedDigit()
                        .foregroundStyle(isActive ? .white : Theme.white(0.35))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.white(isActive ? 0.16 : 0.05)))
                }
            }
            .foregroundStyle(isActive ? .white : hover ? Theme.white(0.85) : Theme.white(0.45))
            .padding(.horizontal, 16)
            .frame(height: 36)
            .background {
                if isActive {
                    Capsule()
                        .fill(LinearGradient(colors: [Theme.white(0.2), Theme.white(0.1)], startPoint: .top, endPoint: .bottom))
                        .overlay(Capsule().strokeBorder(Theme.white(0.28), lineWidth: 0.5))
                        .shadow(color: .black.opacity(0.45), radius: 7, y: 4)
                        .matchedGeometryEffect(id: "pill", in: ns)
                }
            }
            .contentShape(Rectangle())
            .fixedSize()
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.3)) { hover = h } }
    }
}

// MARK: Sound wave

private struct ArtistSoundWaveView: View {
    let artistId: String
    let artistName: String
    let aura: Color
    @State private var model = TrackSimilarModel()
    @State private var river = HomeRiverModel.shared
    @State private var player = PlayerStore.shared
    @State private var collapsed = PersistFile("sc-settings.json").bool("artistWaveCollapsed") ?? false
    @State private var hoverPlay = false
    @State private var hoverChevron = false

    private static let order = ["wave", "essence", "vibe", "neighbors", "deep"]
    private static let icon: [String: String] = [
        "wave": "AudioLines", "essence": "Disc3", "vibe": "AudioLines", "neighbors": "Compass", "deep": "Star",
    ]

    var body: some View {
        let ordered = Self.order.compactMap { id in model.clusters.first { $0.id == id } }
        let urns = Set(model.allTracks.map(\.urn))
        let fromWave = player.currentTrack.map { urns.contains($0.urn) } ?? false
        let playingFromWave = fromWave && player.isPlaying
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                ZStack {
                    if playingFromWave { ArtistEqBars(color: aura) } else { Icon("AudioLines", size: 18).foregroundStyle(.white) }
                }
                .frame(width: 48, height: 48)
                .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                    .fill(LinearGradient(colors: [aura.opacity(0.85), aura.opacity(0.18)], startPoint: .topLeading, endPoint: .bottomTrailing)))
                .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(aura.opacity(0.5), lineWidth: 0.5))
                .shadow(color: aura.opacity(0.45), radius: 14, y: 10)
                .overlay(alignment: .bottomTrailing) {
                    Icon("Sparkles", size: 8).foregroundStyle(.white)
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(Color.black.opacity(0.78)))
                        .overlay(Circle().strokeBorder(aura.opacity(0.55), lineWidth: 0.5))
                        .offset(x: 4, y: 4)
                }
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(L("artist.wave.title")).font(.ui(14, .black)).tracking(-0.35).foregroundStyle(.white)
                            .shadow(color: aura.opacity(0.45), radius: 9).lineLimit(1)
                        HStack(spacing: 4) {
                            Icon("Sparkles", size: 8)
                            Text("AI").font(.ui(9, .bold)).tracking(1.6)
                        }
                        .foregroundStyle(Theme.white(0.9))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(LinearGradient(colors: [aura.opacity(0.4), Theme.white(0.05)], startPoint: .topLeading, endPoint: .bottomTrailing)))
                        .overlay(Capsule().strokeBorder(aura.opacity(0.45), lineWidth: 0.5))
                    }
                    Text(L("artist.wave.desc", ["name": artistName])).font(.ui(11)).foregroundStyle(Theme.white(0.45)).lineLimit(1)
                        .help(artistName)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    guard !model.allTracks.isEmpty else { return }
                    if playingFromWave { player.pause() } else if fromWave { player.resume() }
                    else { player.play(model.allTracks[0], queue: model.allTracks) }
                } label: {
                    HStack(spacing: 8) {
                        Icon(playingFromWave ? "Pause" : "Play", size: 14, filled: true)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Theme.white(0.22)))
                            .overlay(Circle().strokeBorder(Theme.white(0.3), lineWidth: 0.5))
                        Text(playingFromWave ? L("artist.wave.pause") : L("artist.wave.playAll"))
                            .font(.ui(12.5, .bold)).tracking(0.3).lineLimit(1)
                    }
                    .foregroundStyle(.white)
                    .padding(.leading, 6).padding(.trailing, 14)
                    .frame(height: 40)
                    .background(Capsule().fill(LinearGradient(colors: [aura.opacity(0.95), aura.opacity(0.7)], startPoint: .top, endPoint: .bottom)))
                    .overlay(Capsule().strokeBorder(aura.opacity(0.55), lineWidth: 0.5))
                    .shadow(color: aura.opacity(0.45), radius: 14, y: 12)
                    .scaleEffect(hoverPlay ? 1.04 : 1)
                    .fixedSize()
                }
                .buttonStyle(PressScale(scale: 0.97))
                .disabled(model.allTracks.isEmpty || model.isLoading)
                .opacity(model.allTracks.isEmpty || model.isLoading ? 0.4 : 1)
                .onHover { h in withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.5)) { hoverPlay = h } }
                Button {
                    withAnimation(.timingCurve(0.32, 0.72, 0.24, 1, duration: 0.55)) { collapsed.toggle() }
                    PersistFile("sc-settings.json")["artistWaveCollapsed"] = collapsed
                } label: {
                    Icon("ChevronDown", size: 14)
                        .rotationEffect(.degrees(collapsed ? 0 : 180))
                        .foregroundStyle(hoverChevron ? .white : Theme.white(0.55))
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(Theme.white(0.04)))
                        .overlay(Circle().strokeBorder(aura.opacity(0.22), lineWidth: 0.5))
                        .scaleEffect(hoverChevron ? 1.1 : 1)
                }
                .buttonStyle(.plain)
                .onHover { h in withAnimation(.easeOut(duration: 0.3)) { hoverChevron = h } }
                .help(collapsed ? L("nav.expand") : L("nav.collapse"))
            }
            .padding(14)

            if !collapsed {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, aura.opacity(0.28), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(height: 1).padding(.horizontal, 20)
                    Group {
                        if model.isLoading {
                            TrackSpinner(size: 20, opacity: 0.2).frame(maxWidth: .infinity).padding(.vertical, 40)
                        } else if ordered.isEmpty {
                            VStack(spacing: 16) {
                                Icon("AudioLines", size: 22).foregroundStyle(Theme.white(0.25))
                                    .frame(width: 64, height: 64)
                                    .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.white(0.04)))
                                    .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.white(0.08), lineWidth: 0.5))
                                VStack(spacing: 6) {
                                    Text(L("artist.wave.empty")).font(.ui(13, .semibold)).foregroundStyle(Theme.white(0.7))
                                    Text(L("artist.wave.emptyDesc")).font(.ui(11.5)).foregroundStyle(Theme.white(0.35))
                                        .multilineTextAlignment(.center).frame(maxWidth: 384)
                                }
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 56)
                        } else {
                            VStack(alignment: .leading, spacing: 28) {
                                ForEach(Array(ordered.enumerated()), id: \.element.id) { idx, c in
                                    VStack(alignment: .leading, spacing: 14) {
                                        ClusterHeaderView(icon: Self.icon[c.id] ?? "AudioLines",
                                                          title: L("artist.wave.cluster.\(c.id)"),
                                                          description: L("artist.wave.cluster.\(c.id)Desc"), index: idx)
                                        if c.id == "neighbors", c.neighbors != nil {
                                            HomeNeighborsRow(cluster: c, model: river)
                                        } else {
                                            HorizontalScroll {
                                                ForEach(c.tracks) { t in TrackCard(track: t, queue: model.allTracks).frame(width: 168) }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(24).padding(.top, 4)
                    .environment(\.accent, aura)
                }
                .transition(.opacity)
            }
        }
        .background(shape.fill(LinearGradient(stops: [
            .init(color: aura.opacity(0.16), location: 0), .init(color: Theme.white(0.025), location: 0.45),
            .init(color: aura.opacity(0.1), location: 1),
        ], startPoint: .topLeading, endPoint: .bottomTrailing)))
        .background(shape.fill(Color.rgb(16, 16, 20, 0.86)))
        .clipShape(shape)
        .overlay(shape.strokeBorder(aura.opacity(0.26), lineWidth: 0.5))
        .overlay(alignment: .top) {
            LinearGradient(colors: [.clear, aura.opacity(0.55), .clear], startPoint: .leading, endPoint: .trailing).frame(height: 1)
        }
        .shadow(color: aura.opacity(0.22), radius: 40)
        .task(id: "\(artistId)-\(river.hideListened)") {
            await model.load(url: "/recommendations/artist/\(API.enc(artistId))?hide_listened=\(river.hideListened ? "1" : "0")")
        }
    }
}

private struct ArtistEqBars: View {
    let color: Color
    @State private var up = false
    var body: some View {
        HStack(alignment: .bottom, spacing: 2.5) {
            ForEach(0..<4, id: \.self) { i in
                Capsule().fill(color).frame(width: 2.5, height: 14)
                    .scaleEffect(y: up ? 1 : 0.35, anchor: .bottom)
                    .animation(.easeInOut(duration: 0.8 + Double(i) * 0.07).repeatForever().delay([0.15, 0, 0.3, 0.05][i]), value: up)
                    .shadow(color: color.opacity(0.7), radius: 3)
            }
        }
        .frame(height: 14)
        .onAppear { up = true }
    }
}

// MARK: Tracks tab

@MainActor
@Observable
private final class ArtistTracksModel {
    var tracks: [Track] = []
    var meta: [String: ArtistTrackMeta] = [:]
    var isLoading = true
    @ObservationIgnored private var key = ""

    private struct P: Decodable { var collection: [Lenient<Track>]? }
    private struct PM: Decodable { var collection: [Lenient<ArtistTrackMeta>]? }

    func load(_ url: String) async {
        guard url != key else { return }
        key = url
        isLoading = true
        guard let d = try? await API.shared.data("GET", url), key == url else {
            if key == url { tracks = []; isLoading = false }
            return
        }
        TrackExtrasIndex.shared.ingest(d)
        tracks = ((try? JSONDecoder().decode(P.self, from: d))?.collection ?? []).compactMap(\.value)
        var m: [String: ArtistTrackMeta] = [:]
        for x in ((try? JSONDecoder().decode(PM.self, from: d))?.collection ?? []).compactMap(\.value) {
            if let u = x.urn { m[u] = x }
        }
        meta = m
        isLoading = false
    }
}

private struct ArtistTracksTab: View {
    let artistId: String
    let role: String
    let aura: Color
    @Binding var sort: ArtistSort
    @Binding var view: ArtistView
    @State private var model = ArtistTracksModel()

    var body: some View {
        let years = view == .years
        let url = "/artists/\(API.enc(artistId))/tracks?role=\(role)&sort=\(years ? "recent" : sort.rawValue)&limit=\(years ? 200 : 80)"
        let wanted = model.tracks.filter { model.meta[$0.urn]?.availability == "wanted" }
        let available = model.tracks.filter { model.meta[$0.urn]?.availability != "wanted" }
        let buckets = years ? groupByYear(available) : []
        let yearsQueue = buckets.flatMap(\.1)
        let total = model.tracks.reduce(0) { $0 + $1.duration }
        let tagged = buckets.filter { $0.0 != nil }.count
        Group {
            if model.isLoading {
                TrackSpinner(size: 28, opacity: 0.2).frame(maxWidth: .infinity).padding(.vertical, 96)
            } else if model.tracks.isEmpty {
                ArtistEmpty(icon: "Music", text: role == "primary" ? L("artist.noTracks") : L("artist.noAppearances"))
            } else {
                VStack(alignment: .leading, spacing: 24) {
                    HStack {
                        HStack(spacing: 8) {
                            ArtistSegmented(options: [(ArtistSort.popular, L("artist.sortPopular"), nil), (.recent, L("artist.sortRecent"), nil)],
                                            selected: $sort, aura: aura)
                                .opacity(years ? 0.4 : 1).allowsHitTesting(!years)
                            ArtistSegmented(options: [(ArtistView.list, L("artist.viewList"), "ListMusic"), (.years, L("artist.viewYears"), "Calendar")],
                                            selected: $view, aura: aura)
                        }
                        Spacer()
                        HStack(spacing: 8) {
                            Text("\(fc(model.tracks.count)) · \(trackDur(total))".uppercased())
                            if years && tagged > 0 { Text("· \(tagged) Y").foregroundStyle(Theme.white(0.2)) }
                        }
                        .font(.ui(11, .bold)).tracking(2).monospacedDigit().foregroundStyle(Theme.white(0.3))
                    }
                    .padding(.horizontal, 4)

                    if !years && !available.isEmpty {
                        LazyVStack(spacing: 4) {
                            ForEach(Array(available.enumerated()), id: \.element.urn) { i, t in
                                ThemedTrackRow(track: t, index: i, queue: available)
                            }
                        }
                    }
                    if years && !buckets.isEmpty {
                        VStack(alignment: .leading, spacing: 40) {
                            ForEach(Array(buckets.enumerated()), id: \.offset) { _, b in
                                HStack(alignment: .top, spacing: 32) {
                                    ArtistYearMarker(year: b.0, caption: "\(b.0 != nil ? L("artist.releaseYear") : L("artist.unknownYear")) · \(b.1.count) · \(trackDur(b.1.reduce(0) { $0 + $1.duration }))", aura: aura)
                                    VStack(spacing: 4) {
                                        ForEach(Array(b.1.enumerated()), id: \.element.urn) { i, t in
                                            ThemedTrackRow(track: t, index: i, queue: yearsQueue)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    if !wanted.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 12) {
                                Text(L("artist.comingSoon").uppercased()).font(.ui(10, .bold)).tracking(2.2).foregroundStyle(.white)
                                    .padding(.horizontal, 12).padding(.vertical, 4)
                                    .background(Capsule().fill(aura.opacity(0.16)))
                                    .overlay(Capsule().strokeBorder(aura.opacity(0.3), lineWidth: 1))
                                Text(fc(wanted.count)).font(.ui(11)).monospacedDigit().foregroundStyle(Theme.white(0.3))
                                Rectangle().fill(Theme.white(0.05)).frame(height: 1)
                            }
                            .padding(.horizontal, 8)
                            VStack(spacing: 4) {
                                ForEach(Array(wanted.prefix(100).enumerated()), id: \.element.urn) { i, t in
                                    ArtistWantedRow(track: t, index: i, year: model.meta[t.urn]?.releaseYear)
                                }
                            }
                        }
                        .padding(.top, 16)
                    }
                }
            }
        }
        .task(id: url) { await model.load(url) }
    }

    private func groupByYear(_ tracks: [Track]) -> [(Int?, [Track])] {
        var map: [Int: [Track]] = [:]
        var unknown: [Track] = []
        for t in tracks {
            if let y = model.meta[t.urn]?.releaseYear, y > 1900 { map[y, default: []].append(t) } else { unknown.append(t) }
        }
        func byDate(_ a: Track, _ b: Track) -> Bool {
            let da = model.meta[a.urn]?.releaseDate, db = model.meta[b.urn]?.releaseDate
            if let da, let db { return da > db }
            return da != nil && db == nil
        }
        var out: [(Int?, [Track])] = map.keys.sorted(by: >).map { ($0, map[$0]!.sorted(by: byDate)) }
        if !unknown.isEmpty { out.append((nil, unknown.sorted(by: byDate))) }
        return out
    }
}

/// Sort / view toggles — p-1 rounded group, aura-tinted active pill.
private struct ArtistSegmented<T: Hashable>: View {
    let options: [(T, String, String?)]
    @Binding var selected: T
    let aura: Color

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.0) { id, label, icon in
                ArtistSegment(label: label, icon: icon, active: id == selected, aura: aura) { selected = id }
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.white(0.03)))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.white(0.06), lineWidth: 1))
    }
}

private struct ArtistSegment: View {
    let label: String
    let icon: String?
    let active: Bool
    let aura: Color
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Icon(icon, size: 13) }
                Text(label).font(.ui(12, .semibold))
            }
            .foregroundStyle(active ? .white : hover ? Theme.white(0.7) : Theme.white(0.4))
            .padding(.horizontal, icon == nil ? 16 : 12).frame(height: 32)
            .background {
                if active {
                    RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                        .fill(LinearGradient(colors: [aura.opacity(0.22), aura.opacity(0.06)], startPoint: .top, endPoint: .bottom))
                        .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(aura.opacity(0.35), lineWidth: 1))
                        .shadow(color: aura.opacity(0.2), radius: 6, y: 4)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

/// Year marker shared by tracks-by-year and albums timeline.
private struct ArtistYearMarker: View {
    let year: Int?
    let caption: String
    let aura: Color
    var body: some View {
        let size = min(80, max(48, scViewportWidth() * 0.07))
        VStack(alignment: .trailing, spacing: 4) {
            Text(year.map(String.init) ?? "∞")
                .font(.system(size: size, weight: .black)).monospacedDigit().tracking(-0.025 * size)
                .foregroundStyle(LinearGradient(colors: [aura.opacity(0.95), aura.opacity(0.4)], startPoint: .top, endPoint: .bottom))
                .shadow(color: aura.opacity(0.35), radius: 12, y: 4)
                .lineLimit(1).fixedSize()
            Text(caption.uppercased()).font(.ui(10, .bold)).tracking(2.2).foregroundStyle(Theme.white(0.3))
                .lineLimit(1).fixedSize()
        }
        .frame(width: 200, alignment: .trailing)
    }
}

private struct ArtistWantedRow: View {
    let track: Track
    let index: Int
    let year: Int?
    var body: some View {
        HStack(spacing: 16) {
            Text("\(index + 1)").font(.ui(12, .semibold)).monospacedDigit().foregroundStyle(Theme.white(0.2)).frame(width: 40, height: 40)
            Icon("Music", size: 16).foregroundStyle(Theme.white(0.2))
                .frame(width: 48, height: 48)
                .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.white(0.03)))
                .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.white(0.06), lineWidth: 1))
            VStack(alignment: .leading, spacing: 0) {
                Text(track.displayTitle).font(.ui(13, .medium)).foregroundStyle(Theme.white(0.55)).lineLimit(1)
                Text(track.artistDisplay.primary).font(.ui(11)).foregroundStyle(Theme.white(0.25)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            TrackStatusBadges(meta: track.scdMeta)
            if let year { Text(String(year)).font(.ui(11)).monospacedDigit().foregroundStyle(Theme.white(0.25)) }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.white(0.015)))
        .opacity(0.5)
    }
}

private struct ArtistEmpty: View {
    let icon: String
    let text: String
    var body: some View {
        VStack(spacing: 16) {
            Icon(icon, size: 24).foregroundStyle(Theme.white(0.15))
                .frame(width: 64, height: 64)
                .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.white(0.03)))
                .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.white(0.06), lineWidth: 0.5))
            Text(text).font(.ui(14)).foregroundStyle(Theme.white(0.3))
        }
        .frame(maxWidth: .infinity).padding(.vertical, 96)
    }
}

// MARK: Covers tab

private struct ArtistCoversTab: View {
    let artistId: String
    @State private var model = ArtistTracksModel()
    var body: some View {
        Group {
            if model.isLoading {
                TrackSpinner(size: 20, opacity: 0.4).frame(maxWidth: .infinity).padding(.vertical, 48)
            } else if model.tracks.isEmpty {
                VStack(spacing: 12) {
                    Icon("Music", size: 28).foregroundStyle(Theme.white(0.15))
                    Text(L("artist.noCovers")).font(.ui(13)).foregroundStyle(Theme.white(0.3))
                }
                .frame(maxWidth: .infinity).padding(.vertical, 64)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(Array(model.tracks.enumerated()), id: \.element.urn) { i, t in
                        ThemedTrackRow(track: t, index: i, queue: model.tracks).padding(.vertical, 2)
                    }
                }
            }
        }
        .task(id: artistId) { await model.load("/artists/\(API.enc(artistId))/covers?limit=80") }
    }
}

// MARK: Albums tab

private struct ArtistAlbumsTab: View {
    let artistId: String
    let aura: Color
    @State private var items: [ArtistAlbum] = []
    @State private var loading = true

    var body: some View {
        Group {
            if loading {
                TrackSpinner(size: 28, opacity: 0.2).frame(maxWidth: .infinity).padding(.vertical, 96)
            } else if items.isEmpty {
                ArtistEmpty(icon: "Disc3", text: L("artist.noAlbums"))
            } else {
                let cols = scViewportWidth() >= 1024 ? 5 : scViewportWidth() >= 768 ? 4 : scViewportWidth() >= 640 ? 3 : 2
                VStack(alignment: .leading, spacing: 48) {
                    ForEach(Array(buckets.enumerated()), id: \.offset) { _, b in
                        HStack(alignment: .top, spacing: 32) {
                            ArtistYearMarker(year: b.0, caption: "\(b.0 != nil ? L("artist.releaseYear") : L("artist.unknownYear")) · \(b.1.count)", aura: aura)
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 20, alignment: .top), count: cols), spacing: 20) {
                                ForEach(b.1) { ArtistAlbumCard(album: $0, aura: aura) }
                            }
                        }
                    }
                }
                .padding(.vertical, 8)
            }
        }
        .task(id: artistId) {
            loading = true
            items = (try? await API.shared.get("/artists/\(API.enc(artistId))/albums", as: [Lenient<ArtistAlbum>].self))?.compactMap(\.value) ?? []
            loading = false
        }
    }

    private var buckets: [(Int?, [ArtistAlbum])] {
        var map: [Int: [ArtistAlbum]] = [:]
        var unknown: [ArtistAlbum] = []
        for a in items { if let y = a.releaseYear { map[y, default: []].append(a) } else { unknown.append(a) } }
        var out: [(Int?, [ArtistAlbum])] = map.keys.sorted(by: >).map { ($0, map[$0]!) }
        if !unknown.isEmpty { out.append((nil, unknown)) }
        return out
    }
}

private struct ArtistAlbumCard: View {
    let album: ArtistAlbum
    let aura: Color
    @State private var hover = false
    var body: some View {
        let kind = album.type.lowercased()
        let kindLabel = L("artist.kind.\(kind)", fallback: kind)
        let shape = RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
        Button { Router.shared.go(.album(album.id)) } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .topLeading) {
                    LinearGradient(colors: [aura.opacity(0.22), Theme.white(0.04)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    if album.coverUrl != nil {
                        ArtworkImage(url: album.coverUrl, size: "t500x500") { Color.clear }
                            .scaleEffect(hover ? 1.1 : 1)
                    } else {
                        Icon("Disc3", size: 40).foregroundStyle(Theme.white(0.15)).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    Text(kindLabel.uppercased()).font(.ui(9, .bold)).tracking(1.6).foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Capsule().fill(Color.black.opacity(0.55)))
                        .overlay(Capsule().strokeBorder(Theme.white(0.12), lineWidth: 0.5))
                        .padding(8)
                }
                .aspectRatio(1, contentMode: .fit)
                .clipShape(shape)
                .overlay(shape.strokeBorder(Theme.white(0.08), lineWidth: 0.5))
                VStack(alignment: .leading, spacing: 0) {
                    Text(album.title).font(.ui(13, .semibold)).foregroundStyle(hover ? .white : Theme.white(0.9)).lineLimit(1)
                    Text((album.role == "primary" ? kindLabel : L("artist.featured")) + (album.releaseYear.map { " · \($0)" } ?? ""))
                        .font(.ui(11)).foregroundStyle(Theme.white(0.35)).lineLimit(1)
                }
                .padding(.horizontal, 4)
            }
            .padding(12)
            .background(shape.fill(Theme.white(0.03)))
            .overlay(shape.strokeBorder(Theme.white(0.06), lineWidth: 0.5))
            .scaleEffect(hover ? 1.03 : 1)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.5)) { hover = h } }
    }
}

// MARK: Related tab

private struct ArtistRelatedTab: View {
    let related: [RelatedArtist]
    let aura: Color
    var body: some View {
        if related.isEmpty {
            ArtistEmpty(icon: "Users", text: L("artist.noRelated"))
        } else {
            let vw = scViewportWidth()
            let cols = vw >= 1280 ? 6 : vw >= 1024 ? 5 : vw >= 768 ? 4 : vw >= 640 ? 3 : 2
            let maxW = max(related.map(\.weight).max() ?? 1, 1)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 20, alignment: .top), count: cols), spacing: 20) {
                ForEach(related) { ArtistRelatedCard(item: $0, aura: aura, maxWeight: maxW) }
            }
        }
    }
}

private struct ArtistRelatedCard: View {
    let item: RelatedArtist
    let aura: Color
    let maxWeight: Double
    @State private var hover = false
    var body: some View {
        let pct = max(0.08, min(1, item.weight / maxWeight))
        let shape = RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
        Button { Router.shared.go(.artist(item.id)) } label: {
            VStack(spacing: 12) {
                UserAvatar(url: item.avatarUrl, size: 80)
                    .overlay(Circle().strokeBorder(Theme.white(hover ? 0.3 : 0.1), lineWidth: 2))
                    .shadow(color: aura.opacity(0.25), radius: 15, y: 12)
                VStack(spacing: 2) {
                    Text(item.name).font(.ui(13, .semibold)).foregroundStyle(Theme.white(0.9)).lineLimit(1)
                    if let c = item.country {
                        HStack(spacing: 4) { Icon("Globe", size: 9); Text(c) }
                            .font(.ui(10)).foregroundStyle(Theme.white(0.35))
                    }
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.white(0.04))
                        Capsule().fill(LinearGradient(colors: [aura, aura.opacity(0.3)], startPoint: .leading, endPoint: .trailing))
                            .frame(width: g.size.width * pct)
                            .shadow(color: aura.opacity(0.5), radius: 5)
                    }
                }
                .frame(height: 4)
                Text("\(L("artist.affinity")) \(Int((pct * 100).rounded()))%".uppercased())
                    .font(.ui(9, .bold)).tracking(2).foregroundStyle(Theme.white(0.3))
            }
            .padding(20)
            .frame(maxWidth: .infinity)
            .background {
                ZStack(alignment: .top) {
                    shape.fill(Theme.white(0.03))
                    RadialGradient(colors: [aura.opacity(0.4), .clear], center: .center, startRadius: 0, endRadius: 90)
                        .frame(height: 176).offset(y: -80).blur(radius: 40)
                        .opacity(hover ? 0.9 : 0.5)
                }
                .clipShape(shape)
            }
            .overlay(shape.strokeBorder(Theme.white(0.06), lineWidth: 0.5))
            .scaleEffect(hover ? 1.03 : 1)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.5)) { hover = h } }
    }
}

// MARK: About tab

private struct ArtistAboutTab: View {
    let artist: ArtistDetail
    let aura: Color

    var body: some View {
        let lg = scViewportWidth() >= 1024
        let layout = lg ? AnyLayout(HStackLayout(alignment: .top, spacing: 24)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 24))
        layout {
            bio.frame(maxWidth: .infinity, alignment: .topLeading)
                .layoutPriority(2)
            side.frame(width: lg ? nil : nil)
                .frame(maxWidth: lg ? 360 : .infinity, alignment: .topLeading)
        }
        .padding(.vertical, 8)
    }

    private var bio: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Icon("MicVocal", size: 11)
                Text(L("artist.aboutTitle").uppercased())
            }
            .font(.ui(10, .bold)).tracking(2.2).foregroundStyle(Theme.white(0.4))
            .padding(.bottom, 16)
            if let b = artist.bio {
                Text(b).font(.ui(15)).foregroundStyle(Theme.white(0.75)).lineSpacing(5).textSelection(.enabled)
            } else {
                Text(L("artist.noBio")).font(.ui(13)).italic().foregroundStyle(Theme.white(0.3))
            }
            TrackFlowLayout(spacing: 8, lineSpacing: 8) {
                if let c = artist.country { AboutStat(icon: "Globe", iconColor: Theme.white(0.45), label: L("artist.country"), value: c) }
                AboutStat(icon: "Check", iconColor: Color(hex: "#34d399")!, label: L("artist.confidence"), value: "\(Int((artist.confidence * 100).rounded()))%")
            }
            .padding(.top, 24)
        }
        .padding(28)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(LinearGradient(colors: [Theme.white(0.05), Theme.white(0.02)], startPoint: .topLeading, endPoint: .bottomTrailing)))
        .overlay(shape.strokeBorder(Theme.white(0.07), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.3), radius: 30, y: 20)
    }

    private var side: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
        return VStack(alignment: .leading, spacing: 24) {
            if !artist.scAccounts.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        UserIcon(name: "Cloud", size: 11)
                        Text(L("artist.scAccounts").uppercased())
                    }
                    .font(.ui(10, .bold)).tracking(2.2).foregroundStyle(Color(hex: "#fdba74")!.opacity(0.8))
                    VStack(spacing: 8) {
                        ForEach(artist.scAccounts, id: \.scUserId) { AboutScAccountRow(account: $0) }
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(shape.fill(LinearGradient(colors: [Color.rgb(255, 85, 0, 0.08), Theme.white(0.02)], startPoint: .topLeading, endPoint: .bottomTrailing)))
                .overlay(shape.strokeBorder(Color.rgb(255, 85, 0, 0.18), lineWidth: 0.5))
            }
            if !artist.socials.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text(L("artist.links").uppercased()).font(.ui(10, .bold)).tracking(2.2).foregroundStyle(Theme.white(0.4))
                    VStack(spacing: 4) {
                        ForEach(artist.socials, id: \.url) { AboutSocialRow(social: $0, aura: aura) }
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(shape.fill(Theme.white(0.03)))
                .overlay(shape.strokeBorder(Theme.white(0.06), lineWidth: 0.5))
            }
        }
    }
}

private struct AboutStat: View {
    let icon: String
    let iconColor: Color
    let label: String
    let value: String
    var body: some View {
        HStack(spacing: 8) {
            Icon(icon, size: 12).foregroundStyle(iconColor)
            Text(label.uppercased()).font(.ui(10, .semibold)).tracking(1.8).foregroundStyle(Theme.white(0.4))
            Text(value).font(.ui(11, .semibold)).foregroundStyle(Theme.white(0.85))
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Capsule().fill(Theme.white(0.04)))
        .overlay(Capsule().strokeBorder(Theme.white(0.08), lineWidth: 0.5))
    }
}

private struct AboutScAccountRow: View {
    let account: ArtistScAccount
    @State private var hover = false
    var body: some View {
        let label = account.role == "main" ? L("artist.mainAccount") : account.role == "demo" ? L("artist.demoAccount") : account.role
        Button { Router.shared.go(.user("soundcloud:users:\(account.scUserId)")) } label: {
            HStack(spacing: 12) {
                UserIcon(name: "Cloud", size: 14).foregroundStyle(Color(hex: "#fdba74")!)
                    .frame(width: 28, height: 28)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.white(0.04)))
                VStack(alignment: .leading, spacing: 0) {
                    Text(label).font(.ui(12, .semibold)).foregroundStyle(Theme.white(0.85)).lineLimit(1)
                    Text("ID \(account.scUserId)").font(.ui(10)).monospacedDigit().foregroundStyle(Theme.white(0.35)).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if account.verified { Icon("Check", size: 12).foregroundStyle(Color(hex: "#34d399")!) }
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Color.rgb(255, 85, 0, 0.08)))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Color.rgb(255, 85, 0, 0.16), lineWidth: 0.5))
            .scaleEffect(hover ? 1.02 : 1)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.2)) { hover = h } }
    }
}

private struct AboutSocialRow: View {
    let social: ArtistSocial
    let aura: Color
    @State private var hover = false
    var body: some View {
        Button { if let u = URL(string: social.url) { NSWorkspace.shared.open(u) } } label: {
            HStack(spacing: 12) {
                UserIcon(name: ArtistSocials.icon(social.kind), size: 13)
                    .foregroundStyle(hover ? .white : Theme.white(0.45))
                    .frame(width: 24, height: 24)
                Text(ArtistSocials.label(social.kind)).font(.ui(12, .medium)).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(social.source.uppercased()).font(.ui(9, .bold)).tracking(1.6).foregroundStyle(Theme.white(0.2))
            }
            .foregroundStyle(hover ? .white : Theme.white(0.7))
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(hover ? Theme.white(0.04) : .clear))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(hover ? aura.opacity(0.3) : .clear, lineWidth: 0.5))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}
