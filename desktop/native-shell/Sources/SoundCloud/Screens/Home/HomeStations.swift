import SwiftUI

// `river/WaveSchedule.tsx`, `river/stations.tsx`, `river/ArtistWire.tsx`,
// `cluster/NeighborsRow.tsx` + `NeighborCard.tsx`, `cluster/ClusterRow.tsx`,
// `river/ArchiveStation.tsx`.

private func homeIsFresh(_ t: Track) -> Bool {
    guard let d = homeParseDate(t.createdAt) else { return false }
    return Date().timeIntervalSince(d) < 14 * 24 * 3600
}

func homeParseDate(_ s: String?) -> Date? {
    guard let s, !s.isEmpty else { return nil }
    let iso = ISO8601DateFormatter()
    if let d = iso.date(from: s) { return d }
    iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = iso.date(from: s) { return d }
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy/MM/dd HH:mm:ss Z"
    return f.date(from: s)
}

private func homeRelDate(_ t: Track) -> String? {
    guard let d = homeParseDate(t.createdAt) else { return nil }
    let days = Int(floor(Date().timeIntervalSince(d) / 86_400))
    if days <= 0 { return L("soundwave.river.relToday") }
    if days == 1 { return L("soundwave.river.relYesterday") }
    let f = DateFormatter()
    f.locale = Locale(identifier: Localizer.shared.language)
    f.setLocalizedDateFormatFromTemplate("d MMM")
    return f.string(from: d)
}

// MARK: ScheduleRow / WaveSchedule

struct HomeScheduleRow: View {
    let track: Track
    let index: Int
    let queue: [Track]
    var leading: String?
    @State private var player = PlayerStore.shared
    @State private var likes = LikesStore.shared
    @State private var hover = false

    var body: some View {
        let accent = HomeAccent.current
        let playing = HomeTrackPlay.isPlaying(track)
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        HStack(spacing: 14) {
            Text(leading ?? String(format: "%02d", index + 1))
                .font(.system(size: 11, design: .monospaced)).monospacedDigit()
                .lineLimit(1).truncationMode(.tail)
                .foregroundStyle(playing ? accent.hover : Theme.white(0.3))
                .frame(width: leading != nil ? 48 : 28, alignment: .trailing)

            Button { HomeTrackPlay.toggle(track, queue: queue) } label: {
                ZStack {
                    ArtworkImage(track.artworkUrl, size: "t200x200")
                    Color.black.opacity(0.45).opacity(hover ? 1 : 0)
                    Icon(playing ? "Pause" : "Play", size: 12, filled: true)
                        .foregroundStyle(.white)
                        .offset(x: playing ? 0 : 0.5)
                        .opacity(hover ? 1 : 0)
                }
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.white(0.08)))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(track.title)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 8) {
                    Text(track.title)
                        .font(.ui(13.5, .medium))
                        .foregroundStyle(Theme.white(0.88))
                        .lineLimit(1)
                    if playing {
                        if HomePerf.idleAnim {
                            HomeEqBars(width: 2.5, height: 11, spacing: 2, radius: 1, duration: 0.8, delays: [-0.2, -0.5, -0.05])
                        }
                    } else if homeIsFresh(track) {
                        Text(L("soundwave.river.freshBadge"))
                            .font(.ui(9, .bold)).tracking(0.9)
                            .foregroundStyle(Color(hex: "#a7f3d0")!.opacity(0.9))
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(RoundedRectangle(cornerRadius: 5).fill(Color(hex: "#34d399")!.opacity(0.1)))
                            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color(hex: "#34d399")!.opacity(0.3)))
                            .fixedSize()
                    }
                }
                Text(track.artistName)
                    .font(.ui(12))
                    .foregroundStyle(Theme.white(0.4))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HomeLikeButton(track: track).opacity(hover ? 1 : 0)

            Text(homeDur(track.duration))
                .font(.system(size: 11.5, design: .monospaced)).monospacedDigit()
                .foregroundStyle(Theme.white(0.3))
                .frame(width: 36, alignment: .trailing)
        }
        .padding(.vertical, 8)
        .padding(.leading, 10)
        .padding(.trailing, 12)
        .background(shape.fill(playing ? accent.glow : hover ? Theme.white(0.035) : .clear))
        .overlay(shape.strokeBorder(playing ? accent.glow : hover ? Theme.white(0.06) : .clear, lineWidth: 1))
        .overlay(alignment: .leading) {
            if playing {
                RoundedRectangle(cornerRadius: 2).fill(accent.color).frame(width: 2.5).padding(.vertical, 10)
            }
        }
        .contentShape(shape)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .contextMenu { TrackContextMenu(track: track) }
    }
}

