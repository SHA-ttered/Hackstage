import SwiftUI

/// Crowd poll sheet triggered by a show cue. Tapping an option records the vote and closes the sheet cleanly.
struct PollSheetView: View {
    let poll: Poll
    let onVote: (Int) -> Void

    var body: some View {
        VStack(spacing: 10) {
            Text(poll.question)
                .font(.headline)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .padding(.top, 4)

            Spacer(minLength: 4)

            ForEach(Array(poll.options.enumerated()), id: \.offset) { index, option in
                Button {
                    onVote(index)
                } label: {
                    Text(option)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color.accentColor, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 4)
        }
        .padding(.horizontal, 10)
    }
}
