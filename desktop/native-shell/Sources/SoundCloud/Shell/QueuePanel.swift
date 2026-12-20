import SwiftUI
import UniformTypeIdentifiers

/// `components/music/QueuePanel.tsx` + `queue/*` — right drawer (max 360px,
/// #121214, border-l white/10), now-playing card, sortable up-next list.
/// The `bg-black/45` backdrop is a separate view (`QueueBackdrop`); it dims
/// everything incl. the dock, as in the React app.
struct QueuePanel: View {
    @Binding var open: Bool
    @State private var player = PlayerStore.shared

    var body: some View {
        let queueLength = player.queue.count
        let upNext = queueLength - player.queueIndex - 1
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 12) {
                Text(L("player.queue"))
                    .font(.ui(17, .semibold))
                    .tracking(-0.43)
                    .foregroundStyle(Theme.white(0.95))
                Spacer()
                HStack(spacing: 4) {
                    if queueLength > 0 {
                        SmallTextButton(icon: "Trash2", label: L("player.clearQueue")) { player.clearQueue() }
                    }
                    SmallIconButton(icon: "X", size: 32, iconSize: 16) { open = false }
                        .help(L("common.close"))
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .background(WindowDragArea())
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.white(0.1)).frame(height: 1) }

            if player.currentTrack != nil {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("player.nowPlaying"))
                        .font(.ui(12, .medium))
                        .foregroundStyle(Theme.white(0.6))
                        .frame(height: 16)
                        .padding(.horizontal, 4)
                    QueueNowPlayingCard()
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 8)
            }

            if queueLength == 0 {
                VStack(spacing: 12) {
                    Icon("ListMusic", size: 24)
                        .foregroundStyle(Theme.white(0.4))
                        .frame(width: 48, height: 48)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.white(0.06)))
                    VStack(spacing: 4) {
                        Text(L("player.queueEmpty")).font(.ui(14, .medium)).foregroundStyle(Theme.white(0.85))
                        Text(L("player.queueEmptyHint"))
                            .font(.ui(12)).foregroundStyle(Theme.white(0.6))
                            .lineSpacing(4)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 200)
                    }
                }
                .padding(.horizontal, 48)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if upNext > 0 {
                            Text("\(L("player.upNext")) · \(upNext)")
                                .font(.ui(12, .medium)).monospacedDigit()
                                .foregroundStyle(Theme.white(0.6))
                                .frame(height: 16)
                                .padding(.horizontal, 4)
                                .padding(.top, 12)
                                .padding(.bottom, 8)
                            QueueList()
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.never)
                .frame(maxHeight: .infinity)
            }
        }
        .frame(width: 360)
        .frame(maxHeight: .infinity)
        .background(Color(hex: "#121214")!)
        .overlay(alignment: .leading) { Rectangle().fill(Theme.white(0.1)).frame(width: 1) }
        .shadow(color: .black.opacity(0.5), radius: 25, y: 25)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

struct QueueBackdrop: View {
    @Binding var open: Bool
    var body: some View {
        Color.black.opacity(0.45)
            .contentShape(Rectangle())
            .onTapGesture { open = false }
            .ignoresSafeArea()
    }
}

/// `queue/NowPlayingCard.tsx` — tap toggles play/pause.
private struct QueueNowPlayingCard: View {
    @State private var player = PlayerStore.shared
    @State private var hover = false

    var body: some View {
        if let track = player.currentTrack {
            Button { player.isPlaying ? player.pause() : player.resume() } label: {
                HStack(spacing: 12) {
                    ZStack {
                        ArtworkImage(track.artworkUrl, size: "t200x200")
                        PlayingOverlay(isPlaying: player.isPlaying)
                    }
                    .frame(width: 44, height: 44)
                    .background(Theme.white(0.04))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.white(0.1)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.ui(13, .semibold)).foregroundStyle(Theme.white(0.95)).lineLimit(1)
                        ArtistLink(track: track, color: Theme.white(0.6), hover: Theme.white(0.7))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(dur(track.duration)).font(.ui(12)).monospacedDigit().foregroundStyle(Theme.white(0.6))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.white(hover ? 0.08 : 0.05)))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.white(0.07)))
                .contentShape(Rectangle())
            }
            .buttonStyle(PressScale(scale: 0.99))
            .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        }
    }
}

