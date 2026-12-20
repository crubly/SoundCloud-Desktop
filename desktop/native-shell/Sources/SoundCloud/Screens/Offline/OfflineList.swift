import SwiftUI

// MARK: - OfflineTrackList (virtualized via LazyVStack; drag-reorder in custom order)

struct OfflineTrackList: View {
    let entries: [OfflineEntry]
    let sortable: Bool
    let likesSection: Bool
    let forgingUrns: Set<String>
    let downloads: [String: Double]
    let emptyText: String
    let showStamps: Bool
    let onPlay: (OfflineEntry) -> Void
    let onDownload: (OfflineEntry) -> Void
    let onSave: (OfflineEntry) -> Void
    let onRemove: (String) -> Void
    let onReorder: ([String]) -> Void

    static let rowHeight: CGFloat = 56

    @State private var dragUrn: String?
    @State private var dragDY: CGFloat = 0

    var body: some View {
        if entries.isEmpty {
            Text(emptyText)
                .font(.ui(13))
                .foregroundStyle(Theme.white(0.30))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.vertical, 48)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.white(0.015)))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Theme.white(0.08), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
        } else {
            let from = dragUrn.flatMap { u in entries.firstIndex { $0.urn == u } }
            let target = from.map { f in max(0, min(entries.count - 1, f + Int((dragDY / Self.rowHeight).rounded()))) }
            VStack(spacing: 0) {
                head
                LazyVStack(spacing: 0) {
                    ForEach(Array(entries.enumerated()), id: \.element.urn) { i, entry in
                        let dragging = entry.urn == dragUrn
                        OfflineTrackRow(
                            entry: entry, index: i, sortable: sortable, likesSection: likesSection,
                            forging: forgingUrns.contains(entry.urn), downloadProgress: downloads[entry.urn],
                            showStamps: showStamps, dragging: dragging,
                            onPlay: onPlay, onDownload: onDownload, onSave: onSave, onRemove: onRemove,
                            onDragChanged: { dy in
                                if dragUrn != entry.urn { dragUrn = entry.urn }
                                dragDY = dy
                            },
                            onDragEnded: { finishDrag() }
                        )
                        .frame(height: Self.rowHeight)
                        .offset(y: rowOffset(i, from: from, target: target, dragging: dragging))
                        .zIndex(dragging ? 10 : 0)
                        .animation(dragging ? nil : Theme.ease(0.18), value: target)
                    }
                }
            }
            .background(Theme.white(0.015))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.white(0.07)))
        }
    }

    private func rowOffset(_ i: Int, from: Int?, target: Int?, dragging: Bool) -> CGFloat {
        guard let from, let target else { return 0 }
        if dragging { return dragDY }
        if from < target, i > from, i <= target { return -Self.rowHeight }
        if target < from, i >= target, i < from { return Self.rowHeight }
        return 0
    }

    private func finishDrag() {
        defer { dragUrn = nil; dragDY = 0 }
        guard let u = dragUrn, let from = entries.firstIndex(where: { $0.urn == u }) else { return }
        let to = max(0, min(entries.count - 1, from + Int((dragDY / Self.rowHeight).rounded())))
        guard to != from else { return }
        var urns = entries.map(\.urn)
        let moved = urns.remove(at: from)
        urns.insert(moved, at: to)
        onReorder(urns)
    }

    private var head: some View {
        HStack(spacing: 12) {
            Text("№").frame(width: 28)
            Text(L("offline.listTrack").uppercased()).frame(maxWidth: .infinity, alignment: .leading)
            if showStamps { Text(L("offline.listStamp").uppercased()) }
            Text(L("offline.listWeight").uppercased()).frame(width: 88, alignment: .trailing)
            Text(L("offline.listTime").uppercased()).frame(width: 64, alignment: .trailing)
        }
        .font(.offlineMono(9, .semibold))
        .tracking(1.62)
        .foregroundStyle(Theme.white(0.30))
        .lineLimit(1)
        .padding(.leading, 8)
        .padding(.trailing, 16)
        .frame(height: 32)
        .background(Theme.white(0.015))
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.white(0.07)).frame(height: 1) }
    }
}

// MARK: - Row

private struct OfflineStamp: View {
    enum Tone { case raw, forge, preview, missing }
    let tone: Tone
    let text: String
    @Environment(\.accent) private var accent

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        let (fg, bg, border, dashed): (Color, Color, Color, Bool) = {
            switch tone {
            case .raw: return (Theme.white(0.45), .clear, Theme.white(0.18), true)
            case .forge: return (SearchAccent.hover, accent.glow(), accent.glow(), false)
            case .preview: return (OfflineTW.amber200.opacity(0.9), OfflineTW.amber400.opacity(0.08), OfflineTW.amber400.opacity(0.4), false)
            case .missing: return (Theme.white(0.25), .clear, Theme.white(0.08), false)
            }
        }()
        Text(text)
            .font(.offlineMono(9, .semibold))
            .tracking(1.17)
            .foregroundStyle(fg)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 7).padding(.vertical, 4)
            .background(shape.fill(bg))
            .overlay(shape.strokeBorder(border, style: StrokeStyle(lineWidth: 1, dash: dashed ? [3, 2] : [])))
    }
}

