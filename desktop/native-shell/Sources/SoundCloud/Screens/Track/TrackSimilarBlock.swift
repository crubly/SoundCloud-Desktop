import SwiftUI

// `components/music/soundwave/similar-block.tsx` (SoundWaveSimilarBlock) +
// `cluster/ClusterHeader.tsx`, `ClusterRow`, `NeighborsRow`, `SkeletonState`.

@MainActor
@Observable
final class TrackSimilarModel {
    var clusters: [HomeCluster] = []
    var allTracks: [Track] = []
    var isLoading = true

    private struct DTO: Decodable {
        var id: String
        var trackIds: [String]
        var neighbors: [HomeNeighbor]?
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyCodingKey.self)
            id = c.str("id") ?? ""
            var ids: [String] = []
            if var arr = try? c.nestedUnkeyedContainer(forKey: AnyCodingKey("track_ids")) {
                while !arr.isAtEnd {
                    if let s = try? arr.decode(String.self) { ids.append(s) }
                    else if let i = try? arr.decode(Int64.self) { ids.append(String(i)) }
                    else { _ = try? arr.decode(Lenient<String>.self) }
                }
            }
            trackIds = ids
            neighbors = (try? c.decodeIfPresent([Lenient<HomeNeighbor>].self, forKey: AnyCodingKey("neighbors")))?.compactMap(\.value)
        }
    }

    private struct Response: Decodable { var clusters: [Lenient<DTO>]? }

    /// `useClusterWave` + `fetchAndHydrate` on `/recommendations/similar/{id}`.
    func load(trackId: String, hideListened: Bool) async {
        await load(url: "/recommendations/similar/\(API.enc(trackId))?hide_listened=\(hideListened ? "1" : "0")")
    }

    func load(url: String) async {
        isLoading = true
        let dto: Response = (try? await API.shared.get(url)) ?? Response(clusters: [])
        let raw = (dto.clusters ?? []).compactMap(\.value)
        var ids: [String] = []
        var seen = Set<String>()
        for c in raw { for id in c.trackIds where seen.insert(id).inserted { ids.append(id) } }
        let byId = ids.isEmpty ? [:] : await HomeRiverModel.hydrate(ids)
        var out: [HomeCluster] = []
        for c in raw where HomeRiverModel.knownIds.contains(c.id) {
            let tracks = c.trackIds.compactMap { byId[$0] }
            if tracks.isEmpty { continue }
            let nb = c.neighbors?.filter { byId[$0.trackId] != nil }
            out.append(HomeCluster(id: c.id, tracks: tracks, neighbors: (nb?.isEmpty ?? true) ? nil : nb))
        }
        var all: [Track] = []
        var seenUrn = Set<String>()
        var cursors = Array(repeating: 0, count: out.count)
        var advanced = true
        while advanced {
            advanced = false
            for ci in out.indices {
                while cursors[ci] < out[ci].tracks.count {
                    let t = out[ci].tracks[cursors[ci]]
                    cursors[ci] += 1
                    if seenUrn.insert(t.urn).inserted { all.append(t); advanced = true; break }
                }
            }
        }
        clusters = out
        allTracks = all
        isLoading = false
    }
}

struct TrackSimilarBlock: View {
    let trackUrn: String
    @State private var model = TrackSimilarModel()
    @State private var river = HomeRiverModel.shared

    private static let order = ["wave", "same_artist", "same_vibe", "featured_with", "fans_also"]
    private static let icon: [String: String] = [
        "wave": "AudioLines", "same_artist": "Disc3", "same_vibe": "AudioLines",
        "featured_with": "Compass", "fans_also": "Headphones",
    ]