/// `queue/PlayingOverlay.tsx` — black/45 veil + pulsing accent bars or a pause glyph.
private struct PlayingOverlay: View {
    let isPlaying: Bool
    @Environment(\.accent) private var accent

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
            if isPlaying {
                TimelineView(.animation) { ctx in
                    let t = ctx.date.timeIntervalSinceReferenceDate
                    HStack(alignment: .bottom, spacing: 2) {
                        bar(12, t, 0)
                        bar(8, t, 0.15)
                        bar(14, t, 0.3)
                    }
                }
            } else {
                Icon("Pause", size: 12).foregroundStyle(.white)
            }
        }
    }

    /// `animate-pulse` — opacity 1 → .5 → 1 over 2s.
    private func bar(_ h: CGFloat, _ t: Double, _ delay: Double) -> some View {
        let phase = ((t - delay) / 2).truncatingRemainder(dividingBy: 1)
        let o = 0.75 + 0.25 * cos(phase * 2 * .pi)
        return Capsule().fill(accent).frame(width: 2, height: h).opacity(o)
    }
}

/// Artist line (`ArtistNameLinks`) — click goes to the uploader.
private struct ArtistLink: View {
    let track: Track
    let color: Color
    let hover: Color
    @State private var hovering = false

    var body: some View {
        Text(track.artistName)
            .font(.ui(12))
            .foregroundStyle(hovering ? hover : color)
            .lineLimit(1)
            .onHover { hovering = $0 }
            .onTapGesture {
                if let u = track.user { Router.shared.go(.user(u.urn)) }
            }
    }
}

/// `dur(ms)` from lib/formatters.
private func dur(_ ms: Int) -> String { formatTime(Double(ms) / 1000) }

/// `queue/QueueList.tsx` — first 100 up-next rows, drag to reorder.
private struct QueueList: View {
    @State private var player = PlayerStore.shared
    @State private var dragging: Int?
    @State private var dropTarget: Int?

    var body: some View {
        let start = player.queueIndex + 1
        let end = min(player.queue.count, start + 100)
        VStack(spacing: 2) {
            if start < end {
                ForEach(start..<end, id: \.self) { abs in
                    let track = player.queue[abs]
                    QueueRow(
                        track: track,
                        absIdx: abs,
                        position: abs - player.queueIndex,
                        isCurrent: abs == player.queueIndex,
                        isPlaying: abs == player.queueIndex && player.isPlaying,
                        isDragging: dragging == abs
                    )
                    .overlay(alignment: .top) {
                        if dropTarget == abs, let d = dragging, d != abs {
                            Rectangle().fill(Theme.white(0.3)).frame(height: 1).offset(y: -1)
                        }
                    }
                    .onDrag {
                        dragging = abs
                        return NSItemProvider(object: String(abs) as NSString)
                    } preview: {
                        QueueRowClone(track: track)
                    }
                    .onDrop(of: [UTType.text], delegate: QueueDrop(
                        target: abs, dragging: $dragging, dropTarget: $dropTarget
                    ))
                }
            }
        }
    }
}

private struct QueueDrop: DropDelegate {
    let target: Int
    @Binding var dragging: Int?
    @Binding var dropTarget: Int?

    func dropEntered(info: DropInfo) { dropTarget = target }
    func dropExited(info: DropInfo) { if dropTarget == target { dropTarget = nil } }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        defer { dragging = nil; dropTarget = nil }
        guard let from = dragging, from != target else { return false }
        MainActor.assumeIsolated {
            withAnimation(Theme.ease(0.18)) { PlayerStore.shared.moveInQueue(from: from, to: target) }
        }
        return true
    }
}