struct OfflineTrackRow: View {
    let entry: OfflineEntry
    let index: Int
    let sortable: Bool
    let likesSection: Bool
    let forging: Bool
    let downloadProgress: Double?
    let showStamps: Bool
    let dragging: Bool
    let onPlay: (OfflineEntry) -> Void
    let onDownload: (OfflineEntry) -> Void
    let onSave: (OfflineEntry) -> Void
    let onRemove: (String) -> Void
    let onDragChanged: (CGFloat) -> Void
    let onDragEnded: () -> Void

    @State private var player = PlayerStore.shared
    @State private var hover = false
    @State private var artistHover = false
    @Environment(\.accent) private var accent

    var body: some View {
        let track = entry.track
        let inv = entry.inv
        let cached = inv != nil
        let downloading = downloadProgress != nil
        let truncated = OfflineLib.isTruncated(inv)
        let isCurrent = player.currentTrack?.urn == entry.urn
        let perf = SearchPerf.current

        HStack(spacing: 12) {
            // № / grip
            ZStack {
                if sortable && (hover || dragging) {
                    Icon("GripVertical", size: 13).foregroundStyle(Theme.white(0.45))
                } else {
                    Text("\(index + 1)").font(.offlineMono(11)).monospacedDigit().foregroundStyle(Theme.white(0.25))
                }
            }
            .frame(width: 28, height: 56)
            .contentShape(Rectangle())
            .gesture(sortable ? DragGesture(minimumDistance: 5, coordinateSpace: .global)
                .onChanged { onDragChanged($0.translation.height) }
                .onEnded { _ in onDragEnded() } : nil)
            .onHover { h in
                guard sortable else { return }
                if h { NSCursor.openHand.push() } else { NSCursor.pop() }
            }

            // Art + title
            HStack(spacing: 12) {
                Button { cached ? onPlay(entry) : onDownload(entry) } label: {
                    ZStack {
                        ArtworkImage(url: track.artworkUrl, size: "t200x200") {
                            ZStack {
                                Theme.white(0.04)
                                Icon("Music", size: 15).foregroundStyle(Theme.white(0.20))
                            }
                        }
                        .frame(width: 38, height: 38)
                        if downloading { Color.black.opacity(0.55) }
                        ZStack {
                            Color.black.opacity(0.45)
                            if cached { Icon("Play", size: 14, filled: true) } else { Icon("ArrowDownToLine", size: 14) }
                        }
                        .foregroundStyle(.white)
                        .opacity(hover ? 1 : 0)
                    }
                    .frame(width: 38, height: 38)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.white(0.07)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(cached ? L("offline.actPlay") : L("offline.actDownload"))

                VStack(alignment: .leading, spacing: 2) {
                    Text(track.displayTitle)
                        .font(entry.stub ? .offlineMono(13, .medium) : .ui(13, .medium))
                        .foregroundStyle(isCurrent ? accent : entry.stub ? Theme.white(0.55) : Theme.white(0.88))
                        .lineLimit(1)
                    if let p = downloadProgress {
                        ZStack(alignment: .leading) {
                            Rectangle().fill(Theme.white(0.08))
                            Rectangle().fill(OfflineTW.sky400)
                                .frame(width: 150)
                                .scaleEffect(x: p, anchor: .leading)
                        }
                        .frame(width: 150, height: 2)
                        .clipShape(RoundedRectangle(cornerRadius: 1))
                        .padding(.top, 4)
                    } else if forging {
                        Text(L("offline.rowForging")).font(.ui(11.5)).foregroundStyle(SearchAccent.hover).lineLimit(1)
                    } else {
                        Text(track.artistName)
                            .font(.ui(11.5))
                            .foregroundStyle(Theme.white(artistHover ? 0.60 : 0.40))
                            .lineLimit(1)
                            .onHover { artistHover = $0 && track.user?.urn.isEmpty == false }
                            .onTapGesture { if let u = track.user, !u.urn.isEmpty { Router.shared.go(.user(u.urn)) } }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if showStamps {
                HStack(spacing: 6) {
                    if inv?.stage == "raw" && !forging { OfflineStamp(tone: .raw, text: "RAW") }
                    if forging { OfflineStamp(tone: .forge, text: L("offline.stampForging")) }
                    if truncated { OfflineStamp(tone: .preview, text: L("offline.stampPreview")) }
                    if !cached && likesSection && !downloading { OfflineStamp(tone: .missing, text: L("offline.stampMissing")) }
                }
            }

            Text(inv.map { OfflineLib.formatBytes($0.bytes) } ?? "—")
                .font(.offlineMono(12)).monospacedDigit()
                .foregroundStyle(Theme.white(0.40))
                .frame(width: 88, alignment: .trailing)
            Text(OfflineLib.dur(OfflineLib.effectiveDurationMs(entry)))
                .font(.offlineMono(12)).monospacedDigit()
                .foregroundStyle(truncated ? OfflineTW.amber200.opacity(0.9) : Theme.white(0.35))
                .frame(width: 64, alignment: .trailing)
        }
        .padding(.leading, 8)
        .padding(.trailing, 16)
        .frame(maxHeight: .infinity)
        .background {
            ZStack(alignment: .leading) {
                (dragging ? Color.rgb(28, 28, 34, 0.96) : (forging ? .clear : (hover ? Theme.white(0.03) : .clear)))
                if forging {
                    accent.glow().opacity(0.18)
                    Rectangle().fill(accent).frame(width: 2)
                        .clipShape(RoundedRectangle(cornerRadius: 2))
                        .padding(.vertical, 8)
                        .shadow(color: perf.glow ? accent.glow() : .clear, radius: 6)
                    GeometryReader { g in
                        OfflineLoop(period: 3.2, offset: 1.2) { p in
                            LinearGradient(colors: [.clear, accent.glow(), .clear],
                                           startPoint: UnitPoint(x: 0, y: 0.4), endPoint: UnitPoint(x: 1, y: 0.6))
                                .frame(width: g.size.width * 0.26)
                                .offset(x: -g.size.width * 0.3 + g.size.width * 0.26 * 5.6 * p)
                                .opacity(0.35)
                        }
                    }
                    .opacity(perf.idleAnim ? 1 : 0)
                    .allowsHitTesting(false)
                }
            }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.white(0.045)).frame(height: 1) }
        .overlay(alignment: .trailing) { actions(cached: cached, downloading: downloading).frame(maxHeight: .infinity) }
        .clipped()
        .opacity(!cached && likesSection ? 0.6 : 1)
        .shadow(color: dragging ? .black.opacity(0.55) : .clear, radius: 25, y: 20)
        .contentShape(Rectangle())
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .contextMenu { TrackContextMenu(track: track) }
    }

    @ViewBuilder
    private func actions(cached: Bool, downloading: Bool) -> some View {
        HStack(spacing: 6) {
            if cached {
                OfflineActionButton(icon: "Play", filled: true, help: L("offline.actPlay"), hoverTint: SearchAccent.hover,
                                    hoverBorder: accent.glow()) { onPlay(entry) }
            } else {
                OfflineActionButton(icon: downloading ? nil : "ArrowDownToLine", help: L("offline.actDownload"),
                                    hoverTint: OfflineTW.sky200, hoverBorder: OfflineTW.sky400.opacity(0.4)) { onDownload(entry) }
                    .disabled(downloading)
                    .opacity(downloading ? 0.4 : 1)
            }
            OfflineActionButton(icon: "FileDown", help: L("offline.actSave"), hoverTint: Theme.white(0.9),
                                hoverBorder: Theme.white(0.25)) { onSave(entry) }
            if cached {
                OfflineActionButton(icon: "Trash2", help: L("offline.removeCached"), hoverTint: OfflineTW.rose200,
                                    hoverBorder: OfflineTW.rose400.opacity(0.4), hoverFill: OfflineTW.rose400.opacity(0.1)) {
                    onRemove(entry.urn)
                }
            }
        }
        .padding(.leading, 56)
        .padding(.trailing, 16)
        .frame(maxHeight: .infinity)
        .background(LinearGradient(stops: [
            .init(color: Color.rgb(15, 15, 18, 0), location: 0),
            .init(color: Color.rgb(18, 18, 22, 0.97), location: 0.4),
        ], startPoint: .leading, endPoint: .trailing))
        .offset(x: hover ? 0 : 8)
        .opacity(hover && !dragging ? 1 : 0)
        .allowsHitTesting(hover && !dragging)
    }
}

private struct OfflineActionButton: View {
    let icon: String?
    var filled = false
    let help: String
    let hoverTint: Color
    let hoverBorder: Color
    var hoverFill: Color = Theme.white(0.05)
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            ZStack {
                if let icon { Icon(icon, size: 13, filled: filled) } else { SearchSpinner(size: 13, color: Theme.white(0.55)) }
            }
            .foregroundStyle(hover ? hoverTint : Theme.white(0.55))
            .frame(width: 29, height: 29)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(hover ? hoverFill : Theme.white(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(hover ? hoverBorder : Theme.white(0.12)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hover = $0 }
        .animation(.easeInOut(duration: 0.15), value: hover)
    }
}
