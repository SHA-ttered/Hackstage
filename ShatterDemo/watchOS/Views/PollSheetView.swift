import SwiftUI

/// Nice-to-have: 2-button crowd poll triggered by a show cue.
struct PollSheetView: View {
    let poll: Poll
    let onVote: (Int) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Text(poll.question).font(.headline).multilineTextAlignment(.center)
                ForEach(Array(poll.options.enumerated()), id: \.offset) { index, option in
                    Button(option) { onVote(index) }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
    }
}
