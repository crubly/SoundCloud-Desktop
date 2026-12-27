import Foundation
import Observation
import SwiftUI

/// Port of `components/music/FloatingComments.tsx`: loads timed comments for
/// the current track, pushes them to Rust (`audio_set_comments_timeline`), and
/// renders floating pills above the now-playing dock whenever `comments:show` fires.
struct FloatingCommentPill: Identifiable, Equatable {
    let id: Int
    let body: String
    let timestampMs: Int
    let avatarUrl: String?
}

@MainActor
@Observable
final class FloatingCommentsModel {
    static let shared = FloatingCommentsModel()

    private(set) var pills: [FloatingCommentPill] = []

    @ObservationIgnored private var loadedUrn: String?
    @ObservationIgnored private var shownIds: Set<Int> = []
    @ObservationIgnored private var sub: CoreBridge.Subscription?

    func attach() {
        guard sub == nil else { return }
        sub = CoreBridge.shared.on("comments:show") { data in
            struct Ev: Decodable {
                var id: Int
                var body: String
                var timestampMs: Int
                var userAvatarUrl: String?
                enum CodingKeys: String, CodingKey {
                    case id, body
                    case timestampMs = "timestamp_ms"
                    case userAvatarUrl = "user_avatar_url"
                }
            }
            guard let ev = try? JSONDecoder().decode(Ev.self, from: data) else { return }
            MainActor.assumeIsolated {
                FloatingCommentsModel.shared.enqueue(
                    FloatingCommentPill(
                        id: ev.id,
                        body: ev.body,
                        timestampMs: ev.timestampMs,
                        avatarUrl: ev.userAvatarUrl
                    )
                )
            }
        }
    }

    func sync(urn: String?, enabled: Bool) async {
        guard enabled, let urn, !urn.isEmpty, !urn.hasPrefix("youtube:tracks:") else {
            clear()
            return
        }
        guard urn != loadedUrn else { return }
        loadedUrn = urn
        pills = []
        shownIds = []
        CoreBridge.shared.send("audio_clear_comments_timeline")

        struct PageResp: Decodable {
            var collection: [Lenient<LyricsComment>]?
            var hasMore: Bool?
            var page: Int?
            enum CodingKeys: String, CodingKey { case collection, page, hasMore = "has_more" }
        }

        var collected: [LyricsComment] = []
        var page = 1
        while page <= 4 {
            guard !Task.isCancelled, loadedUrn == urn else { return }
            guard let resp: PageResp = try? await API.shared.get("/tracks/\(API.enc(urn))/comments?limit=50&page=\(page)") else {
                break
            }
            collected += (resp.collection ?? []).compactMap(\.value)
            guard resp.hasMore == true else { break }
            page = (resp.page ?? page) + 1
        }
        guard !Task.isCancelled, loadedUrn == urn else { return }

        let timed = LyricsCommentsModel.timed(collected)
        let payload: [[String: Any]] = timed.map { c in
            [
                "id": c.id,
                "body": c.body,
                "timestampMs": c.timestamp ?? 0,
                "userAvatarUrl": c.avatarUrl as Any? ?? NSNull(),
            ]
        }
        CoreBridge.shared.send("audio_set_comments_timeline", ["comments": payload])
    }

    func clear() {
        loadedUrn = nil
        pills = []
        shownIds = []
        CoreBridge.shared.send("audio_clear_comments_timeline")
    }

    private func enqueue(_ pill: FloatingCommentPill) {
        guard SettingsStore.shared.floatingComments else { return }
        guard !shownIds.contains(pill.id), pills.count < 3 else { return }
        shownIds.insert(pill.id)
        withAnimation(.easeOut(duration: 0.25)) {
            pills.insert(pill, at: 0)
        }
        let pillId = pill.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.5) {
            MainActor.assumeIsolated {
                withAnimation(.easeOut(duration: 0.28)) {
                    FloatingCommentsModel.shared.pills.removeAll { $0.id == pillId }
                }
            }
        }
    }
}

struct FloatingCommentsOverlay: View {
    @State private var settings = SettingsStore.shared
    @State private var player = PlayerStore.shared
    @State private var model = FloatingCommentsModel.shared

    var body: some View {
        let enabled = settings.floatingComments
        let urn = player.currentTrack?.urn
        VStack(spacing: 8) {
            ForEach(model.pills) { pill in
                HStack(spacing: 10) {
                    ArtworkImage(pill.avatarUrl, size: "small")
                        .frame(width: 28, height: 28)
                        .clipShape(Circle())
                    Text(pill.body)
                        .font(.ui(13))
                        .foregroundStyle(Theme.white(0.85))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: 300, alignment: .leading)
                    Text(Self.formatTs(pill.timestampMs))
                        .font(.ui(11))
                        .monospacedDigit()
                        .foregroundStyle(Theme.white(0.35))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background {
                    let shape = Capsule()
                    if settings.perfMode == "light" {
                        shape.fill(Color.rgb(28, 28, 34, 0.92))
                    } else {
                        ZStack {
                            VisualEffect(material: .hudWindow, blending: .withinWindow)
                            Theme.white(0.08)
                        }
                        .clipShape(shape)
                    }
                }
                .overlay(Capsule().strokeBorder(Theme.white(0.1), lineWidth: 1))
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .allowsHitTesting(false)
        .onAppear { model.attach() }
        .task(id: "\(enabled)|\(urn ?? "")") {
            await model.sync(urn: urn, enabled: enabled)
        }
    }

    private static func formatTs(_ ms: Int) -> String {
        let sec = max(0, ms / 1000)
        return String(format: "%d:%02d", sec / 60, sec % 60)
    }
}
