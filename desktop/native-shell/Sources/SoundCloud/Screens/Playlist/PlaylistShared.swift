import AppKit
import SwiftUI

// MARK: formatters (lib/formatters.ts)

/// `dur(ms)` → "m:ss"
func playlistDur(_ ms: Int) -> String {
    let s = max(0, ms / 1000)
    return "\(s / 60):" + String(format: "%02d", s % 60)
}

/// `durLong(ms)` → "h:mm:ss" / "m:ss"
func playlistDurLong(_ ms: Int) -> String {
    let total = max(0, ms / 1000)
    let h = total / 3600, m = (total % 3600) / 60, s = total % 60
    if h > 0 { return "\(h):" + String(format: "%02d:%02d", m, s) }
    return "\(m):" + String(format: "%02d", s)
}

// MARK: Decoding extras the shared models don't carry

/// A track plus the `enrichment` bits the playlist/album rows read
/// (`enrichment.album.title`, `enrichment.availability`).
struct PlaylistTrackEntry: Decodable {
    let track: Track
    let albumTitle: String?
    let availability: String?

    init(from decoder: Decoder) throws {
        track = try Track(from: decoder)
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        let enrichment = try? c.nestedContainer(keyedBy: AnyCodingKey.self, forKey: AnyCodingKey("enrichment"))
        availability = enrichment?.str("availability")
        let album = try? enrichment?.nestedContainer(keyedBy: AnyCodingKey.self, forKey: AnyCodingKey("album"))
        albumTitle = album?.str("title")
    }
}

/// `/playlists/{urn}` payload: the shared `Playlist` + fields it doesn't model.
struct PlaylistDetail: Decodable {
    let playlist: Playlist
    let permalinkUrl: String?
    let sharing: String?
    let playlistType: String?
    let genre: String?
    let entries: [PlaylistTrackEntry]

    init(from decoder: Decoder) throws {
        playlist = try Playlist(from: decoder)
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        permalinkUrl = c.str("permalink_url")
        sharing = c.str("sharing")
        playlistType = c.str("playlist_type") ?? c.str("set_type")
        genre = c.str("genre")
        entries = c.obj("tracks", [Lenient<PlaylistTrackEntry>].self)?.compactMap(\.value) ?? []
    }
}

// MARK: `.liquid-action-btn`

/// rgb(28 28 30/.84) + blur(18) + 1px white/.10; hover rgb(38 38 40/.90) +
/// white/.15; #f3f3f3 / 600; `active:scale(0.97)`. Always `rounded-full`.
struct PlaylistLiquidButton<Label: View>: View {
    var width: CGFloat? = nil
    var horizontalPadding: CGFloat = 0
    var foreground: Color? = nil
    var hoverForeground: Color? = nil
    var ring: Color? = nil
    var disabled = false
    let action: () -> Void
    @ViewBuilder var label: () -> Label
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) { label() }
                .font(.ui(14, .semibold))
                .padding(.horizontal, horizontalPadding)
                .frame(width: width, height: 40)
                .foregroundStyle((hover && !disabled ? hoverForeground : nil) ?? foreground ?? Color(hex: "#f3f3f3")!)
                .liquidPill(Capsule(), hovered: hover && !disabled)
                .overlay { if let ring { Capsule().strokeBorder(ring, lineWidth: 1) } }
                .contentShape(Capsule())
        }
        .buttonStyle(PressScale(scale: disabled ? 1 : 0.97))
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1)
        .onHover { h in withAnimation(.easeOut(duration: 0.16)) { hover = h } }
    }
}

// MARK: Misc primitives

/// `<Loader2 className="animate-spin" />`
struct PlaylistSpinner: View {
    var size: CGFloat = 20
    var color: Color = Theme.white(0.3)
    @State private var spin = false

    var body: some View {
        Icon("Loader2", size: size)
            .foregroundStyle(color)
            .rotationEffect(.degrees(spin ? 360 : 0))
            .onAppear {
                withAnimation(.linear(duration: 1).repeatForever(autoreverses: false)) { spin = true }
            }
    }
}

/// `.skeleton-shimmer` — white/.05 pulsing 1 → .45 opacity over 1.6s.
struct PlaylistSkeleton: View {
    var radius: CGFloat
    @State private var dim = false

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Theme.white(0.05))
            .opacity(dim ? 0.45 : 1)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { dim = true }
            }
    }
}

/// Tracks the width of the view it's attached to.
struct PlaylistWidthReader: ViewModifier {
    @Binding var width: CGFloat
    func body(content: Content) -> some View {
        content.background(GeometryReader { g in
            Color.clear
                .onAppear { width = g.size.width }
                .onChange(of: g.size.width) { _, w in width = w }
        })
    }
}

extension View {
    func playlistWidth(_ w: Binding<CGFloat>) -> some View { modifier(PlaylistWidthReader(width: w)) }
}

/// `AddToPlaylistDialog` trigger — a menu of local playlists + "New playlist".
struct PlaylistAddMenu<Label: View>: View {
    let track: Track
    @ViewBuilder var label: () -> Label