/// `LikeButton` (row variant): heart, filled accent when liked.
struct HomeLikeButton: View {
    let track: Track
    @State private var likes = LikesStore.shared
    @State private var hover = false

    var body: some View {
        let liked = likes.isLiked(track.urn)
        Button { likes.toggle(track) } label: {
            Icon("Heart", size: 15, fillAndStroke: liked)
                .foregroundStyle(liked ? HomeAccent.current.color : Theme.white(hover ? 0.8 : 0.4))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(scale: 0.85))
        .onHover { hover = $0 }
    }
}

struct HomeWaveSchedule: View {
    let tracks: [Track]
    let twoColumns: Bool

    var body: some View {
        let items = Array(tracks.prefix(10))
        if twoColumns {
            Grid(horizontalSpacing: 28, verticalSpacing: 6) {
                ForEach(0..<((items.count + 1) / 2), id: \.self) { r in
                    GridRow {
                        HomeScheduleRow(track: items[r * 2], index: r * 2, queue: tracks)
                        if r * 2 + 1 < items.count {
                            HomeScheduleRow(track: items[r * 2 + 1], index: r * 2 + 1, queue: tracks)
                        } else {
                            Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                        }
                    }
                }
            }
        } else {
            VStack(spacing: 6) {
                ForEach(Array(items.enumerated()), id: \.element.urn) { i, t in
                    HomeScheduleRow(track: t, index: i, queue: tracks)
                }
            }
        }
    }
}

// MARK: stations

struct HomeReleaseBrook: View {
    let tracks: [Track]
    var body: some View {
        let items = Array(tracks.prefix(6))
        VStack(spacing: 4) {
            ForEach(Array(items.enumerated()), id: \.element.urn) { i, t in
                HomeScheduleRow(track: t, index: i, queue: items, leading: homeRelDate(t) ?? "—")
            }
        }
    }
}

struct HomeVibeShelf: View {
    let tracks: [Track]
    var body: some View {
        let items = Array(tracks.prefix(18))
        HomeHScroll {
            ForEach(items) { t in
                let tone = HomeGenres.color(t.genre)
                VStack(alignment: .leading, spacing: 4) {
                    TrackCard(track: t, queue: items)
                        .padding(6)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(LinearGradient(stops: [
                                    .init(color: tone.color(), location: 0),
                                    .init(color: tone.color(0), location: 0.72),
                                ], startPoint: .top, endPoint: .bottom))
                                .opacity(0.13)
                                .allowsHitTesting(false)
                        )
                    if let g = t.genre, !g.isEmpty {
                        HStack(spacing: 6) {
                            Circle().fill(tone.color()).frame(width: 6, height: 6)
                            Text(g).lineLimit(1)
                        }
                        .font(.ui(10.5))
                        .foregroundStyle(Theme.white(0.35))
                        .padding(.leading, 8)
                    }
                }
                .frame(width: 176)
            }
        }
    }
}

struct HomeDeepShelf: View {
    let tracks: [Track]
    @State private var hover = false
    var body: some View {
        let items = Array(tracks.prefix(18))
        HomeHScroll {
            ForEach(items) { t in TrackCard(track: t, queue: items).frame(width: 168) }
        }
        .opacity(hover ? 1 : 0.75)
        .saturation(hover ? 1 : 0.6)
        .onHover { h in withAnimation(.easeInOut(duration: 0.3)) { hover = h } }
    }
}

struct HomeClusterRow: View {
    let tracks: [Track]
    var cardWidth: CGFloat = 168
    var body: some View {
        HomeHScroll {
            ForEach(tracks) { t in TrackCard(track: t, queue: tracks).frame(width: cardWidth) }
        }
    }
}

// MARK: ArtistWire

struct HomeArtistWire: View {
    let cluster: HomeCluster
    let model: HomeRiverModel

    var body: some View {
        let pairs = cluster.pairs
        if !pairs.isEmpty {
            ZStack(alignment: .topLeading) {
                LinearGradient(stops: [
                    .init(color: .clear, location: 0), .init(color: Theme.white(0.2), location: 0.08),
                    .init(color: Theme.white(0.2), location: 0.92), .init(color: .clear, location: 1),
                ], startPoint: .leading, endPoint: .trailing)
                .frame(height: 1)
                .offset(y: 58)
                .allowsHitTesting(false)

                HomeHScroll(spacing: 28) {
                    ForEach(pairs, id: \.neighbor.artistId) { p in
                        HomeArtistWireItem(neighbor: p.neighbor, track: p.track, model: model)
                    }
                }
                .padding(.horizontal, 4)
                .padding(.top, 8)
                .padding(.bottom, 4)
            }
        }
    }
}

