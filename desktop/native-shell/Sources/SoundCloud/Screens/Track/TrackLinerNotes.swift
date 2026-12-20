import SwiftUI

/// `components/track/LinerNotes.tsx` — stats, description, credits, tags.
struct TrackLinerNotes: View {
    let track: Track
    let extras: TrackPageExtras
    @State private var expanded = false

    private struct Credit: Identifiable {
        var id: String { label }
        let label: String
        let value: String
        var action: (() -> Void)?
    }

    var body: some View {
        let desc = track.description?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let descLong = desc.count > 280
        let tags = track.tags
        let album = track.enrichment?.album
        let released: String? = extras.releaseDate.map { dateFormatted($0) }.flatMap { $0.isEmpty ? nil : $0 }
            ?? extras.releaseYear.map(String.init)
        let full: Int? = extras.fullDuration.flatMap { $0 != extras.duration ? $0 : nil }
        var credits: [Credit] = []
        if let t = album?.title, !t.isEmpty {
            credits.append(Credit(label: L("track.album"), value: t, action: album?.id.map { id in { Router.shared.go(.album(id)) } }))
        }
        if let released { credits.append(Credit(label: L("track.released"), value: released)) }
        if let lang = track.language, !lang.isEmpty { credits.append(Credit(label: L("track.language"), value: lang)) }
        if let full { credits.append(Credit(label: L("track.fullLength"), value: durLong(full))) }
        if let isrc = extras.isrc, !isrc.isEmpty { credits.append(Credit(label: L("track.isrc"), value: isrc)) }

        let stats: [(String, Int)] = [
            (L("track.plays"), track.playbackCount), (L("track.likes"), extras.likes(track)),
            (L("track.reposts"), track.repostsCount), (L("track.comments"), track.commentCount),
        ].compactMap { l, v in v.map { (l, $0) } }

        return Group {
            if !stats.isEmpty || !desc.isEmpty || !credits.isEmpty || !tags.isEmpty {
                VStack(alignment: .leading, spacing: 20) {
                    if !stats.isEmpty {
                        TrackFlowLayout(spacing: 32, lineSpacing: 12) {
                            ForEach(stats, id: \.0) { label, value in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(fc(value)).font(.ui(16, .semibold)).monospacedDigit().foregroundStyle(Theme.white(0.9))
                                        .frame(height: 24)
                                    Text(label).font(.ui(12)).foregroundStyle(Theme.white(0.6))
                                        .frame(height: 16)
                                }
                            }
                        }
                    }
                    if !desc.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(L("track.description")).font(.ui(12, .medium)).foregroundStyle(Theme.white(0.6))
                                .padding(.bottom, 10)
                            Text(desc)
                                .font(.ui(13.5)).foregroundStyle(Theme.white(0.75))
                                .lineSpacing(13.5 * 0.625 - 3)
                                .lineLimit(expanded || !descLong ? nil : 4)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                            if descLong {
                                TrackShowMore(expanded: expanded) { expanded.toggle() }
                                    .padding(.top, 8)
                            }
                        }
                    }
                    if !credits.isEmpty {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 32, alignment: .topLeading), count: 3),
                                  alignment: .leading, spacing: 16) {
                            ForEach(credits) { c in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(c.label).font(.ui(12, .medium)).foregroundStyle(Theme.white(0.6))
                                    if let a = c.action {
                                        TrackLinkText(text: c.value, size: 13, color: Theme.white(0.75), hoverColor: .white, action: a)
                                    } else {
                                        Text(c.value).font(.ui(13)).foregroundStyle(Theme.white(0.7)).lineLimit(1).textSelection(.enabled)
                                    }
                                }
                            }
                        }
                    }
                    if !tags.isEmpty {
                        TrackFlowLayout(spacing: 6, lineSpacing: 6) {
                            Icon("Hash", size: 12).foregroundStyle(Theme.white(0.2))
                            ForEach(tags, id: \.self) { TrackTagChip(tag: $0) }
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Color(hex: "#151517")!))
                .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.white(0.07)))
            }
        }
    }
}

private struct TrackShowMore: View {
    let expanded: Bool
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Icon(expanded ? "ChevronUp" : "ChevronDown", size: 13)
                Text(expanded ? L("track.showLess") : L("track.showMore")).font(.ui(11))
            }
            .foregroundStyle(hover ? .white : Theme.white(0.65))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

private struct TrackTagChip: View {
    let tag: String
    @State private var hover = false
    var body: some View {
        Text(tag).font(.ui(10, .medium)).foregroundStyle(Theme.white(hover ? 0.6 : 0.4))
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Capsule().fill(Theme.white(hover ? 0.07 : 0.04)))
            .overlay(Capsule().strokeBorder(Theme.white(0.05), lineWidth: 1))
            .onHover { h in withAnimation(.easeOut(duration: 0.2)) { hover = h } }
    }
}