    var body: some View {
        Menu {
            ForEach(LocalPlaylists.shared.playlists) { p in
                Button(p.title) {
                    LocalPlaylists.shared.add(track, to: p.urn)
                    Toasts.shared.show(L("playlist.addedToPlaylist"))
                }
            }
            if !LocalPlaylists.shared.playlists.isEmpty { Divider() }
            Button(L("playlist.newPlaylist")) { CreatePlaylistDialog.present() }
        } label: {
            label()
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

/// Small square icon button used inside rows (`w-6 h-6 rounded-md`, etc).
struct PlaylistRowIcon: View {
    let icon: String
    var iconSize: CGFloat = 14
    var box: CGFloat = 24
    var radius: CGFloat = 6
    var color: Color = Theme.white(0.4)
    var hoverColor: Color = .white
    var hoverBg: Color = Theme.white(0.08)
    @State private var hover = false

    var body: some View {
        Icon(icon, size: iconSize)
            .foregroundStyle(hover ? hoverColor : color)
            .frame(width: box, height: box)
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(hover ? hoverBg : .clear))
            .contentShape(Rectangle())
            .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
    }
}

/// `LikeButton variant="inline"`: 24×24, Star 12; liked = accent, else
/// white/25 shown on row hover, white/65 on own hover.
struct PlaylistLikeStar: View {
    let track: Track
    let rowHover: Bool
    @State private var likes = LikesStore.shared
    @State private var hover = false
    @Environment(\.accent) private var accent

    var body: some View {
        let liked = likes.isLiked(track.urn)
        Button { likes.toggle(track) } label: {
            Icon("Star", size: 12, fillAndStroke: liked)
                .foregroundStyle(liked ? accent : (hover ? Theme.white(0.65) : Theme.white(0.25)))
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(liked || rowHover ? 1 : 0)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.2), value: rowHover)
    }
}

/// Copies a permalink with utm_* params stripped (CopyIconAction).
enum PlaylistClipboard {
    static func copy(_ url: String) {
        var out = url
        if var comps = URLComponents(string: url) {
            comps.queryItems = comps.queryItems?.filter { !["utm_medium", "utm_campaign", "utm_source"].contains($0.name) }
            if comps.queryItems?.isEmpty == true { comps.queryItems = nil }
            out = comps.string ?? url
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(out, forType: .string)
    }
}

// MARK: Confirm dialog (Radix Dialog in PlaylistPage)

/// 380-wide glass card: red alert badge, title, body, Cancel / destructive.
struct PlaylistConfirmDialog: View {
    let title: String
    let message: String
    let confirmLabel: String
    var cancelLabel: String = L("common.cancel")
    var busy = false
    let onCancel: () -> Void
    let onConfirm: () -> Void
    @State private var hoverClose = false
    @State private var hoverCancel = false
    @State private var hoverConfirm = false

    private let red400 = Color.rgb(248, 113, 113)
    private let red500 = Color.rgb(239, 68, 68)

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Circle().fill(red500.opacity(0.10)).frame(width: 40, height: 40)
                    .overlay(Icon("AlertCircle", size: 20).foregroundStyle(red400))
                Text(title).font(.ui(15, .bold)).foregroundStyle(Theme.white(0.9))
                Spacer(minLength: 0)
                Button(action: onCancel) {
                    Icon("X", size: 14)
                        .foregroundStyle(Theme.white(hoverClose ? 0.7 : 0.3))
                        .frame(width: 28, height: 28)
                        .background(RoundedRectangle(cornerRadius: 8).fill(hoverClose ? Theme.white(0.08) : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hoverClose = $0 }
            }
            Text(message)
                .font(.ui(13)).lineSpacing(4)
                .foregroundStyle(Theme.white(0.5))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Spacer()
                Button(action: onCancel) {
                    Text(cancelLabel).font(.ui(13, .medium))
                        .foregroundStyle(Theme.white(hoverCancel ? 0.8 : 0.5))
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(hoverCancel ? Theme.white(0.06) : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hoverCancel = $0 }
                Button(action: onConfirm) {
                    Text(busy ? L("common.loading") : confirmLabel).font(.ui(13, .semibold))
                        .foregroundStyle(red400)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(red500.opacity(hoverConfirm ? 0.25 : 0.15)))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(red500.opacity(0.2)))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(busy)
                .opacity(busy ? 0.5 : 1)
                .onHover { hoverConfirm = $0 }
            }
            .padding(.top, 4)
        }
        .padding(24)
        .frame(width: 380)
        .glass(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.white(0.08)))
        .shadow(color: .black.opacity(0.5), radius: 25, y: 25)
    }
}

/// Full-window modal host: black/60 scrim + centered card, fade/rise in.
/// Rendered as an AppKit-free overlay on the screen root.
struct PlaylistModalHost<Card: View>: ViewModifier {
    @Binding var isPresented: Bool
    @ViewBuilder var card: () -> Card

    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented) {
            card()
                .padding(1)
                .presentationBackground(.clear)
        }
    }
}

extension View {
    func playlistModal<Card: View>(_ isPresented: Binding<Bool>, @ViewBuilder card: @escaping () -> Card) -> some View {
        modifier(PlaylistModalHost(isPresented: isPresented, card: card))
    }
}