private struct HomeArtistWireItem: View {
    let neighbor: HomeNeighbor
    let track: Track
    let model: HomeRiverModel
    @State private var hover = false

    var body: some View {
        let accent = HomeAccent.current
        Button {
            Task {
                let q = await model.artistQueue(for: track)
                PlayerStore.shared.play(q.first ?? track, queue: q)
            }
        } label: {
            VStack(spacing: 10) {
                ZStack {
                    ArtworkImage(neighbor.avatarUrl, size: "t300x300")
                    Color.black.opacity(0.4).opacity(hover ? 1 : 0)
                    Icon("Play", size: 14, filled: true).foregroundStyle(.white).offset(x: 1).opacity(hover ? 1 : 0)
                }
                .frame(width: 92, height: 92)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(hover ? accent.color : Theme.white(0.14), lineWidth: hover ? 2 : 1).padding(hover ? -2 : -1))
                .shadow(color: hover ? accent.glow : .clear, radius: 12)
                .shadow(color: .black.opacity(0.45), radius: 14, y: 12)

                Text(neighbor.artistName)
                    .font(.ui(13, .semibold))
                    .foregroundStyle(Theme.white(0.85))
                    .lineLimit(1)

                HStack(spacing: 8) {
                    ArtworkImage(track.artworkUrl, size: "t200x200")
                        .frame(width: 28, height: 28)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.white(0.08)))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(track.title)
                            .font(.ui(10.5, .medium))
                            .foregroundStyle(Theme.white(hover ? 0.85 : 0.6))
                            .lineLimit(1)
                        Text(homeDur(track.duration))
                            .font(.system(size: 9.5, design: .monospaced)).monospacedDigit()
                            .foregroundStyle(Theme.white(0.3))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.white(hover ? 0.05 : 0.03)))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(hover ? accent.glow : Theme.white(0.06)))
            }
            .frame(width: 128)
            .offset(y: hover ? -4 : 0)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(neighbor.artistName) — \(track.title)")
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
    }
}

// MARK: NeighborsRow / NeighborCard

struct HomeNeighborsRow: View {
    let cluster: HomeCluster
    let model: HomeRiverModel
    var body: some View {
        HomeHScroll {
            ForEach(cluster.pairs, id: \.neighbor.artistId) { p in
                HomeNeighborCard(neighbor: p.neighbor, track: p.track, model: model).frame(width: 200)
            }
        }
    }
}

private struct HomeNeighborCard: View {
    let neighbor: HomeNeighbor
    let track: Track
    let model: HomeRiverModel
    @State private var player = PlayerStore.shared
    @State private var hover = false
    @State private var resolving = false
    @State private var showOverlay = false

