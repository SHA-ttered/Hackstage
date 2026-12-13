import SwiftUI

/// Who may open Venue setup: the Medic, in the demo build (Medic tab) and in the Medic app. Never Station, Attendee or USER.
enum VenueSetupAccess {
    static func canEdit(role: AppRole, edition: AppEdition) -> Bool {
        role == .medic && edition != .user
    }
}

/// Venue setup, three steps: Size, Zones, Anchors. Edits a draft; Done saves it, Cancel discards it.
struct VenueSetupView: View {
    @State private var editor: VenueEditor
    let onSave: (VenueLayout) -> Void
    let onCancel: () -> Void

    init(editor: VenueEditor, onSave: @escaping (VenueLayout) -> Void, onCancel: @escaping () -> Void) {
        _editor = State(initialValue: editor)
        self.onSave = onSave
        self.onCancel = onCancel
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Picker("Step", selection: stepBinding) {
                    ForEach(VenueEditor.Step.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                stepContent
                footer
            }
            .background(Color.black)
            .navigationTitle("Venue setup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onCancel) }
            }
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled()
    }

    private var stepBinding: Binding<VenueEditor.Step> {
        Binding(get: { editor.step }, set: { editor = editor.withStep($0) })
    }

    @ViewBuilder
    private var stepContent: some View {
        switch editor.step {
        case .size: VenueSizeStep(editor: $editor)
        case .zones: VenueZonesStep(editor: $editor)
        case .anchors: VenueAnchorsStep(editor: $editor)
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if editor.step != .size {
                Button("Back") { editor = editor.goingBack() }
                    .buttonStyle(.bordered)
            }
            Button(editor.step == .anchors ? "Done" : "Next") {
                if editor.step == .anchors { onSave(editor.layout) } else { editor = editor.advancing() }
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(red: 0x0A / 255, green: 0x84 / 255, blue: 1))
        }
        .controlSize(.large)
        .frame(minHeight: 44)
        .padding(.horizontal)
        .padding(.bottom, 8)
    }
}