/// `queue/QueueRow.tsx`
private struct QueueRow: View {
    let track: Track
    let absIdx: Int
    let position: Int
    let isCurrent: Bool
    let isPlaying: Bool
    let isDragging: Bool
    @Environment(\.accent) private var accent
    @State private var hover = false

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                if hover {
                    Icon("GripVertical", size: 14).foregroundStyle(Theme.white(0.45))
                } else {
                    Text("\(position)").font(.ui(11)).monospacedDigit().foregroundStyle(Theme.white(0.5))
                }
            }
            .frame(width: 20)
            .onHover { inside in if inside { NSCursor.openHand.push() } else { NSCursor.pop() } }

            ZStack {
                ArtworkImage(track.artworkUrl, size: "t200x200")
                if isCurrent { PlayingOverlay(isPlaying: isPlaying) }
            }
            .frame(width: 36, height: 36)
            .background(Theme.white(0.04))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture(perform: play)

            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.ui(12, isCurrent ? .medium : .regular))
                    .foregroundStyle(isCurrent ? accent : Theme.white(0.8))
                    .lineLimit(1)
                ArtistLink(track: track, color: Theme.white(0.55), hover: .white)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture(perform: play)

            Text(dur(track.duration)).font(.ui(12)).monospacedDigit().foregroundStyle(Theme.white(0.55))

            SmallIconButton(icon: "X", size: 28, iconSize: 12, dim: 0.45) {
                PlayerStore.shared.removeFromQueue(at: absIdx)
            }
            .help(L("player.removeFromQueue"))
        }
        .padding(.leading, 8)
        .padding(.trailing, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isCurrent ? Theme.white(0.08) : hover && !isDragging ? Theme.white(0.05) : .clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(isCurrent ? Theme.white(0.08) : .clear, lineWidth: 1)
        )
        .opacity(isDragging ? 0.3 : 1)
        .contentShape(Rectangle())
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
    }

    private func play() {
        let s = PlayerStore.shared
        if absIdx == s.queueIndex && s.isPlaying { s.pause() }
        else if absIdx == s.queueIndex { s.resume() }
        else { s.playFromQueue(absIdx) }
    }
}

/// Floating clone shown while dragging (`QueueRowClone`).
private struct QueueRowClone: View {
    let track: Track
    var body: some View {
        HStack(spacing: 10) {
            Icon("GripVertical", size: 14).foregroundStyle(Theme.white(0.45))
            ArtworkImage(track.artworkUrl, size: "t200x200")
                .frame(width: 36, height: 36)
                .background(Theme.white(0.04))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title).font(.ui(12)).foregroundStyle(Theme.white(0.8)).lineLimit(1)
                Text(track.artistName).font(.ui(12)).foregroundStyle(Theme.white(0.55)).lineLimit(1)
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 12)
        .padding(.vertical, 8)
        .frame(width: 300, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(hex: "#232327")!))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.white(0.1)))
        .shadow(color: .black.opacity(0.5), radius: 8, y: 6)
    }
}

/// `size-8 rounded-md text-white/60 hover:text-white hover:bg-white/[0.08] active:scale-95`
struct SmallIconButton: View {
    let icon: String
    var size: CGFloat = 32
    var iconSize: CGFloat = 16
    var dim: Double = 0.6
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Icon(icon, size: iconSize)
                .frame(width: size, height: size)
                .foregroundStyle(hover ? .white : Theme.white(dim))
                .background(RoundedRectangle(cornerRadius: 14).fill(hover ? Theme.white(0.08) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(scale: 0.95))
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
    }
}

/// `h-8 px-2.5 rounded-md text-xs text-white/60 … gap-1.5` with a 12px icon.
struct SmallTextButton: View {
    let icon: String
    let label: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Icon(icon, size: 12)
                Text(label).font(.ui(12))
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .foregroundStyle(hover ? .white : Theme.white(0.6))
            .background(RoundedRectangle(cornerRadius: 14).fill(hover ? Theme.white(0.08) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(scale: 0.95))
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
    }
}

extension PlayerStore {
    /// `clearQueue` — empties the queue (the current track keeps playing).
    func clearQueue() {
        queue = []
        queueIndex = -1
        originalQueue = nil
    }

    /// Kept for older callers.
    func clearUpcoming() { clearQueue() }

    /// `playFromQueue(index)`
    func playFromQueue(_ index: Int) {
        guard queue.indices.contains(index) else { return }
        queueIndex = index - 1
        next()
    }

    /// `moveInQueue(from, to)`
    func moveInQueue(from: Int, to: Int) {
        guard queue.indices.contains(from), queue.indices.contains(to), from != to else { return }
        let item = queue.remove(at: from)
        queue.insert(item, at: to)
        if queueIndex == from { queueIndex = to }
        else if from < queueIndex && to >= queueIndex { queueIndex -= 1 }
        else if from > queueIndex && to <= queueIndex { queueIndex += 1 }
    }
}
