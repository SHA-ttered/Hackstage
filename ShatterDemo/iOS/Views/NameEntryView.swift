import SwiftUI

/// "Your name": one field for four letters and a large Continue button. First open of the attendee app,
/// and "Change name" in the demo menu.
struct NameEntryView: View {
    let onContinue: (UserName) -> Void
    @State private var typed: String
    @FocusState private var isFocused: Bool

    init(initial: String = "", onContinue: @escaping (UserName) -> Void) {
        self.onContinue = onContinue
        _typed = State(initialValue: NameInput.sanitized(initial))
    }

    private var name: UserName? { NameInput.name(from: typed) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Your name")
                .font(.largeTitle.bold())
                .accessibilityAddTraits(.isHeader)
            Text("Four letters. Your friends and the medics see it.")
                .font(.body)
                .foregroundStyle(.secondary)
            TextField("ANAA", text: $typed)
                .font(.system(.largeTitle, design: .rounded).weight(.bold))
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .focused($isFocused)
                .padding(.horizontal, 16)
                .frame(minHeight: 64)
                .background(Color(hex: "#1C1C1E"), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .accessibilityLabel("Your name, four letters")
                .onChange(of: typed) { _, new in
                    let clean = NameInput.sanitized(new)
                    if clean != new { typed = clean }
                }
                .onSubmit(finish)
            Spacer()
            Button(action: finish) {
                Text("Continue").font(.headline).frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .tint(Color(hex: "#0A84FF"))
            .disabled(name == nil)
            .accessibilityHint(name == nil ? "Type four letters first" : "")
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { isFocused = true }
    }

    private func finish() {
        guard let name else { return }
        onContinue(name)
    }
}
