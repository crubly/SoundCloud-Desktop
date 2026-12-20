import SwiftUI

/// Fullscreen now-playing + lyrics — port of `music/LyricsPanel.tsx`:
/// drifting blurred-artwork backdrop, optional FFT wave, header (tabs, panel
/// toggle, close), then either a 4fr:6fr split (track column | lyrics/comments)
/// or the solo "side" track layout. Accent is forced to #e7e7e7 like the CSS vars.
struct NowPlayingFullscreen: View {
    @Binding var open: Bool
    @State private var player = PlayerStore.shared
    @State private var ui = LyricsUIState.shared
    @State private var entered = false
    @State private var fullArt = false
    @State private var visualizer = LyricsSettings.visualizer
    @State private var hideTuning = LyricsSettings.hideTuning

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .top) {
                Color(hex: "#09090a")!
                if let track = player.currentTrack {
                    LyricsBackdrop(artworkUrl: track.artworkUrl)
                    if visualizer { LyricsVisualizer() }

                    VStack(spacing: 0) {
                        LyricsHeader(ui: ui) { open = false }
                        content(track, size: g.size)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                    if fullArt {
                        LyricsArtworkModal(track: track) { fullArt = false }
                            .transition(.opacity)
                            .zIndex(10)
                    }
                }
            }
            .frame(width: g.size.width, height: g.size.height)
            .clipped()
        }
        .environment(\.accent, Color(hex: "#e7e7e7")!)
        .tint(Color(hex: "#e7e7e7")!)
        // lyricsPanelFade 520ms: opacity 0, blur 22, scale 1.03 → none.
        .opacity(entered ? 1 : 0)
        .blur(radius: entered ? 0 : 22)
        .scaleEffect(entered ? 1 : 1.03)
        .onAppear {
            visualizer = LyricsSettings.visualizer
            hideTuning = LyricsSettings.hideTuning
            withAnimation(Theme.ease(0.52)) { entered = true }
        }
        .onChange(of: player.currentTrack == nil) { _, none in if none { open = false } }
        .onReceive(NotificationCenter.default.publisher(for: .lyricsClose)) { _ in open = false }
        .animation(Theme.ease(0.3), value: fullArt)
        .ignoresSafeArea()
    }

    @ViewBuilder
    private func content(_ track: Track, size: CGSize) -> some View {
        if ui.rightPanelOpen {
            let px = lyricsClamp(size.width * 0.06, 24, 104)
            let gap = lyricsClamp(size.width * 0.04, 20, 70)
            let inner = min(1640, size.width) - px * 2 - gap
            HStack(spacing: gap) {
                LyricsTrackColumn(track: track, viewport: size, hideTuning: hideTuning, fullArt: $fullArt)
                    .frame(width: inner * 0.4)
                VStack(spacing: 0) {
                    Group {
                        if ui.tab == "comments" {
                            LyricsTimedComments(trackUrn: track.urn)
                        } else {
                            LyricsPane(track: track, viewport: size)
                        }
                    }
                    .modifier(LyricsContentEnter())
                    .id(ui.tab)
                }
                .frame(width: inner * 0.6)
            }
            .padding(.horizontal, px)
            .frame(maxWidth: 1640)
            .frame(maxWidth: .infinity)
            .modifier(LyricsContentEnter())
            .id("split")
        } else {
            LyricsTrackColumn(track: track, side: true, viewport: size, hideTuning: hideTuning, fullArt: $fullArt)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .modifier(LyricsContentEnter())
                .id("solo")
        }
    }
}