    var body: some View {
        let accent = HomeAccent.current
        let isThis = player.currentTrack?.urn == track.urn
        let playing = isThis && player.isPlaying
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        Button {
            if playing { player.pause(); return }
            if isThis { player.resume(); return }
            guard !resolving else { return }
            resolving = true
            Task {
                let q = await model.artistQueue(for: track)
                player.play(track, queue: q.isEmpty ? [track] : q)
                resolving = false
            }
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .topLeading) {
                    ArtworkImage(track.artworkUrl, size: "t300x300")
                        .scaleEffect(hover ? 1.06 : 1)
                        .animation(Theme.ease(0.7), value: hover)
                    LinearGradient(stops: [
                        .init(color: accent.rgb.color(0.35), location: 0),
                        .init(color: .clear, location: 0.4),
                        .init(color: .black.opacity(0.55), location: 0.9),
                    ], startPoint: .top, endPoint: .bottom)
                    .allowsHitTesting(false)

                    // artist chip
                    HStack(spacing: 6) {
                        ArtworkImage(url: neighbor.avatarUrl, size: "t120x120") { accent.rgb.color(0.6) }
                            .frame(width: 22, height: 22)
                            .clipShape(Circle())
                            .overlay(Circle().strokeBorder(Theme.white(0.3)))
                        Text(neighbor.artistName).font(.ui(10.5, .bold)).foregroundStyle(.white).lineLimit(1)
                    }
                    .padding(.leading, 3).padding(.trailing, 10)
                    .frame(height: 28)
                    .background(Capsule().fill(Color.black.opacity(HomePerf.blur(14) > 0 ? 0.55 : 0.78)))
                    .overlay(Capsule().strokeBorder(accent.rgb.color(0.5), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.4), radius: 8, y: 6)
                    .padding(10)
                    .onTapGesture { Router.shared.go(.artist(neighbor.artistId)) }

                    Circle().fill(Theme.white(0.92)).frame(width: 44, height: 44)
                        .overlay {
                            if resolving { ProgressView().controlSize(.small).tint(.black) }
                            else { Icon(playing ? "Pause" : "Play", size: 14, filled: true).foregroundStyle(.black).offset(x: playing ? 0 : 1) }
                        }
                        .shadow(color: .black.opacity(0.45), radius: 18, y: 12)
                        .scaleEffect(hover ? 1.05 : 1)
                        .opacity(hover || showOverlay || resolving ? 1 : 0)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .aspectRatio(1, contentMode: .fit)
                .clipped()

                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title).font(.ui(12.5, .semibold)).foregroundStyle(Theme.white(0.95)).lineLimit(1)
                    Text(track.artistName).font(.ui(10.5)).foregroundStyle(Theme.white(0.4)).lineLimit(1)
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
            }
            .background(shape.fill(Theme.white(0.025)))
            .clipShape(shape)
            .overlay(shape.strokeBorder(accent.rgb.color(0.18), lineWidth: 0.5))
            .shadow(color: accent.glow, radius: 15)
            .shadow(color: .black.opacity(0.35), radius: 20, y: 18)
            .scaleEffect(hover ? 1.02 : 1)
            .contentShape(shape)
        }
        .buttonStyle(PressScale(scale: 0.99))
        .onHover { h in withAnimation(Theme.ease(0.5)) { hover = h } }
        .task(id: playing) {
            withAnimation(.easeOut(duration: 0.3)) { showOverlay = playing }
            guard playing else { return }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            withAnimation(.easeOut(duration: 0.3)) { showOverlay = false }
        }
    }
}

// MARK: ArchiveStation

struct HomeArchiveStation: View {
    let likedTracks: [Track]
    let model: HomeRiverModel

    var body: some View {
        let recommended = model.recommended
        if !likedTracks.isEmpty || model.discoverLoading || !recommended.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("soundwave.river.archiveTitle"))
                        .font(.ui(22, .bold)).tracking(-0.015 * 22)
                        .foregroundStyle(Theme.white(0.92))
                    Text(L("soundwave.river.archiveWhy"))
                        .font(.ui(13)).foregroundStyle(Theme.white(0.5))
                }
                .padding(.bottom, 20)
                VStack(alignment: .leading, spacing: 32) {
                    HomeSubShelf(index: "01", label: L("library.likedTracks"), loading: false, tracks: likedTracks)
                    HomeSubShelf(index: "02", label: L("home.recommended"), loading: model.discoverLoading, tracks: recommended)
                }
            }
            .padding(.top, 56)
        }
    }
}

private struct HomeSubShelf: View {
    let index: String
    let label: String
    let loading: Bool
    let tracks: [Track]

    var body: some View {
        if loading || !tracks.isEmpty {
            let items = HomePerf.mode == "beauty" ? tracks : Array(tracks.prefix(24))
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Text(index).font(.system(size: 10.5, design: .monospaced)).monospacedDigit().foregroundStyle(Theme.white(0.25))
                    Text(label.uppercased()).font(.ui(12, .semibold)).tracking(0.14 * 12).foregroundStyle(Theme.white(0.55))
                    Rectangle().fill(Theme.white(0.05)).frame(height: 1)
                }
                .padding(.leading, 4)
                HomeHScroll {
                    if loading {
                        ForEach(0..<8, id: \.self) { _ in
                            VStack(alignment: .leading, spacing: 0) {
                                HomeSkeleton().aspectRatio(1, contentMode: .fit)
                                HomeSkeleton(radius: 4).frame(width: 132, height: 16).padding(.top, 10)
                                HomeSkeleton(radius: 4).frame(width: 88, height: 12).padding(.top, 6)
                            }
                            .frame(width: 176)
                        }
                    } else {
                        ForEach(items) { t in TrackCard(track: t, queue: tracks).frame(width: 176) }
                    }
                }
            }
        }
    }
}