    var body: some View {
        let trackId = trackUrn.split(separator: ":").last.map(String.init) ?? ""
        let ordered = Self.order.compactMap { id in model.clusters.first { $0.id == id } }
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text(L("soundwave.similar.title")).font(.ui(16, .semibold)).foregroundStyle(Theme.white(0.9))
                Spacer()
                if !model.allTracks.isEmpty {
                    SimilarPlayAll {
                        PlayerStore.shared.play(model.allTracks[0], queue: model.allTracks)
                    }
                }
            }
            if model.isLoading {
                SimilarSkeleton()
            } else if ordered.isEmpty {
                Text(L("soundwave.similar.emptyDesc")).font(.ui(14)).foregroundStyle(Theme.white(0.6))
            } else {
                VStack(alignment: .leading, spacing: 24) {
                    ForEach(Array(ordered.enumerated()), id: \.element.id) { idx, c in
                        if c.id == "featured_with", c.neighbors != nil {
                            if !c.pairs.isEmpty {
                                VStack(alignment: .leading, spacing: 14) {
                                    ClusterHeaderView(icon: Self.icon[c.id] ?? "AudioLines",
                                                      title: L("soundwave.similar.cluster.\(c.id)"),
                                                      description: L("soundwave.similar.cluster.\(c.id)Desc"), index: idx)
                                    HomeNeighborsRow(cluster: c, model: river)
                                }
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 14) {
                                ClusterHeaderView(icon: Self.icon[c.id] ?? "AudioLines",
                                                  title: L("soundwave.similar.cluster.\(c.id)"),
                                                  description: L("soundwave.similar.cluster.\(c.id)Desc"), index: idx)
                                HorizontalScroll {
                                    ForEach(c.tracks) { t in TrackCard(track: t, queue: c.tracks).frame(width: 168) }
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Color(hex: "#151517")!))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.white(0.07)))
        .task(id: "\(trackId)-\(river.hideListened)") {
            guard !trackId.isEmpty else { return }
            await model.load(trackId: trackId, hideListened: river.hideListened)
        }
    }
}

/// h-9 rounded-md bg-[#f3f3f3] px-3 text-xs semibold #111 + play 14.
private struct SimilarPlayAll: View {
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Icon("Play", size: 14, filled: true)
                Text(L("soundwave.similar.playAll")).font(.ui(12, .semibold))
            }
            .padding(.horizontal, 12).frame(height: 36)
            .foregroundStyle(Color(hex: "#111111")!)
            .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(hover ? .white : Color(hex: "#f3f3f3")!))
        }
        .buttonStyle(PressScale(scale: 0.98))
        .onHover { hover = $0 }
    }
}

/// `ClusterSkeletonState rows=2 itemsPerRow=6`
private struct SimilarSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            ForEach(0..<2, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        HomeSkeleton(radius: Theme.radius).frame(width: 24, height: 24)
                        HomeSkeleton(radius: 6).frame(width: 128, height: 16)
                    }
                    .padding(.leading, 4)
                    HStack(spacing: 12) {
                        ForEach(0..<6, id: \.self) { _ in
                            VStack(alignment: .leading, spacing: 0) {
                                HomeSkeleton(radius: Theme.radius).aspectRatio(1, contentMode: .fit)
                                HomeSkeleton(radius: 6).frame(width: 120, height: 12).padding(.top, 10)
                                HomeSkeleton(radius: 6).frame(width: 80, height: 10).padding(.top, 6)
                            }
                            .frame(width: 160)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .clipped()
                }
            }
        }
    }
}

/// `ClusterHeader` — accent-tinted 36px tile w/ index badge, title, desc, fade line.
struct ClusterHeaderView: View {
    let icon: String
    let title: String
    let description: String
    let index: Int
    @Environment(\.accent) private var accent

    var body: some View {
        HStack(alignment: .bottom, spacing: 16) {
            Icon(icon, size: 14).foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                    .fill(LinearGradient(colors: [accent.opacity(0.55), accent.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing)))
                .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(accent.opacity(0.4), lineWidth: 0.5))
                .overlay(alignment: .topTrailing) {
                    Text("\(index + 1)").font(.ui(9, .black)).monospacedDigit().foregroundStyle(Theme.white(0.85))
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(Color.black.opacity(0.55)))
                        .overlay(Circle().strokeBorder(accent.opacity(0.45), lineWidth: 0.5))
                        .offset(x: 4, y: -4)
                }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.ui(16, .black)).tracking(-0.4).foregroundStyle(.white)
                Text(description).font(.ui(11.5)).foregroundStyle(Theme.white(0.45)).lineLimit(2)
            }
            .fixedSize(horizontal: false, vertical: true)
            LinearGradient(colors: [accent.opacity(0.35), .clear], startPoint: .leading, endPoint: .trailing)
                .frame(height: 1)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 6)
        }
        .padding(.leading, 4)
    }
}
