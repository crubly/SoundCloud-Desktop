import SwiftUI

// `components/track/RoomVoices.tsx` + `comments.tsx` (VoiceCard, CommentForm).

private let voiceAccent = Color(hex: "#e7e7e7")!
private let voiceAccentSoft = Color(hex: "#232327")!

struct TrackRoomVoices: View {
    let trackUrn: String
    let commentCount: Int?
    let model: TrackCommentsModel
    let isCurrent: Bool
    let onSeek: (Double) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 12) {
                Icon("MessageCircle", size: 14)
                    .foregroundStyle(voiceAccent)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(voiceAccentSoft))
                Text(L("track.listenersVoices")).font(.ui(16, .bold)).foregroundStyle(Theme.white(0.85))
                if let n = commentCount {
                    Text(fc(n)).font(.ui(11, .semibold)).monospacedDigit()
                        .foregroundStyle(Theme.white(0.45))
                        .padding(.horizontal, 10).frame(height: 24)
                        .background(Capsule().fill(Theme.white(0.05)))
                }
            }
            TrackCommentForm(model: model, isCurrent: isCurrent)
            if model.loading {
                TrackSpinner(size: 18, opacity: 0.15).frame(maxWidth: .infinity).padding(.vertical, 40)
            } else if model.comments.isEmpty {
                VStack(spacing: 16) {
                    Icon("MessageCircle", size: 24).foregroundStyle(Theme.white(0.15))
                        .frame(width: 64, height: 64)
                        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.white(0.03)))
                        .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.white(0.06), lineWidth: 0.5))
                    Text(L("track.noComments")).font(.ui(14)).foregroundStyle(Theme.white(0.6))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 64)
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(model.comments) { TrackVoiceCard(comment: $0, onSeek: onSeek) }
                    HStack {
                        if model.fetchingMore { TrackSpinner(size: 14, opacity: 0.15) }
                    }
                    .frame(maxWidth: .infinity).frame(height: 16)
                    .onAppear { model.more() }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// `Loader2 animate-spin`
struct TrackSpinner: View {
    var size: CGFloat = 16
    var opacity: Double = 0.15
    @State private var spin = false
    var body: some View {
        Icon("Loader2", size: size).foregroundStyle(Theme.white(opacity))
            .rotationEffect(.degrees(spin ? 360 : 0))
            .onAppear { withAnimation(.linear(duration: 1).repeatForever(autoreverses: false)) { spin = true } }
    }
}

struct TrackVoiceCard: View {
    let comment: Comment
    let onSeek: (Double) -> Void
    @State private var hover = false
    @State private var avatarHover = false
    @State private var tsHover = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
        HStack(alignment: .top, spacing: 12) {
            ArtworkImage(comment.user?.avatarUrl, size: "small")
                .frame(width: 36, height: 36)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(Theme.white(avatarHover ? 0.22 : 0.08), lineWidth: 1))
                .contentShape(Circle())
                .onTapGesture(perform: goUser)
                .onHover { h in withAnimation(.easeOut(duration: 0.2)) { avatarHover = h } }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    TrackLinkText(text: comment.user?.username ?? "", size: 12.5, weight: .semibold,
                                  color: Theme.white(0.85), hoverColor: .white, action: goUser)
                    Text(ago(comment.createdAt)).font(.ui(10)).foregroundStyle(Theme.white(0.25)).fixedSize()
                    Spacer(minLength: 0)
                    if let ts = comment.timestamp {
                        Button { onSeek(Double(ts) / 1000) } label: {
                            HStack(spacing: 4) {
                                Icon("Play", size: 8, fillAndStroke: true)
                                Text(durLong(ts)).font(.ui(11, .semibold)).monospacedDigit()
                            }
                            .foregroundStyle(voiceAccent)
                            .padding(.horizontal, 10).frame(height: 24)
                            .background(Capsule().fill(voiceAccentSoft))
                            .scaleEffect(tsHover ? 1.05 : 1)
                        }
                        .buttonStyle(.plain)
                        .onHover { h in withAnimation(.easeOut(duration: 0.2)) { tsHover = h } }
                        .help(L("track.seekTo", ["time": durLong(ts)]))
                    }
                }
                Text(comment.body)
                    .font(.ui(13.5))
                    .foregroundStyle(Theme.white(0.7))
                    .lineSpacing(13.5 * 0.625 - 3)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(16)
        .padding(.leading, 4)
        .background(shape.fill(Theme.white(0.035)))
        .overlay(shape.strokeBorder(Theme.white(0.06), lineWidth: 0.5))
        .overlay(alignment: .leading) {
            if comment.timestamp != nil {
                Capsule().fill(voiceAccent).frame(width: 2.5).padding(.vertical, 16)
            }
        }
        .offset(y: hover ? -2 : 0)
        .onHover { h in withAnimation(Theme.ease(0.3)) { hover = h } }
    }

    private func goUser() {
        if let u = comment.user { Router.shared.go(.user(u.urn)) }
    }
}

/// `CommentForm` — live "at m:ss" when current, 2-row textarea, send button.
struct TrackCommentForm: View {
    let model: TrackCommentsModel
    let isCurrent: Bool
    @State private var body_ = ""
    @State private var clock = PlaybackClock.shared
    @FocusState private var focused: Bool

    var body: some View {
        let has = !body_.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        VStack(alignment: .leading, spacing: 0) {
            if isCurrent {
                HStack(spacing: 6) {
                    Icon("Clock", size: 10)
                    Text(L("track.commentAt").uppercased() + " " + durLong(Int(max(0, clock.time) * 1000)))
                        .font(.ui(10, .semibold)).tracking(1.6).monospacedDigit()
                }
                .foregroundStyle(voiceAccent)
                .padding(.bottom, 8)
            }
            HStack(alignment: .bottom, spacing: 12) {
                ZStack(alignment: .topLeading) {
                    if body_.isEmpty {
                        Text(L("track.addComment")).font(.ui(13)).foregroundStyle(Theme.white(0.2))
                            .padding(.top, 1)
                            .allowsHitTesting(false)
                    }
                    TextField("", text: $body_, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.ui(13))
                        .foregroundStyle(Theme.white(0.8))
                        .lineLimit(2...6)
                        .focused($focused)
                        .onKeyPress(.return, phases: .down) { press in
                            if press.modifiers.contains(.shift) { return .ignored }
                            submit()
                            return .handled
                        }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
                Button(action: submit) {
                    Group {
                        if model.posting { TrackSpinner(size: 15, opacity: 1) } else { Icon("Send", size: 15) }
                    }
                    .foregroundStyle(voiceAccent)
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(has ? voiceAccentSoft : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!has || model.posting)
                .opacity(!has || model.posting ? 0.3 : 1)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.white(0.045)))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.white(0.08), lineWidth: 0.5))
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
    }

    private func submit() {
        let text = body_.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let t = clock.time
        model.post(text, timestamp: t > 0 ? Int(t * 1000) : nil)
        body_ = ""
    }
}
