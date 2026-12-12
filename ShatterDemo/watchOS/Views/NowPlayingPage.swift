import SwiftUI

/// Tab 2: Apple Music–inspired Now Playing view with song thumbnail and Add to Library button.
/// In Always-On Display (`isLuminanceReduced`), switches to pure OLED black with only a larger
/// thumbnail and the song title (no background wash, no buttons).
struct NowPlayingPage: View {
    let cue: ShowCue?
    let savedSongIDs: Set<Int>
    let isLuminanceReduced: Bool
    let onSave: () -> Void

    init(
        cue: ShowCue?,
        savedSongIDs: Set<Int>,
        isLuminanceReduced: Bool = false,
        onSave: @escaping () -> Void
    ) {
        self.cue = cue
        self.savedSongIDs = savedSongIDs
        self.isLuminanceReduced = isLuminanceReduced
        self.onSave = onSave
    }

    private var song: Song? {
        cue.flatMap { ShowPackData.song($0.songID) }
    }

    private var artworkColors: [Color] {
        (song?.artworkColors ?? ["#334155", "#0F172A"]).map(Color.init(hex:))
    }

    var body: some View {
        let p = NowPlayingPresentation(cue: cue, savedSongIDs: savedSongIDs)
        GeometryReader { geo in
            ZStack {
                background
                if isLuminanceReduced {
                    aodContent(presentation: p, size: geo.size)
                } else {
                    awakeContent(presentation: p, size: geo.size)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .animation(.easeInOut(duration: 0.3), value: isLuminanceReduced)
            .animation(.easeInOut(duration: 0.45), value: song?.id)
        }
        .ignoresSafeArea()
    }

    // MARK: - Background

    @ViewBuilder
    private var background: some View {
        if isLuminanceReduced {
            Color.black
        } else {
            ZStack {
                Color.black
                RadialGradient(
                    colors: [
                        (artworkColors.first ?? .blue).opacity(0.65),
                        (artworkColors.dropFirst().first ?? .black).opacity(0.38),
                        .black,
                    ],
                    center: UnitPoint(x: 0.5, y: 0.32),
                    startRadius: 8,
                    endRadius: 150
                )
                LinearGradient(
                    colors: [.black.opacity(0.18), .clear, .black.opacity(0.65)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
    }

    // MARK: - Awake (Apple Music–inspired: ambient backdrop + thumbnail + title/artist + Add to Library)

    private func awakeContent(presentation p: NowPlayingPresentation, size: CGSize) -> some View {
        let thumbSize = Self.thumbnailSize(for: size, isLuminanceReduced: false)
        return VStack(spacing: 4) {
            Spacer(minLength: 10)

            SongArtworkView(
                imageName: song?.artworkImageName,
                colors: artworkColors,
                symbol: song?.artworkSymbol ?? "music.note",
                size: thumbSize,
                isLuminanceReduced: false
            )

            VStack(spacing: 1) {
                Text(p.title)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                if !p.artist.isEmpty {
                    Text(p.artist)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 10)

            Spacer(minLength: 2)

            Button(action: onSave) {
                Label(
                    p.canSave ? "Add to Library" : "Saved",
                    systemImage: p.canSave ? "plus" : "checkmark"
                )
                .font(.footnote.weight(.semibold))
                .foregroundStyle(p.canSave ? .white : .white.opacity(0.7))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(
                    p.canSave ? Color.white.opacity(0.22) : Color.white.opacity(0.10),
                    in: Capsule()
                )
            }
            .buttonStyle(.plain)
            .disabled(!p.canSave)
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
    }

    // MARK: - AOD (pure black, larger thumbnail + title only, no buttons)

    private func aodContent(presentation p: NowPlayingPresentation, size: CGSize) -> some View {
        let thumbSize = Self.thumbnailSize(for: size, isLuminanceReduced: true)
        return VStack(spacing: 8) {
            Spacer(minLength: 4)

            SongArtworkView(
                imageName: song?.artworkImageName,
                colors: artworkColors,
                symbol: song?.artworkSymbol ?? "music.note",
                size: thumbSize,
                isLuminanceReduced: true
            )

            Text(p.title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white.opacity(0.92))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 12)

            Spacer(minLength: 4)
        }
    }

    /// Larger artwork in AOD (since buttons are hidden) than on the awake face.
    static func thumbnailSize(for size: CGSize, isLuminanceReduced: Bool) -> CGFloat {
        let shortSide = min(size.width, size.height)
        if isLuminanceReduced {
            return min(max(shortSide * 0.72, 124), 152)
        } else {
            return min(max(shortSide * 0.56, 98), 122)
        }
    }
}

/// Rounded-square album artwork card: renders the bundled cover image when present,
/// falling back to a gradient + SF symbol emblem.
private struct SongArtworkView: View {
    let imageName: String?
    let colors: [Color]
    let symbol: String
    let size: CGFloat
    let isLuminanceReduced: Bool

    var body: some View {
        let cornerRadius = size * 0.22
        ZStack {
            if let imageName {
                Image(imageName)
                    .resizable()
                    .scaledToFill()
            } else {
                LinearGradient(
                    colors: colors,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                RadialGradient(
                    colors: [.white.opacity(0.28), .clear],
                    center: .topLeading,
                    startRadius: 2,
                    endRadius: size * 0.85
                )
                Image(systemName: symbol)
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(.white.opacity(isLuminanceReduced ? 0.14 : 0.22), lineWidth: 0.75)
        }
        .shadow(color: isLuminanceReduced ? .clear : .black.opacity(0.45), radius: 10, y: 5)
        .opacity(isLuminanceReduced ? 0.85 : 1)
    }
}
