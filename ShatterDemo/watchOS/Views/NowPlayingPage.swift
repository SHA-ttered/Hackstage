import SwiftUI

/// Tab 2: song title, artist and a large 1-tap "Save to Library" button.
struct NowPlayingPage: View {
    let cue: ShowCue?
    let savedSongIDs: Set<Int>
    let onSave: () -> Void

    var body: some View {
        let p = NowPlayingPresentation(cue: cue, savedSongIDs: savedSongIDs)
        VStack(spacing: 8) {
            Text(p.title)
                .font(.headline)
                .multilineTextAlignment(.center)
                .lineLimit(2)
            if !p.artist.isEmpty {
                Text(p.artist).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button(action: onSave) {
                Label(p.buttonTitle, systemImage: p.canSave ? "plus.circle.fill" : "checkmark.circle.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(p.canSave ? .pink : .gray)
            .disabled(!p.canSave)
        }
        .padding(.horizontal, 4)
    }
}
