import SwiftUI

/// Step 1: the venue's width and length in metres. Squares are 2 m.
struct VenueSizeStep: View {
    @Binding var editor: VenueEditor

    var body: some View {
        Form {
            Section {
                sideRow("Width", metres: editor.layout.widthMetres) {
                    editor = editor.settingSize(width: $0, length: editor.layout.lengthMetres)
                }
                sideRow("Length", metres: editor.layout.lengthMetres) {
                    editor = editor.settingSize(width: editor.layout.widthMetres, length: $0)
                }
            } footer: {
                Text("\(VenueEditor.metresText(VenueEditor.minSideMetres)) to \(VenueEditor.metresText(VenueEditor.maxSideMetres)) m. Squares are 2 m.")
            }
            Section {
                Text(editor.sizeLine)
                    .font(.headline)
                    .accessibilityLabel("Venue size, \(editor.sizeLine)")
                VenueCanvas(layout: editor.layout)
                    .frame(maxHeight: 220)
                    .accessibilityHidden(true)
            }
        }
        .scrollContentBackground(.hidden)
    }

    private func sideRow(_ title: String, metres: Double, set: @escaping (Double) -> Void) -> some View {
        let binding = Binding(get: { metres }, set: set)
        return HStack {
            Stepper(value: binding, in: VenueEditor.minSideMetres...VenueEditor.maxSideMetres, step: VenueEditor.sizeStepMetres) {
                Text(title)
            }
            .accessibilityValue("\(VenueEditor.metresText(metres)) metres")
            TextField(title, value: binding, format: .number.precision(.fractionLength(0...1)))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 64, height: 44)
                .accessibilityLabel("\(title) in metres")
            Text("m").foregroundStyle(.secondary)
        }
    }
}
